import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../core/native_bridge.dart';
import '../data/models.dart';
import '../domain/ledger.dart';
import 'edit_screen.dart';
import 'listen_names_screen.dart';
import 'person_avatar.dart';
import 'person_search_bar.dart';
import 'theme.dart';
import 'widgets.dart';

/// 待回礼列表：只显示 姓名、金额（还欠多少）、备注；每条可点“点击回礼”。
class DueListScreen extends StatefulWidget {
  const DueListScreen({super.key});

  @override
  State<DueListScreen> createState() => _DueListScreenState();
}

class _DueListScreenState extends State<DueListScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  String _query = '';
  int _page = 1;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _goPage(int page) {
    if (!mounted) return;
    setState(() => _page = page);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final all = app.dueRecords;
    final list = filterRecordsByQuery(all, _query);
    final query = _query.trim();
    final paging = app.listPaging;
    final pageSize = app.listPageSize;
    final pageCount = paging ? math.max(1, (list.length / pageSize).ceil()) : 1;
    if (_page > pageCount) _page = pageCount;
    if (_page < 1) _page = 1;
    final page = _page;
    final visible = paging
        ? list.sublist(
            (page - 1) * pageSize,
            math.min(page * pageSize, list.length),
          )
        : list;
    final showPager = paging && pageCount > 1;
    final canEdit = app.role == AppRole.admin || app.role == AppRole.member;
    final total = all.fold<int>(0, (s, r) => s + r.balance);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: '待回礼',
              leading: BackTextButton(onTap: () => Navigator.of(context).pop()),
              trailing: canEdit
                  ? IconButton(
                      onPressed: () => _openAdd(context),
                      tooltip: '新增记录',
                      icon: const Icon(
                        Icons.add_rounded,
                        size: 32,
                        color: AppColors.ink,
                      ),
                    )
                  : null,
            ),
            if (all.isNotEmpty)
              PersonSearchBar(
                controller: _searchCtrl,
                onChanged: (value) => setState(() {
                  _query = value;
                  _page = 1;
                }),
                onListenNames: () => _openListenNames(),
              ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.red,
                onRefresh: () async {
                  final ok = await app.refresh();
                  if (context.mounted && !ok && app.lastSyncError != null) {
                    showAppSnack(
                      context,
                      '同步没成功，请检查网络后再试（详细原因在设置 → 同步诊断）',
                      error: true,
                    );
                  }
                },
                child: list.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: <Widget>[
                          const SizedBox(height: 70),
                          if (query.isNotEmpty && all.isNotEmpty)
                            EmptyHint(
                              icon: Icons.search_off_rounded,
                              title: '没有找到“$query”',
                              subtitle: '换个名字试试，或点“听名字找人”让软件念给您听',
                            )
                          else
                            const EmptyHint(
                              icon: Icons.redeem_outlined,
                              title: '没有待回礼',
                              subtitle: '别人送来的礼都已经回完，或者还没有开始记账',
                            ),
                        ],
                      )
                    : ListView.separated(
                        controller: _scroll,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(20, 6, 20, 36),
                        itemCount: visible.length + 1 + (showPager ? 1 : 0),
                        separatorBuilder: (_, __) => const SizedBox(height: 14),
                        itemBuilder: (context, index) {
                          if (showPager && index == visible.length + 1) {
                            return ListPager(
                              page: page,
                              pageCount: pageCount,
                              pageSize: pageSize,
                              total: list.length,
                              onPage: _goPage,
                            );
                          }
                          if (index == 0) {
                            return Padding(
                              padding: const EdgeInsets.only(
                                bottom: 2,
                                left: 4,
                              ),
                              child: Text(
                                query.isEmpty
                                    ? '共 ${all.length} 笔 · 合计还欠 ${fmtYuan(total)} · 点头像可听'
                                    : '找到 ${list.length} 笔（共 ${all.length} 笔）· 点头像可听',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.inkSub,
                                ),
                              ),
                            );
                          }
                          final r = visible[index - 1];
                          return _DueCard(
                            record: r,
                            onTap: canEdit ? () => _openEdit(context, r) : null,
                            onReturn: canEdit
                                ? () => _openReturn(context, r)
                                : null,
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openListenNames() async {
    final all = AppScope.of(context).dueRecords;
    final picked = await showListenNamesScreen(
      context,
      records: all,
      done: false,
    );
    if (!mounted || picked == null) return;
    final q = picked.name.trim().isEmpty
        ? picked.event.trim()
        : picked.name.trim();
    _searchCtrl.text = q;
    _searchCtrl.selection = TextSelection.collapsed(offset: q.length);
    setState(() {
      _query = q;
      _page = 1;
    });
  }

  void _openEdit(BuildContext context, RecordModel r) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EditScreen(record: r, isNew: false),
      ),
    );
  }

  void _openAdd(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const EditScreen(isNew: true)),
    );
  }

  Future<void> _openReturn(BuildContext context, RecordModel r) async {
    final res = await Navigator.of(context).push<SaveResult>(
      MaterialPageRoute<SaveResult>(
        builder: (_) => _ReturnGiftScreen(record: r),
      ),
    );
    if (res != null && context.mounted) {
      showAppSnack(context, res.message, error: !res.ok || !res.synced);
    }
  }
}

class _DueCard extends StatelessWidget {
  final RecordModel record;
  final VoidCallback? onTap;
  final VoidCallback? onReturn;

  const _DueCard({required this.record, this.onTap, this.onReturn});

  Future<void> _speak(BuildContext context) async {
    try {
      await NativeBridge.speak(speakDueText(record.name, record.balance));
    } catch (e) {
      if (context.mounted) {
        showAppSnack(
          context,
          '朗读失败：${NativeBridge.friendlyError(e)}',
          error: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 118),
          padding: const EdgeInsets.fromLTRB(18, 18, 20, 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  PersonAvatar(
                    name: record.name,
                    size: 58,
                    onTap: () => _speak(context),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                record.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 29,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              fmtYuan(record.balance),
                              style: const TextStyle(
                                fontSize: 29,
                                fontWeight: FontWeight.w900,
                                color: AppColors.red,
                                letterSpacing: -0.5,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          fmtYuanUpper(record.balance),
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.redDark,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          record.remark.trim().isEmpty
                              ? '点头像可朗读金额'
                              : record.remark.trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: record.remark.trim().isEmpty ? 14 : 17,
                            color: record.remark.trim().isEmpty
                                ? AppColors.inkMuted
                                : AppColors.inkSub,
                            height: 1.4,
                          ),
                        ),
                        if (record.remindDate.isNotEmpty ||
                            record.photo.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: <Widget>[
                              if (record.remindDate.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        record.remindDate.compareTo(
                                              todayYmd(),
                                            ) <=
                                            0
                                        ? AppColors.redSoft
                                        : AppColors.amberSoft,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Icon(
                                        Icons.alarm_rounded,
                                        size: 14,
                                        color:
                                            record.remindDate.compareTo(
                                                  todayYmd(),
                                                ) <=
                                                0
                                            ? AppColors.red
                                            : AppColors.amber,
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        record.remindDate.compareTo(
                                                  todayYmd(),
                                                ) <=
                                                0
                                            ? '今天该回礼（${record.remindDate}）'
                                            : '提醒：${record.remindDate}',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color:
                                              record.remindDate.compareTo(
                                                    todayYmd(),
                                                  ) <=
                                                  0
                                              ? AppColors.red
                                              : AppColors.amber,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (record.photo.isNotEmpty)
                                const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Icon(
                                      Icons.photo_outlined,
                                      size: 14,
                                      color: AppColors.inkMuted,
                                    ),
                                    SizedBox(width: 3),
                                    Text(
                                      '有凭证',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: AppColors.inkMuted,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              if (onReturn != null) ...<Widget>[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    onPressed: onReturn,
                    icon: const Icon(Icons.check_circle_outline, size: 20),
                    label: const Text(
                      '点击回礼',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.green,
                      side: const BorderSide(color: AppColors.green),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 点击回礼：填写本次回礼金额和备注，保存后按金额自动归到“已回礼”。
class _ReturnGiftScreen extends StatefulWidget {
  final RecordModel record;

  const _ReturnGiftScreen({required this.record});

  @override
  State<_ReturnGiftScreen> createState() => _ReturnGiftScreenState();
}

class _ReturnGiftScreenState extends State<_ReturnGiftScreen> {
  late final TextEditingController _amount;
  late final TextEditingController _date;
  late final TextEditingController _remark;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // 默认填“还欠的全部金额”，点一下确认就完成回礼；也可以改成只回一部分。
    _amount = TextEditingController(text: centsToPlain(widget.record.balance));
    _date = TextEditingController(text: todayYmd());
    _remark = TextEditingController(text: widget.record.remark);
  }

  @override
  void dispose() {
    _amount.dispose();
    _date.dispose();
    _remark.dispose();
    super.dispose();
  }

  String _two(int x) => x.toString().padLeft(2, '0');

  Future<void> _pickDate() async {
    FocusScope.of(context).unfocus();
    var initial = DateTime.now();
    if (isValidYmd(_date.text.trim())) {
      final p = _date.text.trim().split('-').map(int.parse).toList();
      initial = DateTime(p[0], p[1], p[2]);
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1980),
      lastDate: DateTime(2100),
      helpText: '选择回礼日期',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked != null) {
      setState(() {
        _date.text = '${picked.year}-${_two(picked.month)}-${_two(picked.day)}';
      });
    }
  }

  Future<void> _confirm() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _error = null);

    final app = AppScope.of(context);
    if (app.role == AppRole.viewer) {
      setState(() => _error = '只读访客不能回礼');
      return;
    }
    final cents = parseYuanToCents(_amount.text);
    if (cents == null || cents <= 0) {
      setState(() => _error = '请填写本次回礼金额（大于 0，最多两位小数）');
      return;
    }
    final dateText = _date.text.trim();
    if (dateText.isNotEmpty && !isValidYmd(dateText)) {
      setState(() => _error = '回礼日期格式应为 2026-12-25（也可以点右侧日历选择）');
      return;
    }
    final date = dateText.isEmpty ? todayYmd() : dateText;

    final verified = await askEditPasswordDialog(context);
    if (!verified || !mounted) return;

    setState(() => _busy = true);
    try {
      final rec = widget.record.copyWith(
        moneyBack: widget.record.moneyBack + cents,
        backDate: date,
        remark: _remark.text.trim(),
      );
      final res = await app.saveRecord(rec, isNew: false);
      if (!mounted) return;
      if (!res.ok) {
        setState(() {
          _busy = false;
          _error = res.message;
        });
        return;
      }
      final newBalance = rec.moneyIn - rec.moneyBack;
      final done = newBalance <= 0;
      final msg = !res.synced
          ? res.message
          : done
          ? '已回礼，已自动归到「已回礼」'
          : '已记录本次回礼，还欠 ${fmtYuan(newBalance)}，仍在「待回礼」';
      Navigator.of(
        context,
      ).pop<SaveResult>(SaveResult(ok: true, synced: res.synced, message: msg));
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '回礼失败：$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final isMember = app.role == AppRole.member;
    final r = widget.record;
    final cents = parseYuanToCents(_amount.text);
    final previewBalance = r.moneyIn - (r.moneyBack + (cents ?? 0));
    final previousList = app
        .recordsForPerson(r.name.trim())
        .where((e) => e.id != r.id && e.moneyIn > 0)
        .toList();
    final prev = previousList.isEmpty ? null : previousList.first;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: '点击回礼',
              leading: BackTextButton(onTap: () => Navigator.of(context).pop()),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  6,
                  20,
                  36 + MediaQuery.of(context).viewInsets.bottom,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (isMember)
                      Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.amberSoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Row(
                          children: <Widget>[
                            Icon(
                              Icons.info_outline,
                              size: 19,
                              color: AppColors.amber,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '你是编辑成员：确认后会提交管理员审核，审核通过后自动归到「已回礼」。',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: AppColors.amber,
                                  fontWeight: FontWeight.w700,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    AppCard(
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '给 ${r.name} 回礼',
                            style: const TextStyle(
                              fontSize: 25,
                              fontWeight: FontWeight.w900,
                              color: AppColors.ink,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '对方当时给我 ${fmtYuan(r.moneyIn)} · 已回 ${fmtYuan(r.moneyBack)} · 还欠 ${fmtYuan(r.balance)}',
                            style: const TextStyle(
                              fontSize: 15,
                              color: AppColors.inkSub,
                              fontWeight: FontWeight.w600,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (prev != null) ...<Widget>[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.fromLTRB(13, 11, 10, 8),
                        decoration: BoxDecoration(
                          color: AppColors.amberSoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Text(
                              '他上次给我们 ${fmtYuan(prev.moneyIn)}（${prev.event.isEmpty ? '往来' : prev.event}${prev.eventDate.isEmpty ? '' : ' · ${prev.eventDate}'}）',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: AppColors.amber,
                                height: 1.4,
                              ),
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => setState(() {
                                        _amount.text = centsToPlain(
                                          prev.moneyIn,
                                        );
                                      }),
                                icon: const Icon(
                                  Icons.replay_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  '按上次金额 ${fmtYuan(prev.moneyIn)} 回礼',
                                  style: const TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.red,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const FieldLabel('本次回礼金额（元，必填）'),
                    TextField(
                      controller: _amount,
                      enabled: !_busy,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        color: AppColors.green,
                      ),
                      decoration: const InputDecoration(
                        hintText: '0.00',
                        prefixText: '¥ ',
                      ),
                    ),
                    if (cents != null && cents > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 8, left: 2),
                        child: Text(
                          previewBalance <= 0
                              ? '确认后自动归到「已回礼」'
                              : '确认后还欠 ${fmtYuan(previewBalance)}，仍留在「待回礼」',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: previewBalance <= 0
                                ? AppColors.green
                                : AppColors.amber,
                          ),
                        ),
                      ),
                    const FieldLabel('回礼日期（必填）'),
                    TextField(
                      controller: _date,
                      enabled: !_busy,
                      keyboardType: TextInputType.datetime,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: InputDecoration(
                        hintText: '例如 2026-12-25',
                        suffixIcon: IconButton(
                          onPressed: _busy ? null : _pickDate,
                          icon: const Icon(
                            Icons.calendar_month_outlined,
                            color: AppColors.inkSub,
                          ),
                          tooltip: '选择日期',
                        ),
                      ),
                    ),
                    const FieldLabel('备注', optional: true),
                    TextField(
                      controller: _remark,
                      enabled: !_busy,
                      maxLines: 3,
                      minLines: 1,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        height: 1.4,
                      ),
                      decoration: const InputDecoration(hintText: '例如：已还礼 800'),
                    ),
                    if (_error != null)
                      Container(
                        margin: const EdgeInsets.only(top: 16),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.redSoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Icon(
                              Icons.error_outline,
                              color: AppColors.red,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _error!,
                                style: const TextStyle(
                                  fontSize: 15,
                                  color: AppColors.red,
                                  fontWeight: FontWeight.w700,
                                  height: 1.45,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 22),
                    GradientButton(
                      label: _busy ? '提交中…' : (isMember ? '提交回礼申请' : '确认回礼'),
                      icon: Icons.check_circle_outline,
                      busy: _busy,
                      colors: const <Color>[
                        AppColors.green,
                        AppColors.greenDark,
                      ],
                      onPressed: _busy ? null : _confirm,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      '确认后按金额自动归类：还清（我给他 ≥ 他给我）就到「已回礼」，没还清继续留在「待回礼」。',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.inkMuted,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
