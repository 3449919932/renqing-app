import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/native_bridge.dart';
import '../core/ocr_parser.dart';
import '../data/models.dart';
import 'theme.dart';
import 'widgets.dart';

const List<String> kEventOptions = <String>[
  '结婚',
  '满月',
  '乔迁',
  '升学',
  '寿宴',
  '丧礼',
  '探病',
  '过年',
  '其他',
];
const List<String> kRelationOptions = <String>['亲戚', '朋友', '同事', '邻居', '同学'];

class EditScreen extends StatefulWidget {
  final RecordModel? record;
  final bool isNew;
  final bool defaultDone;
  final String initialName;

  const EditScreen({
    super.key,
    this.record,
    this.isNew = false,
    this.defaultDone = false,
    this.initialName = '',
  });

  @override
  State<EditScreen> createState() => _EditScreenState();
}

class _EditScreenState extends State<EditScreen> {
  late final TextEditingController _name;
  late final TextEditingController _relation;
  late final TextEditingController _event;
  late final TextEditingController _eventDate;
  late final TextEditingController _moneyIn;
  late final TextEditingController _moneyBack;
  late final TextEditingController _backDate;
  late final TextEditingController _remark;
  late TextEditingController _remindDate;
  String _photo = '';
  bool _busy = false;
  bool _ocrBusy = false;
  bool _photoBusy = false;
  String? _ocrRaw;
  String? _error;
  int _lastSpokenIn = -1;
  int _lastSpokenBack = -1;

  bool get _isNew => widget.isNew || widget.record == null;
  String get _existingId => widget.record?.id ?? '';

  @override
  void initState() {
    super.initState();
    final r = widget.record;
    _name = TextEditingController(text: r?.name ?? widget.initialName);
    _relation = TextEditingController(text: r?.relation ?? '');
    _event = TextEditingController(text: r?.event ?? '');
    _eventDate = TextEditingController(
      text: (r == null || r.eventDate.isEmpty) ? todayYmd() : r.eventDate,
    );
    _moneyIn = TextEditingController(
      text: r == null || r.moneyIn == 0 ? '' : centsToPlain(r.moneyIn),
    );
    _moneyBack = TextEditingController(
      text: r == null || r.moneyBack == 0 ? '' : centsToPlain(r.moneyBack),
    );
    _backDate = TextEditingController(text: r?.backDate ?? '');
    _remark = TextEditingController(text: r?.remark ?? '');
    _remindDate = TextEditingController(text: r?.remindDate ?? '');
    _photo = r?.photo ?? '';
    if (widget.defaultDone && r == null) {
      _event.text = '接收';
      _backDate.text = todayYmd();
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _relation.dispose();
    _event.dispose();
    _eventDate.dispose();
    _moneyIn.dispose();
    _moneyBack.dispose();
    _backDate.dispose();
    _remark.dispose();
    _remindDate.dispose();
    super.dispose();
  }

  String _two(int x) => x.toString().padLeft(2, '0');

  Future<void> _pickDate(TextEditingController c) async {
    FocusScope.of(context).unfocus();
    var initial = DateTime.now();
    if (isValidYmd(c.text.trim())) {
      final p = c.text.trim().split('-').map(int.parse).toList();
      initial = DateTime(p[0], p[1], p[2]);
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1980),
      lastDate: DateTime(2100),
      helpText: '选择日期',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked != null) {
      setState(() {
        c.text = '${picked.year}-${_two(picked.month)}-${_two(picked.day)}';
      });
    }
  }

  Future<bool> _askEditPassword() async {
    final app = AppScope.of(context);
    // 本次打开软件期间已经验证过一次，后续添加/修改/删除都直接通过。
    if (app.editUnlocked) return true;
    final ctrl = TextEditingController();
    String? err;
    var checking = false;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          Future<void> confirm() async {
            if (checking) return;
            if (ctrl.text.isEmpty) {
              setD(() => err = '请输入编辑密码');
              return;
            }
            setD(() {
              checking = true;
              err = null;
            });
            final ok = await app.verifyPassword('edit', ctrl.text);
            if (!ctx.mounted) return;
            if (ok) {
              Navigator.of(ctx).pop(true);
            } else {
              setD(() {
                checking = false;
                err = '编辑密码不正确';
              });
            }
          }

          return AlertDialog(
            title: const Text(
              '验证编辑密码',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text(
                  '本次打开第一次保存前请输入编辑密码；验证后到关掉软件前都不用再输。',
                  style: TextStyle(fontSize: 16, color: AppColors.inkSub),
                ),
                const SizedBox(height: 14),
                PasswordField(
                  controller: ctrl,
                  hint: '编辑密码',
                  enabled: !checking,
                  onSubmitted: (_) => confirm(),
                ),
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      err!,
                      style: const TextStyle(
                        fontSize: 15,
                        color: AppColors.red,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: checking ? null : () => Navigator.of(ctx).pop(false),
                child: const Text(
                  '取消',
                  style: TextStyle(fontSize: 17, color: AppColors.inkSub),
                ),
              ),
              TextButton(
                onPressed: checking ? null : confirm,
                child: checking
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: AppColors.red,
                        ),
                      )
                    : const Text(
                        '确认',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppColors.red,
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
    ctrl.dispose();
    return ok == true;
  }

  Future<void> _runOcr(String source) async {
    if (_ocrBusy || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _ocrBusy = true;
      _error = null;
    });
    try {
      final raw = await NativeBridge.recognizeText(source: source);
      if (!mounted) return;
      if (raw == null) return; // 用户取消
      final trimmed = raw.trim();
      if (trimmed.isEmpty) {
        setState(() {
          _ocrRaw = null;
          _error = '照片里没有识别到文字，请靠近一点、拍清楚后重试，或直接手动填写';
        });
        return;
      }
      final sug = parseOcrText(trimmed);
      var filled = 0;
      setState(() {
        _ocrRaw = trimmed;
        if (sug.name != null && sug.name!.trim().isNotEmpty) {
          _name.text = sug.name!.trim();
          filled++;
        }
        if (sug.moneyCents != null && sug.moneyCents! > 0) {
          _moneyIn.text = centsToPlain(sug.moneyCents!);
          filled++;
        }
        if (sug.date != null && isValidYmd(sug.date!)) {
          _eventDate.text = sug.date!;
          filled++;
        }
        if (sug.event != null && sug.event!.trim().isNotEmpty) {
          _event.text = sug.event!.trim();
          filled++;
        }
      });
      if (filled > 0) {
        showAppSnack(context, '已识别并自动填入，请逐项核对姓名和金额，确认后再点保存');
      } else {
        showAppSnack(context, '识别到了文字但没认出姓名或金额，请对照下方原文手动填写', error: true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = '拍照识别失败：$e。可以直接手动填写，不影响保存。');
      }
    } finally {
      if (mounted) setState(() => _ocrBusy = false);
    }
  }

  Future<void> _pickPhoto(String source) async {
    if (_photoBusy || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _photoBusy = true);
    try {
      final b64 = await NativeBridge.pickPhoto(source: source);
      if (!mounted) return;
      if (b64 == null || b64.isEmpty) return;
      setState(() => _photo = b64);
      showAppSnack(context, '凭证照片已添加（已压缩，点保存后随记录一起保存）');
    } catch (e) {
      if (mounted) {
        showAppSnack(context, NativeBridge.friendlyError(e), error: true);
      }
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  void _setQuickAmount(TextEditingController c, int yuan) {
    setState(() {
      c.text = yuan.toString();
      if (c == _moneyIn) _lastSpokenIn = -1;
      if (c == _moneyBack) _lastSpokenBack = -1;
    });
  }

  void _speakAmount(int cents) {
    if (cents <= 0) return;
    final text = fmtYuanUpper(cents).replaceAll('元整', '元');
    NativeBridge.stopSpeak();
    NativeBridge.speak('$text');
  }

  Widget _amountChips(TextEditingController c, bool isIn) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: const <int>[100, 200, 500, 800, 1000].map((v) {
          return ActionChip(
            label: Text(
              '$v',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            onPressed: _busy ? null : () => _setQuickAmount(c, v),
            backgroundColor: AppColors.bg,
            side: const BorderSide(color: AppColors.border),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(999),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          );
        }).toList(),
      ),
    );
  }

  Widget _upperRow(int cents, bool isIn) {
    final has = cents > 0;
    return Padding(
      padding: const EdgeInsets.only(top: 6, left: 2),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              has ? '大写：${fmtYuanUpper(cents)}' : '大写：—',
              style: TextStyle(
                fontSize: has ? 20 : 16,
                fontWeight: FontWeight.w900,
                color: has
                    ? (isIn ? AppColors.redDark : AppColors.greenDark)
                    : AppColors.inkMuted,
              ),
            ),
          ),
          if (has)
            IconButton(
              tooltip: '听金额',
              onPressed: () => _speakAmount(cents),
              icon: Icon(
                Icons.volume_up_rounded,
                color: isIn ? AppColors.red : AppColors.green,
                size: 26,
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _error = null);

    final app = AppScope.of(context);
    if (app.role == AppRole.viewer) {
      setState(() => _error = '只读访客不能修改记录');
      return;
    }
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请填写姓名');
      return;
    }
    final eventDate = _eventDate.text.trim();
    if (eventDate.isNotEmpty && !isValidYmd(eventDate)) {
      setState(() => _error = '事由日期格式应为 2026-12-25（也可以点右侧日历选择）');
      return;
    }
    final backDateRaw = _backDate.text.trim();
    if (backDateRaw.isNotEmpty && !isValidYmd(backDateRaw)) {
      setState(() => _error = '回礼日期格式应为 2026-12-25（也可以点右侧日历选择）');
      return;
    }
    final inCents = _moneyIn.text.trim().isEmpty
        ? 0
        : parseYuanToCents(_moneyIn.text);
    final backCents = _moneyBack.text.trim().isEmpty
        ? 0
        : parseYuanToCents(_moneyBack.text);
    if (inCents == null || backCents == null) {
      setState(() => _error = '金额格式不对：只能填数字，最多两位小数（如 800 或 800.50）');
      return;
    }
    if (inCents == 0 && backCents == 0) {
      setState(() => _error = '“他给我”和“我给他”不能都为 0，至少填一个');
      return;
    }
    final remindRaw = _remindDate.text.trim();
    if (remindRaw.isNotEmpty && !isValidYmd(remindRaw)) {
      setState(() => _error = '回礼提醒日期格式应为 2027-01-10（也可以点右侧日历选择）');
      return;
    }

    final event = _event.text.trim().isEmpty ? '接收' : _event.text.trim();

    // 同名、同事由或金额接近：保存前提醒，防老人重复记账。
    if (_isNew) {
      final similar = app.findSimilarRecord(
        name: name,
        event: event,
        moneyIn: inCents,
      );
      if (similar != null) {
        final ok = await showConfirmDialog(
          context,
          title: '可能重复了',
          message:
              '已经有 ${similar.name} ${similar.event.isEmpty ? '记录' : similar.event} ${fmtYuan(similar.moneyIn)} 的记录（${similar.eventDate.isEmpty ? '无日期' : similar.eventDate}），还要再记一笔吗？',
          confirmText: '仍要再记一笔',
          cancelText: '不记了，去看看',
        );
        if (ok != true || !mounted) return;
      }
    }
    var backDate = backDateRaw;
    if (backCents > 0 && backDate.isEmpty) backDate = todayYmd();
    if (backCents == 0 && backDateRaw.isEmpty) backDate = '';

    final old = widget.record;
    final now = nowIsoStr();
    final rec = RecordModel(
      id: _isNew ? '' : _existingId,
      name: name,
      relation: _relation.text.trim(),
      event: event,
      eventDate: eventDate.isEmpty ? todayYmd() : eventDate,
      moneyIn: inCents,
      moneyBack: backCents,
      backDate: backDate,
      remark: _remark.text.trim(),
      remindDate: remindRaw,
      photo: _photo,
      history: old?.history ?? <RecordChange>[],
      createTime: _isNew ? now : (old?.createTime ?? now),
      updateTime: now,
      isDeleted: old?.isDeleted ?? false,
    );

    final verified = await _askEditPassword();
    if (!verified || !mounted) return;

    setState(() => _busy = true);
    try {
      final res = await app.saveRecord(rec, isNew: _isNew);
      if (!mounted) return;
      if (!res.ok) {
        setState(() {
          _busy = false;
          _error = res.message;
        });
        return;
      }
      showAppSnack(context, res.message, error: !res.synced);
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '保存失败：$e';
        });
      }
    }
  }

  Future<void> _delete() async {
    if (_busy || _isNew) return;
    final app = AppScope.of(context);
    final ok = await showConfirmDialog(
      context,
      title: '删除这条记录？',
      message: app.role == AppRole.member
          ? '将提交“删除申请”给管理员审核，通过后记录会进入回收站。'
          : '记录会被移入回收站，之后可以用回收站密码恢复或彻底删除。',
      confirmText: app.role == AppRole.member ? '提交删除申请' : '移入回收站',
      danger: true,
    );
    if (ok != true || !mounted) return;
    final verified = await _askEditPassword();
    if (!verified || !mounted) return;
    setState(() => _busy = true);
    try {
      final res = await app.deleteRecord(_existingId);
      if (!mounted) return;
      if (!res.ok) {
        setState(() {
          _busy = false;
          _error = res.message;
        });
        return;
      }
      showAppSnack(context, res.message, error: !res.synced);
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '删除失败：$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final isMember = app.role == AppRole.member;
    final inCents = _moneyIn.text.trim().isEmpty
        ? 0
        : parseYuanToCents(_moneyIn.text);
    final backCents = _moneyBack.text.trim().isEmpty
        ? 0
        : parseYuanToCents(_moneyBack.text);
    final hasPreview = (inCents ?? 0) > 0 || (backCents ?? 0) > 0;
    final showOcr = _isNew
        ? !widget.defaultDone
        : (widget.record?.isDue ?? false);
    final typedName = _name.text.trim();
    final otherRecords = typedName.isEmpty
        ? <RecordModel>[]
        : app
              .recordsForPerson(typedName)
              .where((r) => r.id != _existingId)
              .toList();
    final lastGift = otherRecords.isEmpty ? null : otherRecords.first;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: _isNew ? (widget.defaultDone ? '新增已回礼' : '新增记录') : '编辑记录',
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
                                '你是编辑成员：保存后会提交给管理员审核，审核通过才写入正式账本。',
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

                    if (_isNew && widget.defaultDone)
                      Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.greenSoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Icon(
                              Icons.info_outline,
                              size: 19,
                              color: AppColors.green,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '从「已回礼」新增：填好“他给我”和“我给他”，只要我给他不少于他给我，保存后就会自动归到「已回礼」。',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: AppColors.greenDark,
                                  fontWeight: FontWeight.w700,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                    if (showOcr) ...<Widget>[
                      AppCard(
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 13),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            const Row(
                              children: <Widget>[
                                Icon(
                                  Icons.document_scanner_outlined,
                                  size: 21,
                                  color: AppColors.red,
                                ),
                                SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    '拍照识别礼金单 / 礼簿（可选）',
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w900,
                                      color: AppColors.ink,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            const Text(
                              '拍下请柬、礼单或手写账页，自动尝试填入姓名、金额、日期、事由；识别不一定准，填完请逐项核对和手动修改，点「保存」才入账。照片只在手机本地识别，不上传、不保存原图。',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: AppColors.inkSub,
                                height: 1.45,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 11),
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: FilledButton.icon(
                                    onPressed: _ocrBusy || _busy
                                        ? null
                                        : () => _runOcr('camera'),
                                    icon: _ocrBusy
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2.2,
                                              color: Colors.white,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.camera_alt_rounded,
                                            size: 21,
                                          ),
                                    label: Text(
                                      _ocrBusy ? '识别中…' : '拍照识别',
                                      style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: AppColors.red,
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size(0, 50),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                OutlinedButton.icon(
                                  onPressed: _ocrBusy || _busy
                                      ? null
                                      : () => _runOcr('gallery'),
                                  icon: const Icon(
                                    Icons.photo_library_outlined,
                                    size: 20,
                                  ),
                                  label: const Text(
                                    '相册选图',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.ink,
                                    side: const BorderSide(
                                      color: AppColors.border,
                                    ),
                                    minimumSize: const Size(0, 50),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (_ocrRaw != null) ...<Widget>[
                              const SizedBox(height: 11),
                              Container(
                                padding: const EdgeInsets.fromLTRB(
                                  11,
                                  9,
                                  11,
                                  9,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.bg,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    const Text(
                                      '识别原文（核对用，可手动修改上方内容）',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: AppColors.inkMuted,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    SelectableText(
                                      _ocrRaw!,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        color: AppColors.inkSub,
                                        height: 1.45,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],

                    const FieldLabel('姓名（对方）'),
                    TextField(
                      controller: _name,
                      enabled: !_busy,
                      textInputAction: TextInputAction.next,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: const InputDecoration(hintText: '例如：张三'),
                    ),
                    if (lastGift != null)
                      Container(
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        decoration: BoxDecoration(
                          color: AppColors.amberSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Icon(
                              Icons.history_rounded,
                              size: 19,
                              color: AppColors.amber,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                '${lastGift.name} 上次往来：${lastGift.event.isEmpty ? '未填事由' : lastGift.event} ${lastGift.eventDate.isEmpty ? '' : '（${lastGift.eventDate}）'} · 他给我们 ${fmtYuan(lastGift.moneyIn)}，我们给过 ${fmtYuan(lastGift.moneyBack)}',
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.amber,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                    const FieldLabel('关系', optional: true),
                    TextField(
                      controller: _relation,
                      enabled: !_busy,
                      textInputAction: TextInputAction.next,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: const InputDecoration(
                        hintText: '例如：亲戚 / 朋友 / 邻居',
                      ),
                    ),
                    const SizedBox(height: 8),
                    _ChipsRow(
                      options: kRelationOptions,
                      controller: _relation,
                      onChanged: () => setState(() {}),
                      enabled: !_busy,
                    ),

                    const FieldLabel('事由（什么事情）'),
                    TextField(
                      controller: _event,
                      enabled: !_busy,
                      textInputAction: TextInputAction.next,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: const InputDecoration(
                        hintText: '选一个，或直接写，例如：结婚',
                      ),
                    ),
                    const SizedBox(height: 8),
                    _ChipsRow(
                      options: kEventOptions,
                      controller: _event,
                      onChanged: () => setState(() {}),
                      enabled: !_busy,
                    ),

                    const FieldLabel('事由日期'),
                    _DateField(
                      controller: _eventDate,
                      enabled: !_busy,
                      onPick: () => _pickDate(_eventDate),
                    ),

                    const SizedBox(height: 10),
                    AppCard(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          const FieldLabel('他给我（对方送来的钱）'),
                          TextField(
                            controller: _moneyIn,
                            enabled: !_busy && !_ocrBusy,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (v) {
                              final parsed = parseYuanToCents(v);
                              final changed = parsed != _lastSpokenIn;
                              setState(() {
                                if (changed && parsed != null && parsed > 0) {
                                  _lastSpokenIn = parsed;
                                }
                              });
                              if (changed && parsed != null && parsed > 0) {
                                _speakAmount(parsed);
                              }
                            },
                            onEditingComplete: () {
                              final parsed = parseYuanToCents(_moneyIn.text);
                              if (parsed != null && parsed > 0)
                                _speakAmount(parsed);
                              FocusScope.of(context).nextFocus();
                            },
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: AppColors.ink,
                            ),
                            decoration: const InputDecoration(
                              hintText: '0.00',
                              prefixText: '¥ ',
                            ),
                          ),
                          _upperRow(inCents ?? 0, true),
                          _amountChips(_moneyIn, true),
                          const FieldLabel('我给他（我方送出的钱）', optional: true),
                          TextField(
                            controller: _moneyBack,
                            enabled: !_busy,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (v) {
                              final parsed = parseYuanToCents(v);
                              final changed = parsed != _lastSpokenBack;
                              setState(() {
                                if (changed && parsed != null && parsed > 0) {
                                  _lastSpokenBack = parsed;
                                }
                              });
                              if (changed && parsed != null && parsed > 0) {
                                _speakAmount(parsed);
                              }
                            },
                            onEditingComplete: () {
                              final parsed = parseYuanToCents(_moneyBack.text);
                              if (parsed != null && parsed > 0)
                                _speakAmount(parsed);
                              FocusScope.of(context).nextFocus();
                            },
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: AppColors.green,
                            ),
                            decoration: const InputDecoration(
                              hintText: '0.00',
                              prefixText: '¥ ',
                            ),
                          ),
                          _upperRow(backCents ?? 0, false),
                          _amountChips(_moneyBack, false),
                          const FieldLabel('回礼日期', optional: true),
                          _DateField(
                            controller: _backDate,
                            enabled: !_busy,
                            hint: '填了“我给他”后可留空，会自动记为今天',
                            onPick: () => _pickDate(_backDate),
                          ),
                          if (hasPreview)
                            Container(
                              margin: const EdgeInsets.only(top: 14),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.bg,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: _PreviewLine(
                                moneyIn: inCents ?? 0,
                                moneyBack: backCents ?? 0,
                              ),
                            ),
                        ],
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
                      decoration: const InputDecoration(
                        hintText: '例如：到场吃酒，随礼 800',
                      ),
                    ),

                    const FieldLabel('回礼提醒日期', optional: true),
                    _DateField(
                      controller: _remindDate,
                      enabled: !_busy,
                      hint: '例如 2027-01-10，到日子手机提醒回礼',
                      onPick: () => _pickDate(_remindDate),
                    ),
                    if (_remindDate.text.trim().isNotEmpty)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _busy
                              ? null
                              : () => setState(() => _remindDate.text = ''),
                          child: const Text(
                            '不提醒了',
                            style: TextStyle(
                              fontSize: 15,
                              color: AppColors.inkSub,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),

                    const FieldLabel('凭证照片', optional: true),
                    AppCard(
                      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          const Text(
                            '可拍礼单、红包背面或转账记录，照片会压缩后跟着记录保存，方便以后核对。',
                            style: TextStyle(
                              fontSize: 13.5,
                              color: AppColors.inkSub,
                              fontWeight: FontWeight.w600,
                              height: 1.4,
                            ),
                          ),
                          if (_photo.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.memory(
                                base64Decode(_photo),
                                height: 170,
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: Text(
                                    '照片数据损坏，请重新选择',
                                    style: TextStyle(color: AppColors.red),
                                  ),
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _photoBusy || _busy
                                      ? null
                                      : () => _pickPhoto('camera'),
                                  icon: _photoBusy
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.camera_alt_outlined,
                                          size: 20,
                                        ),
                                  label: const Text(
                                    '拍凭证',
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.ink,
                                    side: const BorderSide(
                                      color: AppColors.border,
                                    ),
                                    minimumSize: const Size(0, 46),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _photoBusy || _busy
                                      ? null
                                      : () => _pickPhoto('gallery'),
                                  icon: const Icon(
                                    Icons.photo_library_outlined,
                                    size: 19,
                                  ),
                                  label: const Text(
                                    '相册选',
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.ink,
                                    side: const BorderSide(
                                      color: AppColors.border,
                                    ),
                                    minimumSize: const Size(0, 46),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_photo.isNotEmpty)
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => setState(() => _photo = ''),
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 18,
                                  color: AppColors.red,
                                ),
                                label: const Text(
                                  '删除这张凭证',
                                  style: TextStyle(
                                    color: AppColors.red,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),

                    if (!_isNew &&
                        app.role == AppRole.admin &&
                        (widget.record?.history.isNotEmpty ??
                            false)) ...<Widget>[
                      const FieldLabel('修改历史（谁在什么时候改了什么）'),
                      AppCard(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: (widget.record!.history.reversed.toList())
                              .take(20)
                              .map(
                                (h) => Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 7,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        '${h.time.replaceAll('T', ' ').split('.').first} · ${h.user} · ${h.action}',
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.inkSub,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        h.detail,
                                        style: const TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.ink,
                                          height: 1.35,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ],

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
                      label: _busy
                          ? '保存中…'
                          : isMember
                          ? (_isNew ? '保存并提交审核' : '保存修改并提交审核')
                          : (_isNew ? '保存' : '保存修改'),
                      icon: Icons.save_outlined,
                      busy: _busy,
                      colors: const <Color>[
                        AppColors.redLight,
                        AppColors.redDark,
                      ],
                      onPressed: _busy ? null : _save,
                    ),
                    if (isMember)
                      const Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: Text(
                          '成员保存后提交管理员审核，通过后才会写入正式账本。',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.inkMuted,
                          ),
                        ),
                      ),
                    if (!_isNew) ...<Widget>[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _delete,
                        icon: const Icon(Icons.delete_outline, size: 22),
                        label: Text(
                          isMember ? '申请删除这条记录' : '删除（移入回收站）',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.red,
                          side: const BorderSide(color: Color(0xFFE7BDB8)),
                          minimumSize: const Size.fromHeight(52),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                      ),
                    ],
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

class _ChipsRow extends StatelessWidget {
  final List<String> options;
  final TextEditingController controller;
  final VoidCallback onChanged;
  final bool enabled;

  const _ChipsRow({
    required this.options,
    required this.controller,
    required this.onChanged,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final current = controller.text.trim();
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: options.map((o) {
        final selected = current == o;
        return ChoiceChip(
          label: Text(
            o,
            style: TextStyle(
              fontSize: 16,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected ? AppColors.red : AppColors.ink,
            ),
          ),
          selected: selected,
          onSelected: enabled
              ? (v) {
                  controller.text = selected ? '' : o;
                  onChanged();
                }
              : null,
          showCheckmark: false,
          backgroundColor: AppColors.card,
          selectedColor: AppColors.redSoft,
          side: BorderSide(color: selected ? AppColors.red : AppColors.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        );
      }).toList(),
    );
  }
}

class _DateField extends StatelessWidget {
  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onPick;
  final String hint;

  const _DateField({
    required this.controller,
    required this.enabled,
    required this.onPick,
    this.hint = '例如 2026-12-25',
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      enabled: enabled,
      keyboardType: TextInputType.datetime,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
      decoration: InputDecoration(
        hintText: hint,
        suffixIcon: IconButton(
          onPressed: enabled ? onPick : null,
          icon: const Icon(
            Icons.calendar_month_outlined,
            color: AppColors.inkSub,
          ),
          tooltip: '选择日期',
        ),
      ),
    );
  }
}

class _PreviewLine extends StatelessWidget {
  final int moneyIn;
  final int moneyBack;

  const _PreviewLine({required this.moneyIn, required this.moneyBack});

  @override
  Widget build(BuildContext context) {
    final balance = moneyIn - moneyBack;
    String text;
    Color color;
    if (balance > 0) {
      text = '还欠对方 ${fmtYuan(balance)}（会出现在“待回礼”）';
      color = AppColors.red;
    } else if (balance == 0) {
      text = '刚好还清（会出现在“已回礼”）';
      color = AppColors.green;
    } else {
      text = '我方多送 ${fmtYuan(-balance)}（会出现在“已回礼”）';
      color = AppColors.amber;
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(Icons.calculate_outlined, size: 20, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: color,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}
