import 'dart:math';

/// 金额：输入/显示统一用「元」，存储统一用整数「分」。

/// 把 "800" / "800.5" / "¥1,234.56" 解析成整数分；非法返回 null。
int? parseYuanToCents(String raw) {
  var s = raw
      .trim()
      .replaceAll('¥', '')
      .replaceAll('￥', '')
      .replaceAll(',', '')
      .replaceAll('，', '');
  if (s.isEmpty) return null;
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(s)) return null;
  final parts = s.split('.');
  final yuan = int.parse(parts[0]);
  var cents = 0;
  if (parts.length == 2) {
    final frac = parts[1].padRight(2, '0');
    cents = int.parse(frac);
  }
  return yuan * 100 + cents;
}

/// 整数分 → 数字字符串（用于输入框回填），如 80000 → "800.00"。
String centsToPlain(int cents) {
  final abs = cents.abs();
  final s = '${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
  return cents < 0 ? '-$s' : s;
}

/// 整数分 → 显示金额，如 80000 → "¥800.00"；负数带负号。
String fmtYuan(int cents) {
  final neg = cents < 0;
  final abs = cents.abs();
  final intPart = (abs ~/ 100).toString();
  final buf = StringBuffer();
  for (var i = 0; i < intPart.length; i++) {
    if (i > 0 && (intPart.length - i) % 3 == 0) buf.write(',');
    buf.write(intPart[i]);
  }
  final dec = (abs % 100).toString().padLeft(2, '0');
  return '${neg ? '-' : ''}¥$buf.$dec';
}

/// 整数分 → 播报/纯数字金额，如 80000 → "800.00"。
String fmtYuanPlain(int cents) {
  final neg = cents < 0;
  final abs = cents.abs();
  return '${neg ? '-' : ''}${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
}

String todayYmd() {
  final n = DateTime.now();
  return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

String nowIso() => DateTime.now().toIso8601String();

String nowIsoStr() => DateTime.now().toIso8601String();

String dateOnly(String? iso) {
  if (iso == null || iso.isEmpty) return '';
  if (iso.length >= 10) return iso.substring(0, 10);
  return iso;
}

bool isValidYmd(String s) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s)) return false;
  final p = s.split('-').map(int.parse).toList();
  final d = DateTime(p[0], p[1], p[2]);
  return d.year == p[0] && d.month == p[1] && d.day == p[2];
}

String genUuid() {
  final rnd = Random.secure();
  final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String h(int b) => b.toRadixString(16).padLeft(2, '0');
  final hex = bytes.map(h).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

String genRandomToken(int length) {
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final rnd = Random.secure();
  return List<String>.generate(
    length,
    (_) => chars[rnd.nextInt(chars.length)],
  ).join();
}

/// 中文角色名。
String roleLabel(String role) {
  switch (role) {
    case 'admin':
      return '管理员';
    case 'member':
      return '编辑成员';
    case 'viewer':
      return '只读访客';
  }
  return '未知';
}

/// 整数分 → 人民币大写，例如 50000 → 伍佰元整，50050 → 伍佰元伍角，
/// 100005 → 壹仟元零伍分（用于账本金额双写显示）。
String fmtYuanUpper(int cents) {
  const digits = <String>['零', '壹', '贰', '叁', '肆', '伍', '陆', '柒', '捌', '玖'];
  const smallUnits = <String>['', '拾', '佰', '仟'];
  const bigUnits = <String>['', '万', '亿', '万亿'];

  String sectionToChinese(int section) {
    final buf = StringBuffer();
    var zeroPending = false;
    for (var i = 3; i >= 0; i--) {
      var base = 1;
      for (var j = 0; j < i; j++) {
        base *= 10;
      }
      final d = (section ~/ base) % 10;
      if (d == 0) {
        if (buf.isNotEmpty) zeroPending = true;
      } else {
        if (zeroPending) {
          buf.write('零');
          zeroPending = false;
        }
        buf.write('${digits[d]}${smallUnits[i]}');
      }
    }
    return buf.toString();
  }

  String intToChinese(int n) {
    if (n == 0) return '零';
    final sections = <int>[];
    var x = n;
    while (x > 0) {
      sections.add(x % 10000);
      x ~/= 10000;
    }
    final buf = StringBuffer();
    for (var i = sections.length - 1; i >= 0; i--) {
      final sec = sections[i];
      if (sec == 0) {
        if (buf.isNotEmpty &&
            i > 0 &&
            sections.sublist(0, i).any((e) => e > 0) &&
            !buf.toString().endsWith('零')) {
          buf.write('零');
        }
        continue;
      }
      if (buf.isNotEmpty && sec < 1000 && !buf.toString().endsWith('零')) {
        buf.write('零');
      }
      buf.write('${sectionToChinese(sec)}${bigUnits[i]}');
    }
    return buf.toString();
  }

  final neg = cents < 0;
  final abs = cents.abs();
  final intPart = abs ~/ 100;
  final jiao = (abs % 100) ~/ 10;
  final fen = abs % 10;
  final buf = StringBuffer();
  if (neg) buf.write('负');
  buf.write('${intToChinese(intPart)}元');
  if (jiao == 0 && fen == 0) {
    buf.write('整');
  } else {
    if (jiao > 0) {
      buf.write('${digits[jiao]}角');
    } else {
      buf.write('零');
    }
    if (fen > 0) {
      buf.write('${digits[fen]}分');
    }
  }
  return buf.toString();
}

/// 金额（分）→ 适合朗读的中文说法，例如 50000 → "500 元"，50050 → "500 元 5 角"。
String speakYuan(int cents) {
  final abs = cents.abs();
  final yuan = abs ~/ 100;
  final jiao = (abs % 100) ~/ 10;
  final fen = abs % 10;
  final buf = StringBuffer();
  if (cents < 0) buf.write('负');
  if (yuan > 0 || (jiao == 0 && fen == 0)) buf.write('$yuan 元');
  if (jiao > 0) buf.write(' $jiao 角');
  if (fen > 0) buf.write(' $fen 分');
  return buf.toString().trim();
}

String speakName(String name) {
  final t = name.trim();
  return t.isEmpty ? '这位亲友' : t;
}

String speakDueText(String name, int balanceCents) =>
    '${speakName(name)}，还差对方 ${speakYuan(balanceCents)}';

String speakDoneText(String name, int moneyInCents, int moneyBackCents) =>
    '${speakName(name)}，他给我 ${speakYuan(moneyInCents)}，我给他 ${speakYuan(moneyBackCents)}';

/// 已送礼（我给他多于他给我）：按“他还欠我多少”来朗读。
String speakGiftText(String name, int overCents) =>
    '${speakName(name)}，还欠我 ${speakYuan(overCents)}';
