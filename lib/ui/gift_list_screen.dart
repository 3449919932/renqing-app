import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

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

/// 已送礼列表：我给他多于他给我（含纯送礼）。显示差额和大写金额。
class GiftListScreen extends StatefulWidget {
  const GiftListScreen({super.key});

  @override
  State<GiftListScreen> createState() => _GiftListScreenState();
}

class _GiftListScreenState extends State<GiftListScreen> {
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
    final all = app.giftRecords;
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

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: '已送礼',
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
                color: AppColors.amber,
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
                              subtitle: '换个名字或事由试试，或点“听名字找人”让软件念给您听',
                            )
                          else
                            const EmptyHint(
                              icon: Icons.check_circle_outline,
                              title: '还没有已送礼',
                              subtitle: '我给他多于他给我，或只送礼不收礼的记录会出现在这里',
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
                                    ? '共 ${all.length} 笔已送礼 · 点头像可听差额'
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
                          return _GiftCard(
                            record: r,
                            onTap: canEdit ? () => _openEdit(context, r) : null,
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
    final all = AppScope.of(context).doneRecords;
    final picked = await showListenNamesScreen(
      context,
      records: all,
      done: true,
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
      MaterialPageRoute<void>(
        builder: (_) => const EditScreen(isNew: true, defaultDone: true),
      ),
    );
  }
}

class _GiftCard extends StatelessWidget {
  final RecordModel record;
  final VoidCallback? onTap;

  const _GiftCard({required this.record, this.onTap});

  Future<void> _speak(BuildContext context) async {
    try {
      await NativeBridge.speak(
        '${record.name}，他给我${fmtYuan(record.moneyIn)}，我给他${fmtYuan(record.moneyBack)}，我多送${fmtYuan(-record.balance)}',
      );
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
    final name = record.name.trim();
    final event = record.event.trim().isEmpty ? '礼金' : record.event.trim();
    final title = name.isEmpty ? event : name;
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 16, 18, 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              PersonAvatar(name: title, size: 76, onTap: () => _speak(context)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                              color: AppColors.ink,
                              height: 1.15,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '${record.displayBackDate} 送礼',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.inkSub,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (name.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        event,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.inkSub,
                        ),
                      ),
                    ],
                    if (record.remark.trim().isNotEmpty) ...<Widget>[
                      const SizedBox(height: 5),
                      Text(
                        record.remark.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          color: AppColors.inkSub,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: _AmountCol(
                            label: '他给我',
                            amount: fmtYuan(record.moneyIn),
                            upper: fmtYuanUpper(record.moneyIn),
                            color: AppColors.ink,
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 54,
                          color: AppColors.border,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _AmountCol(
                            label: '我给他',
                            amount: fmtYuan(record.moneyBack),
                            upper: fmtYuanUpper(record.moneyBack),
                            color: AppColors.amber,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                      decoration: BoxDecoration(
                        color: AppColors.amberSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '我多送 ${fmtYuan(-record.balance)}',
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: AppColors.amber,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            fmtYuanUpper(-record.balance),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.amber,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AmountCol extends StatelessWidget {
  final String label;
  final String amount;
  final String upper;
  final Color color;

  const _AmountCol({
    required this.label,
    required this.amount,
    required this.upper,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: const TextStyle(
            fontSize: 14,
            color: AppColors.inkMuted,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          amount,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: color,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          upper,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: color.withValues(alpha: 0.85),
          ),
        ),
      ],
    );
  }
}
