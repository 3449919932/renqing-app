import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../data/models.dart';
import 'edit_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// 已回礼列表：显示 什么事情、时间回的礼、他给我多少、我给他多少。
class DoneListScreen extends StatelessWidget {
  const DoneListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final list = app.doneRecords;
    final canEdit = app.role == AppRole.admin || app.role == AppRole.member;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: '已回礼',
              leading: BackTextButton(onTap: () => Navigator.of(context).pop()),
              trailing: canEdit
                  ? IconButton(
                      onPressed: () => _openAdd(context),
                      tooltip: '新增记录',
                      icon: const Icon(Icons.add_rounded, size: 32, color: AppColors.ink),
                    )
                  : null,
            ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.green,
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
                            icon: Icons.check_circle_outline,
                            title: '还没有已回礼',
                            subtitle: '把欠下的人情回掉以后，记录会出现在这里',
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
                                '共 ${list.length} 笔已回礼',
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.inkSub),
                              ),
                            );
                          }
                          final r = list[index - 1];
                          return _DoneCard(record: r, onTap: canEdit ? () => _openEdit(context, r) : null);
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

  void _openAdd(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EditScreen(isNew: true, defaultDone: true)));
  }
}

class _DoneCard extends StatelessWidget {
  final RecordModel record;
  final VoidCallback? onTap;

  const _DoneCard({required this.record, this.onTap});

  @override
  Widget build(BuildContext context) {
    final event = record.event.trim().isEmpty ? '礼金' : record.event.trim();
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: <InlineSpan>[
                          TextSpan(
                            text: event,
                            style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, color: AppColors.ink),
                          ),
                          if (record.name.trim().isNotEmpty)
                            TextSpan(
                              text: '  ·  ${record.name}',
                              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: AppColors.inkSub),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      '${record.displayBackDate} 回礼',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.inkSub),
                    ),
                  ),
                ],
              ),
              if (record.remark.trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  record.remark.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, color: AppColors.inkSub),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _AmountCol(
                      label: '他给我',
                      amount: fmtYuan(record.moneyIn),
                      color: AppColors.ink,
                    ),
                  ),
                  Container(width: 1, height: 34, color: AppColors.border),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _AmountCol(
                      label: '我给他',
                      amount: fmtYuan(record.moneyBack),
                      color: AppColors.green,
                    ),
                  ),
                ],
              ),
              if (record.balance < 0) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  '我方多送 ${fmtYuan(-record.balance)}',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.amber),
                ),
              ],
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
  final Color color;

  const _AmountCol({required this.label, required this.amount, required this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: const TextStyle(fontSize: 14, color: AppColors.inkMuted, fontWeight: FontWeight.w600)),
        const SizedBox(height: 3),
        Text(amount, style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900, color: color, letterSpacing: -0.3)),
      ],
    );
  }
}