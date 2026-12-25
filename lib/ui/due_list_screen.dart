import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../data/models.dart';
import 'edit_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// 待回礼列表：只显示 姓名、金额（还欠多少）、备注。
class DueListScreen extends StatelessWidget {
  const DueListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final list = app.dueRecords;
    final canEdit = app.role == AppRole.admin || app.role == AppRole.member;
    final total = list.fold<int>(0, (s, r) => s + r.balance);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: '待回礼',
              leading: BackTextButton(onTap: () => Navigator.of(context).pop()),
            ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.red,
                onRefresh: () async {
                  final ok = await app.refresh();
                  if (context.mounted && !ok && app.lastSyncError != null) {
                    showAppSnack(context, app.lastSyncError!, error: true);
                  }
                },
                child: list.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const <Widget>[
                          SizedBox(height: 70),
                          EmptyHint(
                            icon: Icons.redeem_outlined,
                            title: '没有待回礼',
                            subtitle: '别人送来的礼都已经回完，或者还没有开始记账',
                          ),
                        ],
                      )
                    : ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(20, 6, 20, 36),
                        itemCount: list.length + 1,
                        separatorBuilder: (_, __) => const SizedBox(height: 14),
                        itemBuilder: (context, index) {
                          if (index == 0) {
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 2, left: 4),
                              child: Text(
                                '共 ${list.length} 笔 · 合计还欠 ${fmtYuan(total)}',
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.inkSub),
                              ),
                            );
                          }
                          final r = list[index - 1];
                          return _DueCard(record: r, onTap: canEdit ? () => _openEdit(context, r) : null);
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openEdit(BuildContext context, RecordModel r) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => EditScreen(record: r, isNew: false)));
  }
}

class _DueCard extends StatelessWidget {
  final RecordModel record;
  final VoidCallback? onTap;

  const _DueCard({required this.record, this.onTap});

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
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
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
                      style: const TextStyle(fontSize: 31, fontWeight: FontWeight.w900, color: AppColors.ink),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    fmtYuan(record.balance),
                    style: const TextStyle(fontSize: 31, fontWeight: FontWeight.w900, color: AppColors.red, letterSpacing: -0.5),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                record.remark.trim().isEmpty ? ' ' : record.remark.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 17, color: AppColors.inkSub, height: 1.4),
              ),
            ],
          ),
        ),
      ),
    );
  }
}