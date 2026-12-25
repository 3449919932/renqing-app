import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import 'theme.dart';
import 'widgets.dart';

class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = app.stats;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: '统计',
              leading: BackTextButton(onTap: () => Navigator.of(context).pop()),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 36),
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 12),
                    child: Text(
                      '不含回收站里的记录 · 正式库 v${app.main.version}',
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppColors.inkMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  _StatCard(
                    title: '待回礼（我方还欠）',
                    value: fmtYuan(s.totalDue),
                    sub: '共 ${s.dueCount} 笔 · 涉及 ${s.duePeople} 位亲友',
                    color: AppColors.red,
                    bg: AppColors.redSoft,
                    icon: Icons.redeem_outlined,
                  ),
                  _StatCard(
                    title: '收到总额（他给我）',
                    value: fmtYuan(s.totalIn),
                    sub: '所有记录里别人送来的钱合计',
                    color: AppColors.ink,
                    bg: AppColors.card,
                    icon: Icons.south_west,
                  ),
                  _StatCard(
                    title: '送出总额（我给他）',
                    value: fmtYuan(s.totalBack),
                    sub: '所有记录里我方送出去的钱合计',
                    color: AppColors.green,
                    bg: AppColors.greenSoft,
                    icon: Icons.north_east,
                  ),
                  _StatCard(
                    title: '已回礼',
                    value: '${s.doneCount} 笔',
                    sub: s.totalOver > 0
                        ? '其中我方多送合计 ${fmtYuan(s.totalOver)}'
                        : '已还清或我方多送的记录',
                    color: AppColors.green,
                    bg: AppColors.card,
                    icon: Icons.check_circle_outline,
                  ),
                  _StatCard(
                    title: '回收站',
                    value: '${s.deletedCount} 条',
                    sub: '已删除的记录不计入上面各项',
                    color: AppColors.inkSub,
                    bg: AppColors.card,
                    icon: Icons.delete_outline,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String title;
  final String value;
  final String sub;
  final Color color;
  final Color bg;
  final IconData icon;

  const _StatCard({
    required this.title,
    required this.value,
    required this.sub,
    required this.color,
    required this.bg,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        color: bg,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        child: Row(
          children: <Widget>[
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(icon, color: color, size: 26),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.inkSub,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 29,
                      fontWeight: FontWeight.w900,
                      color: color,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    sub,
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.inkSub,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
