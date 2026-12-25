import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// 仓库文件加密信封（AES-256-GCM）与本地密码哈希（Argon2id）。
class CryptoService {
  static final AesGcm _aes = AesGcm.with256bits();

  static List<int> randomBytes(int n) {
    final rnd = Random.secure();
    return List<int>.generate(n, (_) => rnd.nextInt(256));
  }

  /// 生成 32 字节同步密钥（base64 文本）。
  static String generateSyncKey() {
    return base64Encode(randomBytes(32));
  }

  /// 解析同步密钥：接受 base64 / base64url，解码后必须为 32 字节。
  static List<int>? parseSyncKey(String input) {
    var s = input.trim().replaceAll(RegExp(r'\s+'), '');
    if (s.isEmpty) return null;
    try {
      final normalized = base64.normalize(s);
      final bytes = base64Decode(normalized);
      if (bytes.length == 32) return bytes;
    } catch (_) {}
    try {
      final normalized = base64Url.normalize(s);
      final bytes = base64Url.decode(normalized);
      if (bytes.length == 32) return bytes;
    } catch (_) {}
    return null;
  }

  /// 密钥指纹，方便多台设备核对是否为同一把密钥。
  static String keyFingerprint(List<int> keyBytes) {
    final h = keyBytes
        .take(4)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    return h.toUpperCase();
  }

  /// 把明文 Map 加密成信封 JSON 文本。
  /// aad 取 "main" 或 "pending"，用于绑定文件用途。
  static Future<String> encryptEnvelope(
    Map<String, dynamic> payload,
    List<int> keyBytes, {
    required String aad,
  }) async {
    final nonce = randomBytes(12);
    final box = await _aes.encrypt(
      utf8.encode(jsonEncode(payload)),
      secretKey: SecretKey(keyBytes),
      nonce: nonce,
      aad: utf8.encode(aad),
    );
    final combined = <int>[...box.cipherText, ...box.mac.bytes];
    return jsonEncode(<String, dynamic>{
      'format': 'rq-envelope-v1',
      'alg': 'AES-256-GCM',
      'nonce': base64Encode(box.nonce),
      'ciphertext': base64Encode(combined),
      'aad': aad,
    });
  }

  /// 解密信封；失败抛 FormatException。
  static Future<Map<String, dynamic>> decryptEnvelope(
    String envelopeText,
    List<int> keyBytes, {
    required String expectedAad,
  }) async {
    dynamic decoded;
    try {
      decoded = jsonDecode(envelopeText);
    } catch (_) {
      throw const FormatException('仓库文件不是有效的密文信封');
    }
    if (decoded is! Map) throw const FormatException('仓库文件格式不正确');
    final map = decoded.cast<String, dynamic>();
    if (map['format'] != 'rq-envelope-v1' || map['alg'] != 'AES-256-GCM') {
      throw const FormatException('不支持的加密格式');
    }
    if (map['aad'] != expectedAad) {
      throw const FormatException('密文用途不匹配');
    }
    final nonce = base64Decode(map['nonce'] as String);
    final combined = base64Decode(map['ciphertext'] as String);
    if (combined.length < 16) throw const FormatException('密文长度不正确');
    final cipherText = combined.sublist(0, combined.length - 16);
    final mac = combined.sublist(combined.length - 16);
    try {
      final clear = await _aes.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
        secretKey: SecretKey(keyBytes),
        aad: utf8.encode(expectedAad),
      );
      final obj = jsonDecode(utf8.decode(clear));
      if (obj is! Map) throw const FormatException('明文格式不正确');
      return obj.cast<String, dynamic>();
    } catch (_) {
      throw const FormatException('解密失败：同步密钥不对或文件已损坏');
    }
  }
}

/// 本地密码哈希：Argon2id，格式 "base64(salt):base64(hash)"，salt 16 字节、hash 32 字节。
class PasswordHasher {
  static Argon2id _algo() =>
      Argon2id(parallelism: 1, memory: 19456, iterations: 2, hashLength: 32);

  static Future<String> hash(String password) async {
    final salt = CryptoService.randomBytes(16);
    final key = await _algo().deriveKeyFromPassword(
      password: password,
      nonce: salt,
    );
    final bytes = await key.extractBytes();
    return '${base64Encode(salt)}:${base64Encode(bytes)}';
  }

  static Future<bool> verify(String password, String stored) async {
    try {
      final parts = stored.split(':');
      if (parts.length != 2) return false;
      final salt = base64Decode(parts[0]);
      final expected = base64Decode(parts[1]);
      final key = await _algo().deriveKeyFromPassword(
        password: password,
        nonce: salt,
      );
      final actual = await key.extractBytes();
      if (actual.length != expected.length) return false;
      var diff = 0;
      for (var i = 0; i < actual.length; i++) {
        diff |= actual[i] ^ expected[i];
      }
      return diff == 0;
    } catch (_) {
      return false;
    }
  }
}

/// 用于测试：恒定时间比较字节数组。
bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

/// 把字节转 Uint8List，避免多次转换。
Uint8List toU8(List<int> bytes) => Uint8List.fromList(bytes);
