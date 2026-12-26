import '../core/format.dart';
import '../data/models.dart';

/// 待审申请与原记录的差异行，用于审核页展示。
class DiffRow {
  final String field;
  final String oldValue;
  final String newValue;

  DiffRow(this.field, this.oldValue, this.newValue);
}

List<DiffRow> diffPending(MainData main, PendingApply p) {
  final type = p.changeType;
  final incoming = p.data;
  RecordModel? old;
  for (final r in main.list) {
    if (r.id == incoming.id) {
      old = r;
      break;
    }
  }

  String describe(RecordModel? r) {
    if (r == null) return '（无）';
    final parts = <String>[];
    if (r.name.isNotEmpty) parts.add('姓名 ${r.name}');
    if (r.relation.isNotEmpty) parts.add('关系 ${r.relation}');
    if (r.event.isNotEmpty) parts.add('事由 ${r.event}');
    if (r.eventDate.isNotEmpty) parts.add('日期 ${r.eventDate}');
    parts.add('他给我 ${fmtYuan(r.moneyIn)}');
    parts.add('我给他 ${fmtYuan(r.moneyBack)}');
    if (r.backDate.isNotEmpty) parts.add('回礼日期 ${r.backDate}');
    if (r.remark.isNotEmpty) parts.add('备注 ${r.remark}');
    return parts.join('，');
  }

  if (type == 'delete') {
    return <DiffRow>[
      DiffRow('操作', '保留', '删除（移入回收站）'),
      DiffRow('原记录', old == null ? '（未找到，可能已被删除）' : describe(old), '—'),
    ];
  }
  if (type == 'create') {
    return <DiffRow>[
      DiffRow('操作', '—', '新增记录'),
      DiffRow('内容', '—', describe(incoming)),
    ];
  }
  // update
  final o = old;
  if (o == null) {
    return <DiffRow>[
      DiffRow('操作', '—', '修改记录'),
      DiffRow('提示', '原记录不存在（可能已被删除）', '—'),
      DiffRow('新内容', '—', describe(incoming)),
    ];
  }
  final rows = <DiffRow>[];
  void cmp(String field, String a, String b) {
    if (a != b) rows.add(DiffRow(field, a, b));
  }

  cmp('姓名', o.name, incoming.name);
  cmp('关系', o.relation, incoming.relation);
  cmp('事由', o.event, incoming.event);
  cmp('事由日期', o.eventDate, incoming.eventDate);
  cmp('他给我', fmtYuan(o.moneyIn), fmtYuan(incoming.moneyIn));
  cmp('我给他', fmtYuan(o.moneyBack), fmtYuan(incoming.moneyBack));
  cmp('回礼日期', o.backDate, incoming.backDate);
  cmp('备注', o.remark, incoming.remark);
  final oldStatus = o.isDeleted ? '回收站中' : o.statusLabel;
  final newTmp = incoming.copyWith(isDeleted: o.isDeleted);
  final newStatus = newTmp.isDeleted ? '回收站中' : newTmp.statusLabel;
  cmp('状态', oldStatus, newStatus);
  if (rows.isEmpty) rows.add(DiffRow('提示', '内容没有变化', '—'));
  return rows;
}

/// 把一条待审申请合并进正式库，返回新的 MainData（不修改入参）。
/// 无法应用时抛 FormatException。
MainData applyPending(MainData main, PendingApply p, {String? nowIso}) {
  final now = nowIso ?? nowIsoStr();
  final list = main.list.map((e) => RecordModel.fromJson(e.toJson())).toList();
  final incoming = p.data;
  final idx = list.indexWhere((r) => r.id == incoming.id);

  switch (p.changeType) {
    case 'create':
      if (idx >= 0) {
        final old = list[idx];
        list[idx] = incoming.copyWith(
          createTime: old.createTime.isEmpty ? now : old.createTime,
          updateTime: now,
          isDeleted: false,
        );
      } else {
        list.add(
          incoming.copyWith(
            createTime: incoming.createTime.isEmpty ? now : incoming.createTime,
            updateTime: now,
            isDeleted: false,
          ),
        );
      }
      break;
    case 'update':
      if (idx < 0) {
        throw const FormatException('原记录不存在，可能已被删除，无法合并修改');
      }
      final old = list[idx];
      list[idx] = incoming.copyWith(
        id: old.id,
        createTime: old.createTime,
        updateTime: now,
        isDeleted: old.isDeleted,
      );
      break;
    case 'delete':
      if (idx < 0) {
        throw const FormatException('要删除的记录不存在');
      }
      list[idx] = list[idx].copyWith(isDeleted: true, updateTime: now);
      break;
    case 'restore':
      if (idx < 0) {
        throw const FormatException('要恢复的记录不存在');
      }
      list[idx] = list[idx].copyWith(isDeleted: false, updateTime: now);
      break;
    default:
      throw FormatException('未知的申请类型：${p.changeType}');
  }

  return MainData(
    version: main.version + 1,
    updatedAt: now,
    list: list,
    reminders: main.reminders,
  );
}

/// 统计汇总（不含回收站记录）。
class StatsSummary {
  int totalIn = 0; // 收到总额
  int totalBack = 0; // 送出总额
  int totalDue = 0; // 我方还欠（待回礼总额）
  int totalOver = 0; // 已送礼总额（含纯送礼和多送）
  int dueCount = 0;
  int doneCount = 0; // 已回礼（结清）笔数
  int giftCount = 0; // 已送礼笔数
  int deletedCount = 0;
  int duePeople = 0;
}

StatsSummary computeStats(List<RecordModel> all) {
  final s = StatsSummary();
  final dueNames = <String>{};
  for (final r in all) {
    if (r.isDeleted) {
      s.deletedCount++;
      continue;
    }
    s.totalIn += r.moneyIn;
    s.totalBack += r.moneyBack;
    if (r.isDue) {
      s.dueCount++;
      s.totalDue += r.balance;
      dueNames.add(r.name.trim());
    } else if (r.isReturned) {
      s.doneCount++;
    } else if (r.isGiftGiven) {
      s.giftCount++;
      s.totalOver += -r.balance;
    }
  }
  s.duePeople = dueNames.where((e) => e.isNotEmpty).length;
  return s;
}

String _normSearchText(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'\s+'), '');

/// 按姓名、关系、事由、备注筛选记录；忽略空格和大小写，空查询返回全部。
List<RecordModel> filterRecordsByQuery(
  List<RecordModel> records,
  String query,
) {
  final q = _normSearchText(query);
  if (q.isEmpty) return records;
  return records.where((r) {
    final hay = _normSearchText('${r.name}${r.relation}${r.event}${r.remark}');
    return hay.contains(q);
  }).toList();
}

/// 按人汇总的往来情况。
class PersonSummary {
  final String name;
  final int totalIn;
  final int totalBack;
  final int count;

  const PersonSummary({
    required this.name,
    required this.totalIn,
    required this.totalBack,
    required this.count,
  });

  int get balance => totalIn - totalBack; // >0 我们欠对方；<0 对方多给
}

/// 把所有未删除记录按姓名聚合（同名合并，忽略前后空格）。
List<PersonSummary> computePeople(List<RecordModel> all) {
  final map = <String, List<int>>{}; // [totalIn, totalBack, count]
  for (final r in all) {
    if (r.isDeleted) continue;
    final name = r.name.trim();
    if (name.isEmpty) continue;
    final e = map.putIfAbsent(name, () => <int>[0, 0, 0]);
    e[0] += r.moneyIn;
    e[1] += r.moneyBack;
    e[2] += 1;
  }
  final out = map.entries
      .map(
        (e) => PersonSummary(
          name: e.key,
          totalIn: e.value[0],
          totalBack: e.value[1],
          count: e.value[2],
        ),
      )
      .toList();
  out.sort((a, b) {
    final c = b.balance.compareTo(a.balance);
    if (c != 0) return c;
    return b.count.compareTo(a.count);
  });
  return out;
}

/// 对比草稿与旧记录，写成人话，用于修改历史。
String describeRecordEdit(RecordModel? old, RecordModel draft) {
  final parts = <String>[];
  void cmp(String label, String a, String b) {
    if (a != b) {
      parts.add(a.isEmpty ? '$label 改为“$b”' : '$label 从“$a”改为“$b”');
    }
  }

  if (old == null) {
    return '新增：${draft.name} ${draft.event} 他给${fmtYuan(draft.moneyIn)} 我给${fmtYuan(draft.moneyBack)}';
  }
  cmp('姓名', old.name, draft.name);
  cmp('关系', old.relation, draft.relation);
  cmp('事由', old.event, draft.event);
  cmp('事由日期', old.eventDate, draft.eventDate);
  cmp('他给我', fmtYuan(old.moneyIn), fmtYuan(draft.moneyIn));
  cmp('我给他', fmtYuan(old.moneyBack), fmtYuan(draft.moneyBack));
  cmp('回礼日期', old.backDate, draft.backDate);
  cmp('备注', old.remark, draft.remark);
  if (old.photo != draft.photo) {
    parts.add(draft.photo.isEmpty ? '删除了凭证照片' : '更换了凭证照片');
  }
  final os = old.isDeleted ? '回收站中' : old.statusLabel;
  final ns = draft.isDeleted ? '回收站中' : draft.statusLabel;
  if (os != ns) parts.add('状态从“$os”变为“$ns”');
  return parts.isEmpty ? '保存（内容无变化）' : parts.join('；');
}


/// 把旧版记录里的 remindDate 迁移成独立的 Simple 提醒（保留原记录字段不动，避免旧数据丢失）。
/// 返回 (新 MainData, 是否新增了提醒)。
(MainData, bool) migrateLegacyReminders(MainData data) {
  final existingIds = data.reminders.map((e) => e.id).toSet();
  final added = <ReminderItem>[];
  final now = nowIso();
  for (final r in data.list) {
    if (r.isDeleted) continue;
    final d = r.remindDate.trim();
    if (d.isEmpty || !isValidYmd(d)) continue;
    final id = 'legacy_${r.id}';
    if (existingIds.contains(id)) continue;
    final n = r.name.trim().isEmpty ? '亲友' : r.name.trim();
    final e = r.event.trim();
    added.add(
      ReminderItem(
        id: id,
        title: e.isEmpty ? '$n 的事' : '$n $e',
        date: d,
        createTime: now,
        updateTime: now,
      ),
    );
  }
  if (added.isEmpty) return (data, false);
  return (
    MainData(
      version: data.version,
      updatedAt: data.updatedAt,
      list: data.list,
      reminders: <ReminderItem>[...data.reminders, ...added],
    ),
    true,
  );
}

/// 提醒排序：日期从近到远。
List<ReminderItem> sortReminders(List<ReminderItem> items) {
  final out = List<ReminderItem>.from(items);
  out.sort((a, b) {
    final c = a.date.compareTo(b.date);
    if (c != 0) return c;
    return a.createTime.compareTo(b.createTime);
  });
  return out;
}
