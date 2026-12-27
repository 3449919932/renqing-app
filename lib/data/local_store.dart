import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import '../core/crypto.dart';
import '../core/format.dart';
import 'models.dart';

/// 本机文件存储：配置、正式库缓存、待提交队列。
class LocalStore {
  Directory? _dir;
  List<int>? _localKey;
  String? lastLoadNotice;

  Future<void> init() async {
    lastLoadNotice = null;
    final base = await getApplicationSupportDirectory();
    _dir = Directory('${base.path}${Platform.pathSeparator}renqing_data');
    if (!await _dir!.exists()) {
      await _dir!.create(recursive: true);
    }
  }

  Directory get dir {
    final d = _dir;
    if (d == null) throw StateError('LocalStore 尚未 init');
    return d;
  }

  /// 设置本机缓存加密密钥（复用同步密钥）；config.json 仍为明文配置，不含令牌/密钥。
  void setLocalCryptoKey(List<int>? key) {
    _localKey = key == null ? null : List<int>.from(key);
  }

  bool _encryptFile(String name) =>
      _localKey != null && name != 'config.json' && name != 'secure_fallback.json';

  Future<Map<String, dynamic>?> _readJson(String name) async {
    final sep = Platform.pathSeparator;
    final candidates = <String>['$name', '$name.bak'];
    var sawFile = false;
    for (final candidate in candidates) {
      final f = File('${dir.path}$sep$candidate');
      try {
        if (!await f.exists()) continue;
        sawFile = true;
        final txt = await f.readAsString();
        if (txt.trim().isEmpty) continue;
        var obj = jsonDecode(txt);
        if (obj is! Map) continue;
        var map = obj.cast<String, dynamic>();
        if (map['format'] == 'rq-envelope-v1') {
          final key = _localKey;
          if (key == null) continue;
          map = await CryptoService.decryptEnvelope(
            txt,
            key,
            expectedAad: 'local',
          );
        }
        return map;
      } catch (_) {
        continue;
      }
    }
    if (sawFile) {
      lastLoadNotice ??= '本机缓存文件读取失败，已保留上一份备份，请检查后重新同步';
    }
    return null;
  }

  Future<void> _writeJson(String name, Map<String, dynamic> obj) async {
    final target = File('${dir.path}${Platform.pathSeparator}$name');
    final tmp = File('${target.path}.tmp');
    final bak = File('${target.path}.bak');
    String text;
    if (_encryptFile(name)) {
      text = await CryptoService.encryptEnvelope(
        obj,
        _localKey!,
        aad: 'local',
      );
    } else {
      text = const JsonEncoder.withIndent('  ').convert(obj);
    }
    await tmp.writeAsString(text, flush: true);
    if (await target.exists()) {
      try {
        if (await bak.exists()) await bak.delete();
        await target.rename(bak.path);
      } catch (_) {
        // 某些文件系统不支持覆盖式重命名时，最后再尝试直接替换
        try {
          await target.delete();
        } catch (_) {}
      }
    }
    try {
      await tmp.rename(target.path);
    } catch (_) {
      // 极端情况下回滚到上一份备份，避免启动后既没有主文件也没有备份
      if (await bak.exists() && !await target.exists()) {
        try {
          await bak.copy(target.path);
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<String?> _readTextWithBackup(String name) async {
    final sep = Platform.pathSeparator;
    for (final candidate in <String>[name, '$name.bak']) {
      final f = File('${dir.path}$sep$candidate');
      try {
        if (!await f.exists()) continue;
        final txt = await f.readAsString();
        if (txt.trim().isNotEmpty) return txt;
      } catch (_) {}
    }
    return null;
  }

  // ---------- 配置 ----------
  Future<AppConfig?> loadConfig() async {
    final j = await _readJson('config.json');
    if (j == null) return null;
    try {
      final cfg = AppConfig.fromJson(j);
      if (cfg.owner.isEmpty || cfg.repo.isEmpty) return null;
      return cfg;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveConfig(AppConfig cfg) =>
      _writeJson('config.json', cfg.toJson());

  // ---------- 正式库缓存 ----------
  Future<MainCache?> loadCache() async {
    final j = await _readJson('main_cache.json');
    if (j == null) return null;
    try {
      return MainCache.fromJson(j);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCache(MainCache cache) =>
      _writeJson('main_cache.json', cache.toJson());

  // ---------- 本机自动备份（管理员保存后顺手保留最近一份） ----------
  Future<void> saveAutoBackup(MainData data) => _writeJson(
    'auto_backup.json',
    <String, dynamic>{
      'app': 'renqing-backup',
      'version': 2,
      'exportedAt': nowIsoStr(),
      'data': data.toJson(),
    },
  );

  Future<String?> loadAutoBackupText() async {
    return _readTextWithBackup('auto_backup.json');
  }

  // ---------- 待提交队列（成员离线时） ----------
  Future<List<OutboxItem>> loadOutbox() async {
    final j = await _readJson('outbox.json');
    if (j == null) return <OutboxItem>[];
    try {
      final raw = j['items'];
      if (raw is! List) return <OutboxItem>[];
      return raw
          .whereType<Map>()
          .map((e) => OutboxItem.fromJson(e.cast<String, dynamic>()))
          .toList();
    } catch (_) {
      return <OutboxItem>[];
    }
  }

  Future<void> saveOutbox(List<OutboxItem> items) => _writeJson(
    'outbox.json',
    <String, dynamic>{'items': items.map((e) => e.toJson()).toList()},
  );

  // ---------- 安全存储降级文件（仅在系统安全存储不可用时使用） ----------
  Future<Map<String, dynamic>> _readFallback() async {
    final j = await _readJson('secure_fallback.json');
    return j ?? <String, dynamic>{};
  }

  Future<String?> readFallbackSecret(String key) async {
    final j = await _readFallback();
    final v = j[key];
    return v is String ? v : null;
  }

  Future<void> writeFallbackSecret(String key, String value) async {
    throw StateError('系统安全存储不可用，无法保存敏感凭据');
  }

  Future<void> removeFallbackSecret(String key) async {
    final j = await _readFallback();
    if (j.remove(key) != null) {
      await _writeJson('secure_fallback.json', j);
    }
  }

  // ---------- 重置本机 ----------
  Future<void> clearLocalData() async {
    for (final name in <String>[
      'config.json',
      'config.json.bak',
      'main_cache.json',
      'main_cache.json.bak',
      'outbox.json',
      'outbox.json.bak',
      'secure_fallback.json',
      'secure_fallback.json.bak',
      'auto_backup.json',
      'auto_backup.json.bak',
    ]) {
      final f = File('${dir.path}${Platform.pathSeparator}$name');
      if (await f.exists()) await f.delete();
    }
  }
}

/// 令牌与同步密钥：只存系统 Keychain / Keystore；旧版明文降级文件仅用于一次性迁移读取。
class SecretStore {
  final LocalStore local;
  static const FlutterSecureStorage _platform = FlutterSecureStorage();

  SecretStore(this.local);

  Future<String?> read(String key) async {
    try {
      final v = await _platform.read(key: key);
      if (v != null) return v;
    } catch (_) {}
    return local.readFallbackSecret(key);
  }

  Future<void> write(String key, String value) async {
    try {
      await _platform.write(key: key, value: value);
      await local.removeFallbackSecret(key);
    } catch (e) {
      throw StateError('系统安全存储不可用，无法保存令牌或同步密钥，请检查手机锁屏/系统安全设置后重试');
    }
  }

  Future<void> delete(String key) async {
    try {
      await _platform.delete(key: key);
    } catch (_) {}
    await local.removeFallbackSecret(key);
  }
}
