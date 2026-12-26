import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../data/models.dart';

/// 最小可用的 .xlsx 生成器：不依赖第三方 Excel 库，4 个工作表。
Uint8List buildRecordsXlsx(MainData data) {
  final active = data.list.where((r) => !r.isDeleted).toList();
  final due = active.where((r) => r.isDue).toList();
  final done = active.where((r) => r.isReturned).toList();
  final gift = active.where((r) => r.isGiftGiven).toList();

  final sheets = <(String, List<RecordModel>)>[
    ('待回礼', due),
    ('已回礼', done),
    ('已送礼', gift),
    ('全部', active),
  ];

  final archive = Archive();
  void addText(String name, String text) {
    final bytes = utf8.encode(text);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  addText('[Content_Types].xml', _contentTypes(sheets.length));
  addText('_rels/.rels', _rootRels);
  addText('xl/workbook.xml', _workbook(sheets.length));
  addText('xl/_rels/workbook.xml.rels', _workbookRels(sheets.length));
  addText('xl/styles.xml', _styles);
  for (var i = 0; i < sheets.length; i++) {
    addText('xl/worksheets/sheet${i + 1}.xml', _sheetXml(sheets[i].$2));
  }
  final encoded = ZipEncoder().encode(archive);
  if (encoded == null) throw StateError('生成 Excel 文件失败');
  return Uint8List.fromList(encoded);
}

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _colName(int idx) {
  var n = idx + 1;
  var s = '';
  while (n > 0) {
    final m = (n - 1) % 26;
    s = String.fromCharCode(65 + m) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

String _cell(int row, int col, String value, {bool isNum = false}) {
  final ref = '${_colName(col)}$row';
  if (isNum) {
    final n = num.tryParse(value);
    if (n != null) return '<c r="$ref" t="n"><v>${n.toString()}</v></c>';
  }
  return '<c r="$ref" t="inlineStr"><is><t xml:space="preserve">${_esc(value)}</t></is></c>';
}

String _sheetXml(List<RecordModel> records) {
  final headers = <String>[
    '姓名',
    '事由',
    '事由日期',
    '回礼/送礼日期',
    '他给我(元)',
    '我给他(元)',
    '差额(元)',
    '状态',
    '备注',
  ];
  final buf = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
    ..write('<sheetData>');
  buf.write('<row r="1">');
  for (var c = 0; c < headers.length; c++) {
    buf.write(_cell(1, c, headers[c]));
  }
  buf.write('</row>');
  for (var i = 0; i < records.length; i++) {
    final r = records[i];
    final row = i + 2;
    final vals = <String>[
      r.name,
      r.event,
      r.eventDate,
      r.displayBackDate,
      (r.moneyIn / 100).toStringAsFixed(2),
      (r.moneyBack / 100).toStringAsFixed(2),
      (r.balance.abs() / 100).toStringAsFixed(2),
      r.statusLabel,
      r.remark,
    ];
    buf.write('<row r="$row">');
    for (var c = 0; c < vals.length; c++) {
      final numeric = c >= 4 && c <= 6;
      buf.write(_cell(row, c, vals[c], isNum: numeric));
    }
    buf.write('</row>');
  }
  buf.write('</sheetData></worksheet>');
  return buf.toString();
}

String _contentTypes(int sheetCount) {
  final b = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">')
    ..write('<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>')
    ..write('<Default Extension="xml" ContentType="application/xml"/>')
    ..write('<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>')
    ..write('<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>');
  for (var i = 1; i <= sheetCount; i++) {
    b.write('<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
  }
  b.write('</Types>');
  return b.toString();
}

const String _rootRels =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
    '</Relationships>';

String _workbook(int sheetCount) {
  const names = <String>['待回礼', '已回礼', '已送礼', '全部'];
  final b = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write('<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>');
  for (var i = 1; i <= sheetCount; i++) {
    b.write('<sheet name="${_esc(names[i - 1])}" sheetId="$i" r:id="rId$i"/>');
  }
  b.write('</sheets></workbook>');
  return b.toString();
}

String _workbookRels(int sheetCount) {
  final b = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write('<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
  for (var i = 1; i <= sheetCount; i++) {
    b.write('<Relationship Id="rId$i" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$i.xml"/>');
  }
  b.write('<Relationship Id="rId${sheetCount + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>');
  b.write('</Relationships>');
  return b.toString();
}

const String _styles =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
    '<fonts count="1"><font><sz val="12"/><name val="Calibri"/></font></fonts>'
    '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
    '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
    '<cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs>'
    '</styleSheet>';
