import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../data/models.dart';
import 'theme.dart';
import 'widgets.dart';

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  String _year = '全部';

  String _recordDate(RecordModel r) {
    if (r.eventDate.isNotEmpty && r.eventDate.length >= 4) {
      return r.eventDate;
    }
    return dateOnly(r.createTime);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = app.stats;
    final all = app.main.list.where((r) => !r.isDeleted).toList();
    final years = <String>{};
    for (final r in all) {
      final d = _recordDate(r);
      if (d.length >= 4) years.add(d.substring(0, 4));
    }
    final yearList = years.toList()..sort((a, b) => b.compareTo(a));
    final filtered = _year == '全部'
        ? all
        : all.where((r) => _recordDate(r).startsWith(_year)).toList();

    // 年度汇总
    final yearMap = <String, List<int>>{}; // [in, back, count]
    for (final r in all) {
      final y = _recordDate(r);
      final key = y.length >= 4 ? y.substring(0, 4) : '未填日期';
      final e = yearMap.putIfAbsent(key, () => <int>[0, 0, 0]);
      e[0] += r.moneyIn;
      e[1] += r.moneyBack;
      e[2] += 1;
    }
    final yearRows = yearMap.entries.toList()
      ..sort((a, b) => b.key.compareTo(a.key));

    // 按月汇总
    final monthMap = <String, List<int>>{};
    for (final r in filtered) {
      final d = _recordDate(r);
      final key = d.length >= 7 ? d.substring(0, 7) : '未填日期';
      final e = monthMap.putIfAbsent(key, () => <int>[0, 0, 0]);
      e[0] += r.moneyIn;
      e[1] += r.moneyBack;
      e[2] += 1;
    }
    final monthRows = monthMap.entries.toList()
      ..sort((a, b) => b.key.compareTo(a.key));

    // 事由分类
    final eventMap = <String, List<int>>{};
    for (final r in filtered) {
      final key = r.event.trim().isEmpty ? '未填事由' : r.event.trim();
      final e = eventMap.putIfAbsent(key, () => <int>[0, 0, 0]);
      e[0] += r.moneyIn;
      e[1] += r.moneyBack;
      e[2] += 1;
    }
    final eventRows = eventMap.entries.toList()
      ..sort((a, b) => b.value[2].compareTo(a.value[2]));

    var fIn = 0;
    var fBack = 0;
    for (final r in filtered) {
      fIn += r.moneyIn;
      fBack += r.moneyBack;
    }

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
                    padding: const EdgeInsets.only(left: 4, bottom: 10),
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
                    title: '已回礼（全部结清）',
                    value: '${s.doneCount} 笔',
                    sub: '他给我和我给他一样多的记录',
                    color: AppColors.green,
                    bg: AppColors.card,
                    icon: Icons.check_circle_outline,
                  ),
                  _StatCard(
                    title: '已送礼（多送 / 纯送礼）',
                    value: '${s.giftCount} 笔',
                    sub: s.totalOver > 0
                        ? '我比对方多送合计 ${fmtYuan(s.totalOver)}'
                        : '我给他更多的记录',
                    color: AppColors.amber,
                    bg: AppColors.amberSoft,
                    icon: Icons.card_giftcard_rounded,
                  ),
                  _StatCard(
                    title: '回收站',
                    value: '${s.deletedCount} 条',
                    sub: '已删除的记录不计入上面各项',
                    color: AppColors.inkSub,
                    bg: AppColors.card,
                    icon: Icons.delete_outline,
                  ),

                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      const Expanded(
                        child: Text(
                          '按年 / 月 / 事由详细统计',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                      DropdownButton<String>(
                        value: _year,
                        underline: const SizedBox.shrink(),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.red,
                        ),
                        items: <String>['全部', ...yearList]
                            .map(
                              (y) => DropdownMenuItem<String>(
                                value: y,
                                child: Text(y == '全部' ? '全部年份' : '$y 年'),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _year = v);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_year != '全部')
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        '$_year 年：收到 ${fmtYuan(fIn)} · 送出 ${fmtYuan(fBack)} · 共 ${filtered.length} 笔',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.inkSub,
                        ),
                      ),
                    ),

                  _GroupCard(
                    title: '按年汇总（全部年份）',
                    icon: Icons.calendar_today_rounded,
                    rows: yearRows
                        .map(
                          (e) => _StatRow(
                            label: e.key.length >= 4 ? '${e.key} 年' : e.key,
                            line1:
                                '收到 ${fmtYuan(e.value[0])} · 送出 ${fmtYuan(e.value[1])}',
                            line2: '${e.value[2]} 笔',
                            color: AppColors.red,
                          ),
                        )
                        .toList(),
                  ),
                  _GroupCard(
                    title: '按事由分类${_year == '全部' ? '' : '（$_year 年）'}',
                    icon: Icons.category_outlined,
                    rows: eventRows
                        .map(
                          (e) => _StatRow(
                            label: e.key,
                            line1:
                                '收到 ${fmtYuan(e.value[0])} · 送出 ${fmtYuan(e.value[1])}',
                            line2: '${e.value[2]} 笔',
                            color: AppColors.green,
                          ),
                        )
                        .toList(),
                    emptyText: '没有记录',
                  ),
                  _GroupCard(
                    title: '按月汇总${_year == '全部' ? '' : '（$_year 年）'}',
                    icon: Icons.date_range_rounded,
                    rows: monthRows
                        .map(
                          (e) => _StatRow(
                            label: e.key,
                            line1:
                                '收到 ${fmtYuan(e.value[0])} · 送出 ${fmtYuan(e.value[1])}',
                            line2: '${e.value[2]} 笔',
                            color: AppColors.amber,
                          ),
                        )
                        .toList(),
                    emptyText: '没有记录',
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

class _GroupCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<_StatRow> rows;
  final String emptyText;

  const _GroupCard({
    required this.title,
    required this.icon,
    required this.rows,
    this.emptyText = '暂无数据',
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, size: 21, color: AppColors.red),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: AppColors.ink,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  emptyText,
                  style: const TextStyle(
                    fontSize: 15,
                    color: AppColors.inkMuted,
                  ),
                ),
              )
            else
              ...rows.map(
                (r) => Container(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: AppColors.border, width: 0.6),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              r.label,
                              style: const TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w900,
                                color: AppColors.ink,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              r.line1,
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.inkSub,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        r.line2,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: r.color,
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

class _StatRow {
  final String label;
  final String line1;
  final String line2;
  final Color color;

  const _StatRow({
    required this.label,
    required this.line1,
    required this.line2,
    required this.color,
  });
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
