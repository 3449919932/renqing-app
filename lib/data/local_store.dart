import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import '../core/format.dart';
import 'models.dart';

/// 本机文件存储：配置、正式库缓存、待提交队列。
class LocalStore {
  Directory? _dir;

  Future<void> init() async {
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

  Future<Map<String, dynamic>?> _readJson(String name) async {
    final f = File('${dir.path}${Platform.pathSeparator}$name');
    try {
      if (!await f.exists()) return null;
      final txt = await f.readAsString();
      if (txt.trim().isEmpty) return null;
      final obj = jsonDecode(txt);
      if (obj is Map) return obj.cast<String, dynamic>();
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeJson(String name, Map<String, dynamic> obj) async {
    final target = File('${dir.path}${Platform.pathSeparator}$name');
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(obj),
      flush: true,
    );
    if (await target.exists()) {
      await target.delete();
    }
    await tmp.rename(target.path);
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
    final f = File('${dir.path}${Platform.pathSeparator}auto_backup.json');
    try {
      if (!await f.exists()) return null;
      return await f.readAsString();
    } catch (_) {
      return null;
    }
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
    final j = await _readFallback();
    j[key] = value;
    await _writeJson('secure_fallback.json', j);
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
      'main_cache.json',
      'outbox.json',
      'secure_fallback.json',
      'auto_backup.json',
    ]) {
      final f = File('${dir.path}${Platform.pathSeparator}$name');
      if (await f.exists()) await f.delete();
    }
  }
}

/// 令牌与同步密钥：优先系统 Keychain / Keystore，失败时退回本机应用私有目录文件。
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
      return;
    } catch (_) {}
    await local.writeFallbackSecret(key, value);
  }

  Future<void> delete(String key) async {
    try {
      await _platform.delete(key: key);
    } catch (_) {}
    await local.removeFallbackSecret(key);
  }
}
