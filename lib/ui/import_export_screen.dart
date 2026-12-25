import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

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
  String _preview = '';
  bool _busy = false;

  @override
  void dispose() {
    _importCtrl.dispose();
    super.dispose();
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

// 保留给后续版本：按人汇总（暂未在主界面展示）。
class PersonSummary {
  final String name;
  int totalIn = 0;
  int totalBack = 0;

  PersonSummary(this.name);
}
