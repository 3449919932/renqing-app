import 'format.dart';

class OcrSuggestion {
  String? name;
  int? moneyCents;
  String? date;
  String? event;

  OcrSuggestion({this.name, this.moneyCents, this.date, this.event});
}

const List<String> _eventKeywords = <String>[
  '结婚',
  '婚宴',
  '婚礼',
  '喜酒',
  '丧礼',
  '白事',
  '寿宴',
  '生日',
  '满月',
  '生子',
  '乔迁',
  '搬家',
  '升学',
  '开业',
];

const List<String> _stopWords = <String>[
  '姓名',
  '名字',
  '对方',
  '礼金',
  '金额',
  '合计',
  '总计',
  '日期',
  '时间',
  '备注',
  '人情簿',
  '礼簿',
  '收礼',
  '回礼',
  '事由',
  '关系',
];

/// 从 OCR 文字里粗略提取 姓名/金额/日期/事由，结果只是预填，必须人工核对。
OcrSuggestion parseOcrText(String raw) {
  final out = OcrSuggestion();
  final text = raw
      .replaceAll('\r', '\n')
      .replaceAll('：', ':')
      .replaceAll('￥', '¥');
  final lines = text
      .split('\n')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  // 日期：2026-12-25 / 2026年12月25日 / 2026/12/25
  final dateMatch = RegExp(
    r'(20\d{2})\s*[年\-/.]\s*(\d{1,2})\s*[月\-/.]\s*(\d{1,2})',
  ).firstMatch(text);
  if (dateMatch != null) {
    final y = dateMatch.group(1)!;
    final m = dateMatch.group(2)!.padLeft(2, '0');
    final d = dateMatch.group(3)!.padLeft(2, '0');
    final ymd = '$y-$m-$d';
    if (isValidYmd(ymd)) out.date = ymd;
  }

  // 事由
  for (final kw in _eventKeywords) {
    if (text.contains(kw)) {
      if (kw == '婚宴' || kw == '婚礼' || kw == '喜酒') {
        out.event = '结婚';
      } else if (kw == '白事') {
        out.event = '丧礼';
      } else if (kw == '生日') {
        out.event = '寿宴';
      } else if (kw == '满月') {
        out.event = '生子';
      } else if (kw == '搬家') {
        out.event = '乔迁';
      } else {
        out.event = kw;
      }
      break;
    }
  }

  // 姓名
  for (final line in lines) {
    final m = RegExp(
      r'^(?:姓名|名字|对方|送礼人|来客)\s*:\s*([\u4e00-\u9fa5·]{1,8}|[A-Za-z .]{1,20})',
    ).firstMatch(line);
    if (m != null) {
      final n = m.group(1)!.trim();
      if (n.isNotEmpty) {
        out.name = n;
        break;
      }
    }
  }
  if (out.name == null) {
    for (final line in lines) {
      if (_stopWords.any((w) => line.contains(w))) continue;
      final m = RegExp(r'^([\u4e00-\u9fa5·]{2,4})(?:\s|$|[¥\d])')
          .firstMatch(line);
      if (m != null) {
        final n = m.group(1)!;
        if (!_stopWords.contains(n)) {
          out.name = n;
          break;
        }
      }
    }
  }

  // 金额：优先带“金额/礼金/合计/收”的行，其次所有行里取最大的合理数字
  int? bestOnAmountLine;
  int? bestAny;
  for (final line in lines) {
    // 去掉日期和长数字（电话/身份证）
    var cleaned = line.replaceAll(
      RegExp(r'20\d{2}\s*[年\-/.]\s*\d{1,2}\s*[月\-/.]\s*\d{1,2}\s*日?'),
      ' ',
    );
    cleaned = cleaned.replaceAll(RegExp(r'\d{8,}'), ' ');
    final matches = RegExp(r'(?:¥|人民币)?\s*(\d{1,7}(?:\.\d{1,2})?)')
        .allMatches(cleaned);
    for (final m in matches) {
      final v = parseYuanToCents(m.group(1)!);
      if (v == null || v <= 0) continue;
      if (v < 100) continue; // 印张/页码/人数等小数字忽略（小于 1 元）
      final isAmountLine = RegExp(r'金额|礼金|合计|总计|收礼|收到|送|钱').hasMatch(line);
      if (isAmountLine && (bestOnAmountLine == null || v > bestOnAmountLine))
        bestOnAmountLine = v;
      if (bestAny == null || v > bestAny) bestAny = v;
    }
  }
  out.moneyCents = bestOnAmountLine ?? bestAny;
  return out;
}
