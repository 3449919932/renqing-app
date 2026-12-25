import '../data/models.dart';
import '../domain/ledger.dart';
import 'format.dart';

String _csvCell(String raw) {
  var s = raw.replaceAll('\r', ' ').replaceAll('\n', ' ');
  if (s.contains(',') || s.contains('"')) {
    s = '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

/// 生成可用 Excel/WPS 打开的 CSV 清单（带 UTF-8 BOM，防中文乱码）。
String buildRecordsCsv(List<RecordModel> all) {
  final records = all.where((r) => !r.isDeleted).toList()
    ..sort((a, b) {
      final c = (a.eventDate.isEmpty ? '0000' : a.eventDate).compareTo(
        b.eventDate.isEmpty ? '0000' : b.eventDate,
      );
      if (c != 0) return c;
      return a.name.compareTo(b.name);
    });
  final buf = StringBuffer('\uFEFF');
  buf.writeln('姓名,关系,事由,事由日期,他给我们(元),我们给他(元),还欠(元),回礼日期,提醒日期,状态,备注');
  for (final r in records) {
    buf.writeln(
      <String>[
        r.name,
        r.relation,
        r.event,
        r.eventDate,
        (r.moneyIn / 100).toStringAsFixed(2),
        (r.moneyBack / 100).toStringAsFixed(2),
        (r.balance / 100).toStringAsFixed(2),
        r.backDate,
        r.remindDate,
        r.statusLabel,
        r.remark,
      ].map(_csvCell).join(','),
    );
  }
  return buf.toString();
}

/// 适合直接发家庭群/微信的文字汇总。
String buildSummaryText(List<RecordModel> all, {StatsSummary? stats}) {
  final s = stats ?? computeStats(all);
  final due = all.where((r) => r.isDue).toList()
    ..sort((a, b) => b.balance.compareTo(a.balance));
  final buf = StringBuffer();
  buf.writeln('【人情簿汇总】${todayYmd()}');
  buf.writeln('收到总额：${fmtYuan(s.totalIn)}（${s.doneCount + s.dueCount} 笔有效）');
  buf.writeln('送出总额：${fmtYuan(s.totalBack)}');
  buf.writeln('待回礼：${fmtYuan(s.totalDue)}，共 ${s.dueCount} 笔');
  if (due.isNotEmpty) {
    buf.writeln('');
    buf.writeln('待回礼明细：');
    for (final r in due.take(50)) {
      buf.writeln(
        '· ${r.name} ${r.event.isEmpty ? '' : r.event} 还欠 ${fmtYuan(r.balance)}${r.eventDate.isEmpty ? '' : '（${r.eventDate}）'}${r.remindDate.isEmpty ? '' : ' 提醒 ${r.remindDate}'}',
      );
    }
    if (due.length > 50) buf.writeln('…还有 ${due.length - 50} 笔，完整内容请打开人情簿查看');
  }
  return buf.toString();
}
