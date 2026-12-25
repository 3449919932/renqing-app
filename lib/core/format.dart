import 'dart:math';

/// 金额：输入/显示统一用「元」，存储统一用整数「分」。

/// 把 "800" / "800.5" / "¥1,234.56" 解析成整数分；非法返回 null。
int? parseYuanToCents(String raw) {
  var s = raw.trim().replaceAll('¥', '').replaceAll('￥', '').replaceAll(',', '').replaceAll('，', '');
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
  return List<String>.generate(length, (_) => chars[rnd.nextInt(chars.length)]).join();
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