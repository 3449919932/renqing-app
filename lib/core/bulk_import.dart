import '../data/models.dart';
import 'format.dart';

/// 每条解析结果：成功得到记录，或给出错误说明。
class BulkImportLine {
  final int lineNo;
  final RecordModel? record;
  final String? error;

  const BulkImportLine({required this.lineNo, this.record, this.error});
}

/// 解析批量导入文本。
/// 支持带表头（姓名/事由/他给我/我给他/日期/备注）的 CSV/制表符文本；
/// 不带表头时支持：
///   姓名,金额  → 事由记「接收」，金额记他给我
///   姓名,事由,金额
///   姓名,事由,金额,日期
///   姓名,事由,金额,日期,备注
///   姓名,事由,他给我,我给他,日期,备注
List<BulkImportLine> parseBulkImport(String text) {
  final out = <BulkImportLine>[];
  final lines = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n');
  var isFirstNonEmpty = true;
  List<String>? header;
  // 列角色：name, event, moneyIn, moneyBack, date, remark
  List<String> cols = const ['name', 'event', 'moneyIn', 'date', 'remark'];

  String normHeader(String s) {
    final t = s.trim().toLowerCase().replaceAll(' ', '');
    if (t.contains('姓名') || t == 'name' || t.contains('名字')) return 'name';
    if (t.contains('事由') || t.contains('事项') || t == 'event') return 'event';
    if (t.contains('他给') ||
        t.contains('收') ||
        t.contains('进账') ||
        t == 'moneyin')
      return 'moneyIn';
    if (t.contains('我给') ||
        t.contains('送') ||
        t.contains('回礼金额') ||
        t == 'moneyback')
      return 'moneyBack';
    if (t.contains('日期') || t == 'date') return 'date';
    if (t.contains('备注') || t == 'remark' || t == 'note') return 'remark';
    if (t.contains('提醒')) return 'remind';
    if (t.contains('关系')) return 'relation';
    return '';
  }

  for (var i = 0; i < lines.length; i++) {
    final raw = lines[i].trim();
    if (raw.isEmpty) continue;
    final cells = _splitLine(raw);
    if (isFirstNonEmpty) {
      isFirstNonEmpty = false;
      final mapped = cells.map(normHeader).toList();
      final hasName = mapped.contains('name');
      final hasMoney =
          mapped.contains('moneyIn') || mapped.contains('moneyBack');
      if (hasName && (hasMoney || mapped.contains('event'))) {
        header = mapped;
        cols = mapped;
        continue;
      }
    }
    final map = <String, String>{};
    for (var c = 0; c < cells.length; c++) {
      String role;
      if (header != null) {
        role = c < cols.length ? cols[c] : '';
      } else {
        final defaultCols = cells.length == 2
            ? const ['name', 'moneyIn']
            : cells.length >= 6
            ? const ['name', 'event', 'moneyIn', 'moneyBack', 'date', 'remark']
            : const ['name', 'event', 'moneyIn', 'date', 'remark'];
        role = c < defaultCols.length ? defaultCols[c] : '';
      }
      if (role.isNotEmpty && !map.containsKey(role))
        map[role] = cells[c].trim();
    }
    final name = (map['name'] ?? '').trim();
    if (name.isEmpty) {
      out.add(BulkImportLine(lineNo: i + 1, error: '缺少姓名'));
      continue;
    }
    final event = (map['event'] ?? '').trim();
    var inRaw = (map['moneyIn'] ?? '').trim();
    var backRaw = (map['moneyBack'] ?? '').trim();
    int inCents = 0;
    int backCents = 0;
    if (inRaw.isNotEmpty) {
      final v = parseYuanToCents(inRaw);
      if (v == null) {
        out.add(BulkImportLine(lineNo: i + 1, error: '金额“$inRaw”格式不对'));
        continue;
      }
      inCents = v;
    }
    if (backRaw.isNotEmpty) {
      final v = parseYuanToCents(backRaw);
      if (v == null) {
        out.add(BulkImportLine(lineNo: i + 1, error: '回礼金额“$backRaw”格式不对'));
        continue;
      }
      backCents = v;
    }
    if (inCents == 0 && backCents == 0) {
      out.add(BulkImportLine(lineNo: i + 1, error: '缺少有效金额'));
      continue;
    }
    var dateRaw = (map['date'] ?? '').trim();
    String dateYmd = '';
    if (dateRaw.isNotEmpty) {
      dateYmd = normalizeDate(dateRaw);
      if (dateYmd.isEmpty) {
        out.add(BulkImportLine(lineNo: i + 1, error: '日期“$dateRaw”无法识别'));
        continue;
      }
    }
    var remind = '';
    if ((map['remind'] ?? '').trim().isNotEmpty) {
      remind = normalizeDate(map['remind']!.trim());
    }
    final now = nowIsoStr();
    out.add(
      BulkImportLine(
        lineNo: i + 1,
        record: RecordModel(
          id: genUuid(),
          name: name,
          relation: (map['relation'] ?? '').trim(),
          event: event.isEmpty ? (inCents > 0 ? '接收' : '回礼') : event,
          eventDate: dateYmd,
          moneyIn: inCents,
          moneyBack: backCents,
          backDate: '',
          remark: (map['remark'] ?? '').trim(),
          remindDate: remind,
          createTime: now,
          updateTime: now,
          history: <RecordChange>[
            RecordChange(
              time: now,
              user: '管理员',
              action: '批量导入',
              detail: '导入旧账',
            ),
          ],
        ),
      ),
    );
  }
  return out;
}

List<String> _splitLine(String line) {
  String sep = ',';
  if (line.contains('\t')) {
    sep = '\t';
  } else if (line.contains('，') && !line.contains(',')) {
    sep = '，';
  }
  final cells = <String>[];
  final buf = StringBuffer();
  var inQuote = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (ch == '"') {
      if (inQuote && i + 1 < line.length && line[i + 1] == '"') {
        buf.write('"');
        i++;
      } else {
        inQuote = !inQuote;
      }
    } else if (!inQuote && sep == ',' && ch == ',') {
      cells.add(buf.toString());
      buf.clear();
    } else if (!inQuote && sep == '，' && ch == '，') {
      cells.add(buf.toString());
      buf.clear();
    } else if (!inQuote && sep == '\t' && ch == '\t') {
      cells.add(buf.toString());
      buf.clear();
    } else {
      buf.write(ch);
    }
  }
  cells.add(buf.toString());
  return cells.map((e) => e.trim()).toList();
}

/// 把 2026-1-5 / 2026/1/5 / 2026年1月5日 / 20260105 统一成 yyyy-MM-dd；失败返回空串。
String normalizeDate(String raw) {
  var s = raw
      .trim()
      .replaceAll('年', '-')
      .replaceAll('月', '-')
      .replaceAll('日', '');
  s = s.replaceAll('/', '-').replaceAll('.', '-');
  if (RegExp(r'^\d{8}$').hasMatch(s)) {
    s = '${s.substring(0, 4)}-${s.substring(4, 6)}-${s.substring(6, 8)}';
  }
  final m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(s);
  if (m == null) return '';
  final y = int.parse(m.group(1)!);
  final mo = int.parse(m.group(2)!);
  final d = int.parse(m.group(3)!);
  final dt = DateTime(y, mo, d);
  if (dt.year != y || dt.month != mo || dt.day != d) return '';
  return '$y-${mo.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
}
