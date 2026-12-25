import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/bulk_import.dart';
import '../core/export_service.dart';
import '../core/format.dart';
import '../core/native_bridge.dart';
import '../data/models.dart';
import 'theme.dart';
import 'widgets.dart';

class ImportExportScreen extends StatefulWidget {
  const ImportExportScreen({super.key});

  @override
  State<ImportExportScreen> createState() => _ImportExportScreenState();
}

class _ImportExportScreenState extends State<ImportExportScreen> {
  final _importCtrl = TextEditingController();
  final _bulkCtrl = TextEditingController();
  String _preview = '';
  bool _busy = false;
  bool _bulkBusy = false;
  List<BulkImportLine>? _bulkParsed;

  @override
  void dispose() {
    _importCtrl.dispose();
    _bulkCtrl.dispose();
    super.dispose();
  }

  Future<void> _shareCsv() async {
    final app = AppScope.of(context);
    final list = app.main.list;
    final csv = buildRecordsCsv(list);
    try {
      await NativeBridge.shareFile(
        fileName: '人情簿清单_${todayYmd()}.csv',
        content: csv,
        mime: 'text/csv',
      );
    } catch (e) {
      if (mounted) {
        showAppSnack(
          context,
          '分享失败：${NativeBridge.friendlyError(e)}',
          error: true,
        );
      }
    }
  }

  Future<void> _shareSummary() async {
    final app = AppScope.of(context);
    final text = buildSummaryText(app.main.list, stats: app.stats);
    try {
      await NativeBridge.shareText(text, subject: '人情簿汇总 ${todayYmd()}');
    } catch (e) {
      if (mounted) {
        showAppSnack(
          context,
          '分享失败：${NativeBridge.friendlyError(e)}',
          error: true,
        );
      }
    } finally {
      if (mounted) {
        // 顺手留一份在剪贴板，分享失败或要自己粘贴时也能用。
        await Clipboard.setData(ClipboardData(text: text));
      }
    }
  }

  void _parseBulk() {
    setState(() {
      _bulkParsed = parseBulkImport(_bulkCtrl.text);
    });
  }

  Future<void> _doBulkImport() async {
    if (_bulkBusy) return;
    final app = AppScope.of(context);
    final parsed = _bulkParsed ?? parseBulkImport(_bulkCtrl.text);
    final valid = parsed
        .where((e) => e.record != null)
        .map((e) => e.record!)
        .toList();
    final errors = parsed.where((e) => e.error != null).toList();
    if (valid.isEmpty) {
      setState(() => _bulkParsed = parsed);
      showAppSnack(context, '没有可导入的有效行，请检查格式（至少要有姓名和金额）', error: true);
      return;
    }
    final ok = await showConfirmDialog(
      context,
      title: '批量导入旧账？',
      message:
          '共识别到 ${valid.length} 条有效记录${errors.isEmpty ? '' : '，另有 ${errors.length} 行格式不对会跳过'}。\n导入后会追加到正式账本并同步到仓库，不会删除现有记录。',
      confirmText: '导入 ${valid.length} 条',
    );
    if (ok != true || !mounted) return;
    FocusScope.of(context).unfocus();
    setState(() => _bulkBusy = true);
    try {
      final n = await app.importBulkRecords(valid);
      if (!mounted) return;
      _bulkCtrl.clear();
      setState(() => _bulkParsed = null);
      showAppSnack(context, '成功导入 $n 条旧账');
    } catch (e) {
      if (mounted) showAppSnack(context, '批量导入失败：$e', error: true);
    } finally {
      if (mounted) setState(() => _bulkBusy = false);
    }
  }

  Future<void> _export() async {
    final app = AppScope.of(context);
    final json = app.exportJson();
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    setState(() => _preview = json);
    showAppSnack(context, '已复制全部记录（${app.main.list.length} 条）到剪贴板，明文请小心保管');
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      showAppSnack(context, '剪贴板里没有文本', error: true);
      return;
    }
    setState(() => _importCtrl.text = text);
  }

  Future<void> _import() async {
    if (_busy) return;
    final app = AppScope.of(context);
    final text = _importCtrl.text.trim();
    if (text.isEmpty) {
      showAppSnack(context, '请先把导出的 JSON 粘贴到输入框', error: true);
      return;
    }
    final ok = await showConfirmDialog(
      context,
      title: '导入并合并？',
      message: '导入会按记录 id 合并：相同 id 覆盖原记录，新 id 追加；随后会同步推送到仓库。',
      confirmText: '导入并合并',
    );
    if (ok != true || !mounted) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final err = await app.importJson(text);
      if (!mounted) return;
      if (err == null) {
        _importCtrl.clear();
        showAppSnack(context, '导入完成并已同步');
      } else {
        showAppSnack(context, err, error: true);
      }
    } catch (e) {
      if (mounted) showAppSnack(context, '导入失败：$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (app.role != AppRole.admin) {
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              AppTopBar(
                title: '导入导出',
                leading: BackTextButton(
                  onTap: () => Navigator.of(context).pop(),
                ),
              ),
              const Expanded(
                child: EmptyHint(
                  icon: Icons.lock_outline,
                  title: '只有管理员可以导入导出',
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: '导入导出',
              leading: BackTextButton(onTap: () => Navigator.of(context).pop()),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  18,
                  8,
                  18,
                  36 + MediaQuery.of(context).viewInsets.bottom,
                ),
                children: <Widget>[
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        const Row(
                          children: <Widget>[
                            Icon(
                              Icons.share_outlined,
                              size: 24,
                              color: AppColors.red,
                            ),
                            SizedBox(width: 10),
                            Text(
                              '导出清单（发家庭群 / 打印）',
                              style: TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '“清单表格”会生成 CSV 文件，可直接用 Excel / WPS 打开或打印；\n“汇总文字”适合直接发到微信家庭群。都不含回收站里的记录。',
                          style: TextStyle(
                            fontSize: 15,
                            color: AppColors.inkSub,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 14),
                        GradientButton(
                          label: '分享清单表格（CSV）',
                          icon: Icons.table_chart_outlined,
                          height: 52,
                          fontSize: 18,
                          colors: const <Color>[
                            AppColors.redLight,
                            AppColors.redDark,
                          ],
                          onPressed: _shareCsv,
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _shareSummary,
                          icon: const Icon(Icons.chat_outlined, size: 21),
                          label: const Text(
                            '分享汇总文字（发微信群）',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.ink,
                            side: const BorderSide(color: AppColors.border),
                            minimumSize: const Size.fromHeight(50),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        const Row(
                          children: <Widget>[
                            Icon(
                              Icons.playlist_add_rounded,
                              size: 26,
                              color: AppColors.green,
                            ),
                            SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                '批量导入旧账（几十/上百条）',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '每行一条，用逗号或中文逗号分隔，例如：\n张三,结婚,800,2025-10-01,随礼\n或带表头：姓名,事由,他给我,我给他,日期,备注\n金额没写“元”，直接写 800 就是 800 元；没有日期的行会记为今天。',
                          style: TextStyle(
                            fontSize: 14.5,
                            color: AppColors.inkSub,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _bulkCtrl,
                          enabled: !_bulkBusy,
                          maxLines: 7,
                          minLines: 4,
                          onChanged: (_) {
                            if (_bulkParsed != null)
                              setState(() => _bulkParsed = null);
                          },
                          style: const TextStyle(fontSize: 15, height: 1.4),
                          decoration: const InputDecoration(
                            hintText:
                                '张三,结婚,800,2025-10-01,随礼\n李四,满月,200,2025-11-03',
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _bulkBusy
                                    ? null
                                    : () async {
                                        final data = await Clipboard.getData(
                                          Clipboard.kTextPlain,
                                        );
                                        final t = data?.text ?? '';
                                        if (!mounted) return;
                                        if (t.isEmpty) {
                                          showAppSnack(
                                            context,
                                            '剪贴板里没有文本',
                                            error: true,
                                          );
                                          return;
                                        }
                                        setState(() {
                                          _bulkCtrl.text = t;
                                          _bulkParsed = null;
                                        });
                                      },
                                icon: const Icon(
                                  Icons.content_paste_rounded,
                                  size: 19,
                                ),
                                label: const Text(
                                  '粘贴',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.ink,
                                  side: const BorderSide(
                                    color: AppColors.border,
                                  ),
                                  minimumSize: const Size.fromHeight(46),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _bulkBusy ? null : _parseBulk,
                                icon: const Icon(
                                  Icons.fact_check_outlined,
                                  size: 19,
                                ),
                                label: const Text(
                                  '检查内容',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.ink,
                                  side: const BorderSide(
                                    color: AppColors.border,
                                  ),
                                  minimumSize: const Size.fromHeight(46),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_bulkParsed != null) ...<Widget>[
                          const SizedBox(height: 10),
                          Builder(
                            builder: (_) {
                              final valid = _bulkParsed!
                                  .where((e) => e.record != null)
                                  .toList();
                              final errs = _bulkParsed!
                                  .where((e) => e.error != null)
                                  .toList();
                              return Container(
                                padding: const EdgeInsets.all(11),
                                decoration: BoxDecoration(
                                  color: errs.isEmpty
                                      ? AppColors.greenSoft
                                      : AppColors.amberSoft,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      '可导入 ${valid.length} 条${errs.isEmpty ? '' : '，${errs.length} 行有问题会跳过'}',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: errs.isEmpty
                                            ? AppColors.greenDark
                                            : AppColors.amber,
                                      ),
                                    ),
                                    if (valid.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(
                                          '示例：${valid.first.record!.name} ${valid.first.record!.event} ${fmtYuan(valid.first.record!.moneyIn)}',
                                          style: const TextStyle(
                                            fontSize: 14,
                                            color: AppColors.inkSub,
                                          ),
                                        ),
                                      ),
                                    ...errs
                                        .take(5)
                                        .map(
                                          (e) => Padding(
                                            padding: const EdgeInsets.only(
                                              top: 3,
                                            ),
                                            child: Text(
                                              '第 ${e.lineNo} 行：${e.error}',
                                              style: const TextStyle(
                                                fontSize: 13.5,
                                                color: AppColors.red,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ),
                                    if (errs.length > 5)
                                      Text(
                                        '…还有 ${errs.length - 5} 行错误',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: AppColors.red,
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                        const SizedBox(height: 10),
                        GradientButton(
                          label: _bulkBusy ? '导入中…' : '批量导入并同步',
                          icon: Icons.download_done_rounded,
                          busy: _bulkBusy,
                          height: 50,
                          fontSize: 18,
                          colors: const <Color>[
                            AppColors.greenLight,
                            AppColors.greenDark,
                          ],
                          onPressed: _bulkBusy ? null : _doBulkImport,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        const Row(
                          children: <Widget>[
                            Icon(
                              Icons.file_upload_outlined,
                              size: 24,
                              color: AppColors.green,
                            ),
                            SizedBox(width: 10),
                            Text(
                              '导出（备份）',
                              style: TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '把全部记录（含回收站）导成 JSON 文本并复制到剪贴板，可粘贴到微信收藏或备忘录保存。\n注意：导出内容是明文，请只保存在自己信任的地方。',
                          style: TextStyle(
                            fontSize: 15,
                            color: AppColors.inkSub,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 14),
                        GradientButton(
                          label: '复制全部记录（JSON）',
                          icon: Icons.copy_all_outlined,
                          height: 52,
                          fontSize: 19,
                          colors: const <Color>[
                            AppColors.greenLight,
                            AppColors.greenDark,
                          ],
                          onPressed: _export,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        const Row(
                          children: <Widget>[
                            Icon(
                              Icons.file_download_outlined,
                              size: 24,
                              color: AppColors.red,
                            ),
                            SizedBox(width: 10),
                            Text(
                              '导入（合并）',
                              style: TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '把之前导出的 JSON 粘贴到下面，点“导入并合并”。相同 id 的记录会被覆盖，新 id 会追加。',
                          style: TextStyle(
                            fontSize: 15,
                            color: AppColors.inkSub,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _importCtrl,
                          enabled: !_busy,
                          maxLines: 6,
                          minLines: 4,
                          style: const TextStyle(fontSize: 14, height: 1.4),
                          decoration: const InputDecoration(
                            hintText: '把导出的 JSON 粘贴到这里…',
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _busy ? null : _paste,
                                icon: const Icon(Icons.content_paste, size: 20),
                                label: const Text(
                                  '从剪贴板粘贴',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.ink,
                                  side: const BorderSide(
                                    color: AppColors.border,
                                  ),
                                  minimumSize: const Size.fromHeight(48),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: GradientButton(
                                label: _busy ? '导入中…' : '导入并合并',
                                busy: _busy,
                                height: 48,
                                fontSize: 17,
                                colors: const <Color>[
                                  AppColors.redLight,
                                  AppColors.redDark,
                                ],
                                onPressed: _busy ? null : _import,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (_preview.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 14),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Text(
                            '已导出的内容预览',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppColors.inkSub,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 220),
                            child: SingleChildScrollView(
                              child: SelectableText(
                                _preview,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.ink,
                                  height: 1.4,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
