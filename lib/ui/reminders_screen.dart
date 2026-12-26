import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../data/models.dart';
import 'theme.dart';
import 'widgets.dart';

/// 独立提醒：只记“什么事 + 日期”，当天早上提醒一次。只读设备也能看。
class RemindersScreen extends StatelessWidget {
  const RemindersScreen({super.key});

  String _today() {
    final n = DateTime.now();
    String two(int x) => x.toString().padLeft(2, '0');
    return '${n.year}-${two(n.month)}-${two(n.day)}';
  }

  Future<void> _add(BuildContext context, AppState app) async {
    final titleCtrl = TextEditingController();
    var date = _today();
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) => AlertDialog(
            title: const Text('添加提醒', style: TextStyle(fontWeight: FontWeight.w900)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  TextField(
                    controller: titleCtrl,
                    autofocus: true,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                    decoration: const InputDecoration(
                      labelText: '什么事（例如：去江北参加婚礼）',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text('日期：$date', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final now = DateTime.now();
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: now,
                          firstDate: DateTime(now.year - 2),
                          lastDate: DateTime(now.year + 10),
                        );
                        if (picked == null) return;
                        String two(int x) => x.toString().padLeft(2, '0');
                        setState(() => date = '${picked.year}-${two(picked.month)}-${two(picked.day)}');
                      },
                      icon: const Icon(Icons.calendar_month_rounded),
                      label: const Text('选择日期', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text('当天早上提醒一次', style: TextStyle(fontSize: 14, color: AppColors.inkSub)),
                  if (err != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(err!, style: const TextStyle(color: AppColors.red, fontWeight: FontWeight.w700)),
                  ],
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消', style: TextStyle(fontSize: 17))),
              FilledButton(
                onPressed: () {
                  if (titleCtrl.text.trim().isEmpty) {
                    setState(() => err = '请填写什么事');
                    return;
                  }
                  Navigator.of(ctx).pop(true);
                },
                child: const Text('保存', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        );
      },
    );
    if (ok != true) {
      titleCtrl.dispose();
      return;
    }
    final res = await app.addReminder(title: titleCtrl.text, date: date);
    titleCtrl.dispose();
    if (!context.mounted) return;
    showAppSnack(context, res.message, error: !res.ok);
  }

  Future<void> _delete(BuildContext context, AppState app, ReminderItem r) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这条提醒？', style: TextStyle(fontWeight: FontWeight.w900)),
        content: Text('${r.title}\n${r.date}', style: const TextStyle(fontSize: 17, height: 1.6)),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('不删', style: TextStyle(fontSize: 17))),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            child: const Text('删除', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
    if (yes != true) return;
    final res = await app.deleteReminder(r.id);
    if (!context.mounted) return;
    showAppSnack(context, res.message, error: !res.ok);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final canEdit = app.role == AppRole.admin || app.role == AppRole.member;
    final list = app.reminders;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: '提醒',
              leading: BackTextButton(onTap: () => Navigator.of(context).pop()),
              trailing: canEdit
                  ? IconButton(
                      tooltip: '添加提醒',
                      onPressed: () => _add(context, app),
                      icon: const Icon(Icons.add_rounded, size: 32, color: AppColors.ink),
                    )
                  : null,
            ),
            Expanded(
              child: list.isEmpty
                  ? ListView(
                      children: const <Widget>[
                        SizedBox(height: 70),
                        EmptyHint(
                          icon: Icons.notifications_none_rounded,
                          title: '还没有提醒',
                          subtitle: '只记“什么事 + 日期”，到那天早上会提醒一次',
                        ),
                      ],
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
                      itemCount: list.length + (canEdit ? 1 : 0),
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        if (canEdit && index == 0) {
                          return SizedBox(
                            height: 56,
                            child: FilledButton.icon(
                              onPressed: () => _add(context, app),
                              icon: const Icon(Icons.add_rounded, size: 28),
                              label: const Text('添加提醒', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.red,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                              ),
                            ),
                          );
                        }
                        final r = list[index - (canEdit ? 1 : 0)];
                        final isPast = r.date.compareTo(_today()) < 0;
                        return Container(
                          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
                          decoration: BoxDecoration(
                            color: AppColors.card,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 58,
                                height: 62,
                                decoration: BoxDecoration(
                                  color: isPast ? AppColors.border : AppColors.redSoft,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  r.date.length >= 10 ? r.date.substring(5) : r.date,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                    color: isPast ? AppColors.inkMuted : AppColors.red,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  r.title,
                                  style: TextStyle(
                                    fontSize: 21,
                                    fontWeight: FontWeight.w800,
                                    color: isPast ? AppColors.inkMuted : AppColors.ink,
                                  ),
                                ),
                              ),
                              if (canEdit)
                                IconButton(
                                  tooltip: '删除提醒',
                                  onPressed: () => _delete(context, app, r),
                                  icon: const Icon(Icons.delete_outline, color: AppColors.inkMuted, size: 26),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
