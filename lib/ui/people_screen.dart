import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../data/models.dart';
import '../domain/ledger.dart';
import 'edit_screen.dart';
import 'person_avatar.dart';
import 'theme.dart';
import 'widgets.dart';

/// 按人查看全部往来：同名记录合并，显示累计收/送/还欠。
class PeopleScreen extends StatefulWidget {
  const PeopleScreen({super.key});

  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final q = _search.text.trim().toLowerCase();
    final all = app.people;
    final list = q.isEmpty
        ? all
        : all.where((p) => p.name.toLowerCase().contains(q)).toList();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: '按人查看',
              leading: BackTextButton(onTap: () => Navigator.of(context).pop()),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
                decoration: InputDecoration(
                  hintText: '输入姓名查找',
                  prefixIcon: const Icon(Icons.search_rounded, size: 24),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () => setState(() => _search.clear()),
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? const EmptyHint(
                      icon: Icons.people_outline_rounded,
                      title: '还没有记录',
                      subtitle: '点“＋ 记一笔”开始记账，这里会自动按人汇总',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 36),
                      itemCount: list.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (ctx, i) => _PersonCard(summary: list[i]),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PersonCard extends StatelessWidget {
  final PersonSummary summary;

  const _PersonCard({required this.summary});

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final bal = s.balance;
    final balText = bal > 0
        ? '还欠对方 ${fmtYuan(bal)}'
        : bal < 0
        ? '对方多给 ${fmtYuan(-bal)}'
        : '已两清';
    final balColor = bal > 0
        ? AppColors.red
        : bal < 0
        ? AppColors.amber
        : AppColors.green;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PersonDetailScreen(name: s.name),
        ),
      ),
      child: Row(
        children: <Widget>[
          PersonAvatar(name: s.name, size: 48),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        s.name,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    Text(
                      '${s.count} 笔',
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: AppColors.inkMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '他给我们 ${fmtYuan(s.totalIn)} · 我们给过 ${fmtYuan(s.totalBack)}',
                  style: const TextStyle(
                    fontSize: 14.5,
                    color: AppColors.inkSub,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  balText,
                  style: TextStyle(
                    fontSize: 16,
                    color: balColor,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: AppColors.inkMuted),
        ],
      ),
    );
  }
}

/// 单个亲友的全部往来记录。
class PersonDetailScreen extends StatelessWidget {
  final String name;

  const PersonDetailScreen({super.key, required this.name});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final records = app.recordsForPerson(name);
    var totalIn = 0;
    var totalBack = 0;
    for (final r in records) {
      totalIn += r.moneyIn;
      totalBack += r.moneyBack;
    }
    final bal = totalIn - totalBack;
    final canEdit = app.role == AppRole.admin || app.role == AppRole.member;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: name,
              leading: BackTextButton(onTap: () => Navigator.of(context).pop()),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 36),
                children: <Widget>[
                  AppCard(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '$name 的全部往来（${records.length} 笔）',
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: _SumBox(
                                label: '他给我们',
                                value: fmtYuan(totalIn),
                                color: AppColors.red,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _SumBox(
                                label: '我们给过',
                                value: fmtYuan(totalBack),
                                color: AppColors.green,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _SumBox(
                                label: bal >= 0 ? '还欠对方' : '对方多给',
                                value: fmtYuan(bal.abs()),
                                color: bal > 0
                                    ? AppColors.red
                                    : bal < 0
                                    ? AppColors.amber
                                    : AppColors.green,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (canEdit) ...<Widget>[
                    const SizedBox(height: 12),
                    GradientButton(
                      label: '给 $name 记一笔',
                      icon: Icons.add_rounded,
                      height: 50,
                      fontSize: 17,
                      colors: const <Color>[
                        AppColors.redLight,
                        AppColors.redDark,
                      ],
                      onPressed: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                EditScreen(isNew: true, initialName: name),
                          ),
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (records.isEmpty)
                    const EmptyHint(
                      icon: Icons.inbox_outlined,
                      title: '暂无记录',
                      subtitle: '可能记录在回收站里',
                    ),
                  ...records.map(
                    (r) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _PersonRecordCard(record: r),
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

class _SumBox extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _SumBox({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: <Widget>[
          Text(
            label,
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.inkSub,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 16,
                color: color,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PersonRecordCard extends StatelessWidget {
  final RecordModel record;

  const _PersonRecordCard({required this.record});

  @override
  Widget build(BuildContext context) {
    final r = record;
    final due = r.isDue;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(15, 12, 12, 12),
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => EditScreen(record: r))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '${r.event.isEmpty ? '未填事由' : r.event}${r.eventDate.isEmpty ? '' : ' · ${r.eventDate}'}',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: due ? AppColors.redSoft : AppColors.greenSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  r.statusLabel,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: due ? AppColors.red : AppColors.green,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '他给我们 ${fmtYuan(r.moneyIn)} · 我们给 ${fmtYuan(r.moneyBack)}',
            style: const TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: AppColors.inkSub,
            ),
          ),
          if (r.remindDate.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '回礼提醒：${r.remindDate}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppColors.amber,
                ),
              ),
            ),
          if (r.remark.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '备注：${r.remark}',
                style: const TextStyle(fontSize: 14, color: AppColors.inkSub),
              ),
            ),
          if (r.photo.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.photo_outlined,
                    size: 15,
                    color: AppColors.inkMuted,
                  ),
                  SizedBox(width: 4),
                  Text(
                    '有凭证照片（点开可查看）',
                    style: TextStyle(fontSize: 13, color: AppColors.inkMuted),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
