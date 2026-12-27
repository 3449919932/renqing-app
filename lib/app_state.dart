import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'core/backup_service.dart';
import 'core/crypto.dart';
import 'core/native_bridge.dart';
import 'core/update_service.dart';
import 'core/format.dart';
import 'data/local_store.dart';
import 'data/models.dart';
import 'domain/ledger.dart';
import 'sync/album_service.dart';
import 'sync/gitee_client.dart';
import 'sync/sync_service.dart';

enum AppPhase { loading, setup, locked, ready }

class SaveResult {
  final bool ok;
  final bool synced;
  final String message;

  const SaveResult({
    required this.ok,
    required this.synced,
    required this.message,
  });
}

/// 管理员本机离线修改与云端新版本冲突（等待用户选择保留哪边）。
class SyncConflict {
  final MainData remote;
  final String remoteSha;
  final String remoteFetchedAt;

  const SyncConflict({
    required this.remote,
    required this.remoteSha,
    required this.remoteFetchedAt,
  });
}

class AppState extends ChangeNotifier {
  final LocalStore store;
  late SecretStore secrets;

  AppPhase phase = AppPhase.loading;
  AppConfig? config;
  MainCache? cache;
  List<OutboxItem> outbox = <OutboxItem>[];
  List<PendingRemote> pendingList = <PendingRemote>[];
  int skippedPending = 0;

  String token = '';
  String syncKeyText = '';
  List<int>? keyBytes;

  /// 本次打开软件期间已验证过的编辑密码（只放内存，不落盘；
  /// 关掉软件或退出账号后自动失效，需要重新输入一次）。
  String? _sessionEditPassword;

  bool get editUnlocked => _sessionEditPassword != null;

  /// 名单是否分页显示（默认开启）与每页条数（默认 20）。
  bool get listPaging => config?.listPaging ?? true;

  int get listPageSize {
    final n = config?.pageSize ?? 20;
    if (n < 5) return 5;
    if (n > 200) return 200;
    return n;
  }

  bool syncing = false;
  bool busy = false;
  String? lastSyncError;
  String? lastSyncAt;
  SyncConflict? conflict;

  bool get hasConflict => conflict != null;

  // ---------- 身份自动刷新 ----------
  /// 管理员在 Gitee 把本机账号改成可写后，刷新会置为 true，等待输入编辑密码启用。
  bool editorUpgradeReady = false;

  /// 身份被管理员改回只读等一次性提示，由页面取走显示。
  String? roleChangeNotice;

  String? takeRoleChangeNotice() {
    final n = roleChangeNotice;
    roleChangeNotice = null;
    return n;
  }

  // ---------- 应用内更新状态 ----------
  UpdateInfo? availableUpdate;
  bool checkingUpdate = false;
  String? updateError;

  // ---------- 家庭相册（照片/短视频存数据仓库 Release 附件） ----------
  AlbumSettings albumSettings = const AlbumSettings();
  List<AlbumItem> albumItems = <AlbumItem>[];
  int albumTotalBytes = 0;
  String albumCurrentLogin = '';
  bool albumLoading = false;
  bool albumWorking = false;
  String? albumError;
  int albumPendingCleanupCount = 0;
  String? localDataWarning;

  // ---------- 成员管理（管理员在 App 内切换编辑者/只读） ----------
  List<GiteeMember> members = <GiteeMember>[];
  bool membersLoading = false;
  String? membersError;

  AppState(this.store);

  static const String _kToken = 'gitee_token';
  static const String _kKey = 'sync_key';

  Future<void> init() async {
    secrets = SecretStore(store);
    store.setLocalCryptoKey(null);
    config = await store.loadConfig();
    if (config == null) {
      cache = await store.loadCache();
      outbox = await store.loadOutbox();
      lastSyncAt = cache?.fetchedAt;
      phase = AppPhase.setup;
      notifyListeners();
      return;
    }
    token = (await secrets.read(_kToken)) ?? '';
    syncKeyText = (await secrets.read(_kKey)) ?? '';
    keyBytes = CryptoService.parseSyncKey(syncKeyText);
    if (token.isEmpty || keyBytes == null) {
      // 配置不完整，回到配置向导
      config = null;
      store.setLocalCryptoKey(null);
      phase = AppPhase.setup;
      notifyListeners();
      return;
    }
    // 本机缓存/自动备份/待提交队列使用同步密钥派生的 AES-256-GCM 密钥落盘。
    store.setLocalCryptoKey(keyBytes);
    cache = await store.loadCache();
    outbox = await store.loadOutbox();
    lastSyncAt = cache?.fetchedAt;
    localDataWarning = store.lastLoadNotice;
    NativeBridge.setSpeechStyle(
      rate: config!.speechRate,
      pitch: config!.speechPitch,
    );
    // 旧版记录里设过的回礼提醒日期：自动转成新的独立提醒，避免升级后丢失。
    final c = cache;
    if (c != null) {
      final (migrated, changed) = migrateLegacyReminders(c.data);
      if (changed) {
        final editable = config!.role == AppRole.admin || config!.role == AppRole.member;
        final base = c.dirty ? (c.dirtyCount > 0 ? c.dirtyCount : 1) : 0;
        cache = MainCache(
          data: migrated,
          sha: c.sha,
          fetchedAt: c.fetchedAt,
          dirty: c.dirty || editable,
          dirtyCount: editable ? base + 1 : base,
        );
        await store.saveCache(cache!);
      }
    }
    // 查看密码已取消：配置完整就直接进入首页（本机安全交给手机锁屏）
    phase = AppPhase.ready;
    notifyListeners();
    unawaited(syncAllReminders());
  }

  // ---------- 基础读取 ----------
  MainData get main => cache?.data ?? MainData.empty();

  AppRole get role => config?.role ?? AppRole.viewer;

  List<RecordModel> get dueRecords {
    final list = main.list.where((r) => r.isDue).toList();
    list.sort((a, b) {
      final c = b.eventDate.compareTo(a.eventDate);
      if (c != 0) return c;
      return b.createTime.compareTo(a.createTime);
    });
    return list;
  }

  /// 已回礼：双方结清（差额为 0）。
  List<RecordModel> get doneRecords {
    final list = main.list.where((r) => r.isReturned).toList();
    list.sort((a, b) {
      final c = b.displayBackDate.compareTo(a.displayBackDate);
      if (c != 0) return c;
      return b.updateTime.compareTo(a.updateTime);
    });
    return list;
  }

  /// 已送礼：我给他多于他给我（包括纯送礼）。
  List<RecordModel> get giftRecords {
    final list = main.list.where((r) => r.isGiftGiven).toList();
    list.sort((a, b) {
      final c = b.displayBackDate.compareTo(a.displayBackDate);
      if (c != 0) return c;
      return b.updateTime.compareTo(a.updateTime);
    });
    return list;
  }

  /// 独立提醒列表（日期从近到远）。
  List<ReminderItem> get reminders => sortReminders(main.reminders);

  /// 首页“待上传 X 条”：管理员离线改动按修改次数，编辑成员按待提交申请数。
  int get pendingUploadCount {
    if (role != AppRole.admin && role != AppRole.member) return 0;
    final c = cache;
    final dirtyMain = (c != null && c.dirty)
        ? (c.dirtyCount > 0 ? c.dirtyCount : 1)
        : 0;
    if (role == AppRole.member) return dirtyMain + outbox.length;
    return dirtyMain;
  }

  bool get hasPendingUpload => pendingUploadCount > 0;

  List<RecordModel> get deletedRecords {
    final list = main.list.where((r) => r.isDeleted).toList();
    list.sort((a, b) => b.updateTime.compareTo(a.updateTime));
    return list;
  }

  StatsSummary get stats => computeStats(main.list);

  int get pendingCount =>
      role == AppRole.admin ? pendingList.length : outbox.length;

  RecordModel? findRecord(String id) {
    for (final r in main.list) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// 按姓名查该人的全部记录（未删除，最新在前）。
  List<RecordModel> recordsForPerson(String name) {
    final n = name.trim();
    final list = main.list
        .where((r) => !r.isDeleted && r.name.trim() == n)
        .toList();
    list.sort((a, b) {
      final c = b.eventDate.compareTo(a.eventDate);
      if (c != 0) return c;
      return b.createTime.compareTo(a.createTime);
    });
    return list;
  }

  /// 按人汇总列表。
  List<PersonSummary> get people => computePeople(main.list);

  /// 备份前找同名相近记录，防止重复记账。
  RecordModel? findSimilarRecord({
    required String name,
    required String event,
    required int moneyIn,
    String excludeId = '',
  }) {
    final n = name.trim();
    if (n.isEmpty) return null;
    final e = event.trim();
    for (final r in main.list) {
      if (r.isDeleted || r.id == excludeId) continue;
      if (r.name.trim() != n) continue;
      final sameEvent = e.isNotEmpty && r.event.trim() == e;
      final sameMoney = moneyIn > 0 && r.moneyIn == moneyIn;
      final closeMoney =
          moneyIn > 0 &&
          r.moneyIn > 0 &&
          ((r.moneyIn - moneyIn).abs() <=
              (r.moneyIn > moneyIn ? r.moneyIn : moneyIn) * 0.1);
      if ((sameEvent && (sameMoney || closeMoney || r.moneyIn == 0)) ||
          (sameMoney && closeMoney)) {
        return r;
      }
    }
    return null;
  }

  /// 把一条独立提醒写入系统本地通知（当天 9:00；已过时间则跳过）。
  Future<void> _applyReminder(ReminderItem r) async {
    if (r.id.isEmpty || r.title.trim().isEmpty || !isValidYmd(r.date)) {
      await NativeBridge.cancelReminder(r.id);
      return;
    }
    final p = r.date.split('-').map(int.parse).toList();
    final at = DateTime(p[0], p[1], p[2], 9, 0);
    final now = DateTime.now();
    if (!at.isAfter(now)) {
      // 已过期的提醒不再重复弹；当天已过 9 点也不反复提醒。
      await NativeBridge.cancelReminder(r.id);
      return;
    }
    await NativeBridge.scheduleReminder(
      id: r.id,
      title: '人情簿提醒',
      body: r.title.trim(),
      at: at,
    );
  }

  /// 把所有独立提醒重新同步到本机通知（启动/刷新后调用）。
  /// 只读设备也会同步排程，但只负责接收提醒，不能编辑。
  Future<void> syncAllReminders() async {
    // 清掉旧版绑定在记录上的回礼提醒通知
    for (final rec in main.list) {
      await NativeBridge.cancelReminder(rec.id);
    }
    for (final r in main.reminders) {
      await _applyReminder(r);
    }
  }

  /// 保存自定义更新源地址（空串表示恢复默认 GitHub Release）。
  Future<void> setUpdateUrl(String url) async {
    final cfg = config;
    if (cfg == null) return;
    cfg.updateUrl = url.trim();
    await store.saveConfig(cfg);
    notifyListeners();
  }

  /// 设置朗读语速（0.6~1.4）与音高（0.8~1.2），只保存在本机。
  Future<void> setSpeechStyle({double? rate, double? pitch}) async {
    final cfg = config;
    if (cfg == null) return;
    if (rate != null) cfg.speechRate = rate.clamp(0.6, 1.4);
    if (pitch != null) cfg.speechPitch = pitch.clamp(0.8, 1.2);
    await store.saveConfig(cfg);
    NativeBridge.setSpeechStyle(rate: cfg.speechRate, pitch: cfg.speechPitch);
    notifyListeners();
  }

  /// 检查更新。silent=true 时只更新 availableUpdate，不显示错误。
  Future<UpdateInfo?> checkForUpdate({bool silent = false}) async {
    if (checkingUpdate) return availableUpdate;
    checkingUpdate = true;
    if (!silent) updateError = null;
    notifyListeners();
    UpdateInfo? found;
    try {
      final info = await UpdateService.check(
        customUrl: config?.updateUrl ?? '',
      );
      if (compareVersions(info.version, kAppVersion) > 0) {
        found = info;
      }
      availableUpdate = found;
      updateError = null;
    } catch (e) {
      if (!silent) updateError = _errText(e);
    } finally {
      checkingUpdate = false;
      notifyListeners();
    }
    return found;
  }

  // ---------- 家庭相册 ----------
  Future<T> _withAlbum<T>(
    Future<T> Function(GiteeClient client, AlbumService album) run,
  ) async {
    final cfg = config;
    if (cfg == null || token.isEmpty) {
      throw GiteeApiException('尚未配置 Gitee 仓库或令牌');
    }
    final client = GiteeClient(owner: cfg.owner, repo: cfg.repo, token: token);
    try {
      final branch = await _resolveMainBranch(client);
      final album = AlbumService(client: client, branch: branch);
      return await run(client, album);
    } finally {
      client.close();
    }
  }

  void _applyAlbumSnapshot(AlbumSnapshot snap) {
    albumSettings = snap.settings;
    albumItems = snap.items;
    albumTotalBytes = snap.totalBytes;
    albumCurrentLogin = snap.currentLogin;
    albumPendingCleanupCount = snap.pendingCleanupCount;
  }

  Future<AlbumSnapshot> _loadAlbumSnapshot(
    AlbumService album, {
    required bool createRelease,
  }) async {
    final canEdit = role != AppRole.viewer;
    final rel = await album.ensureRelease(
      createIfMissing: createRelease && canEdit,
    );
    final settings = await album.loadSettings();
    final items = rel.id > 0 ? await album.listItems(rel.id) : <AlbumItem>[];
    final login = await album.currentLogin();
    // 不再在打开相册时静默删除：只计算待清理数量，由管理员确认后手动清理。
    final pending = rel.id > 0
        ? album
              .cleanupCandidates(
                settings: settings,
                items: items,
                now: DateTime.now(),
              )
              .length
        : 0;
    return AlbumSnapshot(
      settings: settings,
      items: items,
      totalBytes: album.totalBytesOf(items),
      currentLogin: login,
      pendingCleanupCount: pending,
    );
  }

  Future<void> loadAlbum() async {
    if (albumLoading) return;
    albumLoading = true;
    albumError = null;
    notifyListeners();
    try {
      final snap = await _withAlbum(
        (client, album) => _loadAlbumSnapshot(
          album,
          createRelease: true,
        ),
      );
      _applyAlbumSnapshot(snap);
    } catch (e) {
      albumError = _errText(e);
    } finally {
      albumLoading = false;
      notifyListeners();
    }
  }

  Future<String?> uploadAlbumPhoto(Uint8List bytes) =>
      _uploadAlbumBytes(bytes, isVideo: false, ext: 'jpg');

  Future<String?> uploadAlbumVideo(Uint8List bytes, String ext) =>
      _uploadAlbumBytes(bytes, isVideo: true, ext: ext);

  Future<String?> _uploadAlbumBytes(
    Uint8List bytes, {
    required bool isVideo,
    required String ext,
  }) async {
    if (role == AppRole.viewer) return '只读成员只能查看相册，不能上传';
    if (bytes.isEmpty) return '没有读取到照片或视频内容';
    final thumbBytes = isVideo ? null : _makeAlbumThumb(bytes);
    albumWorking = true;
    albumError = null;
    notifyListeners();
    try {
      final snap = await _withAlbum((client, album) async {
        final rel = await album.ensureRelease();
        final settings = await album.loadSettings();
        var items = await album.listItems(rel.id);
        final login = await album.currentLogin();
        var total = album.totalBytesOf(items);
        const mb = 1024 * 1024;
        if (isVideo && bytes.length > settings.maxVideoMb * mb) {
          throw GiteeApiException(
            '视频太大：${(bytes.length / mb).toStringAsFixed(1)} MB，单个视频上限是 ${settings.maxVideoMb} MB，请剪短一点再上传',
          );
        }
        final incoming = bytes.length + (thumbBytes?.length ?? 0);
        if (total + incoming > settings.maxTotalMb * mb) {
          final pending = album.cleanupCandidates(
            settings: settings,
            items: items,
            now: DateTime.now(),
          ).length;
          throw GiteeApiException(
            '相册空间不足：已用 ${(total / mb).toStringAsFixed(1)} MB，上限 ${settings.maxTotalMb} MB'
            '${pending > 0 ? '；有 $pending 条旧内容可清理，请管理员到相册点“立即清理”后再上传' : '，请先删除旧照片/视频或让管理员调整上限'}',
          );
        }
        await album.upload(
          releaseId: rel.id,
          isVideo: isVideo,
          ext: ext,
          bytes: bytes,
          thumbBytes: thumbBytes,
        );
        final after = await album.listItems(rel.id);
        final pending = album.cleanupCandidates(
          settings: settings,
          items: after,
          now: DateTime.now(),
        ).length;
        return AlbumSnapshot(
          settings: settings,
          items: after,
          totalBytes: album.totalBytesOf(after),
          currentLogin: login,
          pendingCleanupCount: pending,
        );
      });
      _applyAlbumSnapshot(snap);
      return null;
    } catch (e) {
      return _errText(e);
    } finally {
      albumWorking = false;
      notifyListeners();
    }
  }

  /// 生成列表用的小缩略图（最长边 480px JPEG），减小每次列表加载的流量。
  static Uint8List? _makeAlbumThumb(Uint8List bytes) {
    try {
      final src = img.decodeImage(bytes);
      if (src == null) return null;
      const maxSide = 480;
      final resized = src.width >= src.height
          ? img.copyResize(src, width: maxSide)
          : img.copyResize(src, height: maxSide);
      return Uint8List.fromList(img.encodeJpg(resized, quality: 72));
    } catch (_) {
      return null;
    }
  }

  /// 下载相册里某个照片/视频的原文件。
  Future<Uint8List> downloadAlbumItem(AlbumItem item) async {
    return _withAlbum((client, album) async {
      final rel = await album.ensureRelease(createIfMissing: false);
      if (rel.id <= 0) throw GiteeApiException('相册还不存在');
      return client.downloadReleaseAttachment(rel.id, item.id);
    });
  }

  /// 下载列表缩略图附件（旧附件没有缩略图时返回 null，由界面回退）。
  Future<Uint8List?> downloadAlbumThumb(AlbumItem item) async {
    return _withAlbum((client, album) async {
      final rel = await album.ensureRelease(createIfMissing: false);
      if (rel.id <= 0) return null;
      return album.downloadThumb(item);
    });
  }

  /// 导出家庭相册备份 ZIP：包含设置、条目清单和所有可用原文件/视频。
  Future<Uint8List> buildAlbumBackupZip() async {
    final payload = await _withAlbum((client, album) async {
      final rel = await album.ensureRelease(createIfMissing: false);
      if (rel.id <= 0) {
        return <String, dynamic>{
          'settings': (const AlbumSettings()).toJson(),
          'items': <Map<String, dynamic>>[],
          'files': <String, Uint8List>{},
        };
      }
      final settings = await album.loadSettings();
      final items = await album.listItems(rel.id);
      final files = <String, Uint8List>{};
      for (final item in items) {
        try {
          files[item.name] = await client.downloadReleaseAttachment(rel.id, item.id);
        } catch (_) {
          // 单个附件失败不阻塞整个备份，清单里会保留该条目。
        }
      }
      return <String, dynamic>{
        'settings': settings.toJson(),
        'items': items
            .map(
              (e) => <String, dynamic>{
                'name': e.name,
                'size': e.size,
                'isVideo': e.isVideo,
                'uploader': e.uploader,
                'time': e.timeLabel,
              },
            )
            .toList(),
        'files': files,
      };
    });
    final archive = Archive();
    final manifest = <String, dynamic>{
      'app': 'renqing-album-backup',
      'version': 1,
      'exportedAt': nowIsoStr(),
      'settings': payload['settings'],
      'items': payload['items'],
    };
    final manifestBytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(manifest));
    archive.addFile(ArchiveFile('album_manifest.json', manifestBytes.length, manifestBytes));
    final files = payload['files'] as Map<String, Uint8List>;
    files.forEach((name, bytes) {
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    });
    final encoded = ZipEncoder().encode(archive);
    if (encoded == null) throw StateError('相册备份打包失败');
    return Uint8List.fromList(encoded);
  }

  Future<String?> deleteAlbumItem(AlbumItem item) async {
    final r = role;
    if (r == AppRole.viewer) return '只读成员只能查看，不能删除';
    albumWorking = true;
    albumError = null;
    notifyListeners();
    try {
      final snap = await _withAlbum((client, album) async {
        final login = await album.currentLogin();
        if (!album.canDelete(item, role: r, currentLogin: login)) {
          throw GiteeApiException('只能删除自己上传的照片或视频，其他人的需要管理员删除');
        }
        final rel = await album.ensureRelease(createIfMissing: false);
        if (rel.id <= 0) throw GiteeApiException('相册还不存在');
        await album.deleteItem(rel.id, item);
        final settings = await album.loadSettings();
        final after = await album.listItems(rel.id);
        return AlbumSnapshot(
          settings: settings,
          items: after,
          totalBytes: album.totalBytesOf(after),
          currentLogin: login,
        );
      });
      _applyAlbumSnapshot(snap);
      return null;
    } catch (e) {
      return _errText(e);
    } finally {
      albumWorking = false;
      notifyListeners();
    }
  }

  Future<String?> saveAlbumSettings(AlbumSettings settings) async {
    if (role != AppRole.admin) return '只有管理员可以修改相册容量和清理规则';
    albumWorking = true;
    albumError = null;
    notifyListeners();
    try {
      await _withAlbum((client, album) => album.saveSettings(settings));
      albumSettings = settings;
      return null;
    } catch (e) {
      return _errText(e);
    } finally {
      albumWorking = false;
      notifyListeners();
    }
  }

  /// 立即清理过期内容。返回给用户看的结果文字。
  Future<String> cleanupAlbum({bool manual = true}) async {
    if (role != AppRole.admin) return '只有管理员可以清理相册';
    albumWorking = true;
    albumError = null;
    notifyListeners();
    try {
      final result = await _withAlbum((client, album) async {
        final rel = await album.ensureRelease(createIfMissing: false);
        if (rel.id <= 0) return <String, dynamic>{'deleted': 0, 'snap': null};
        final settings = await album.loadSettings();
        final items = await album.listItems(rel.id);
        final login = await album.currentLogin();
        final deleted = await album.cleanup(
          releaseId: rel.id,
          settings: settings,
          items: items,
          now: DateTime.now(),
          manual: manual,
        );
        final after = deleted > 0 ? await album.listItems(rel.id) : items;
        final pending = album.cleanupCandidates(
          settings: settings,
          items: after,
          now: DateTime.now(),
        ).length;
        return <String, dynamic>{
          'deleted': deleted,
          'snap': AlbumSnapshot(
            settings: settings,
            items: after,
            totalBytes: album.totalBytesOf(after),
            currentLogin: login,
            pendingCleanupCount: pending,
          ),
        };
      });
      final snap = result['snap'];
      if (snap is AlbumSnapshot) _applyAlbumSnapshot(snap);
      final n = (result['deleted'] as num?)?.toInt() ?? 0;
      return n == 0 ? '没有需要清理的内容' : '已清理 $n 条旧内容';
    } catch (e) {
      albumError = _errText(e);
      return albumError!;
    } finally {
      albumWorking = false;
      notifyListeners();
    }
  }

  // ---------- 成员管理（管理员在 App 里切换编辑者/只读） ----------
  Future<void> loadMembers() async {
    if (role != AppRole.admin) {
      membersError = '只有管理员可以管理成员';
      notifyListeners();
      return;
    }
    membersLoading = true;
    membersError = null;
    notifyListeners();
    GiteeClient? client;
    try {
      final cfg = config;
      if (cfg == null || token.isEmpty) {
        throw GiteeApiException('尚未配置 Gitee 仓库或令牌');
      }
      client = GiteeClient(owner: cfg.owner, repo: cfg.repo, token: token);
      members = await client.listCollaborators();
    } catch (e) {
      membersError = _errText(e);
    } finally {
      client?.close();
      membersLoading = false;
      notifyListeners();
    }
  }

  Future<String?> setMemberPermission(
    GiteeMember member, {
    required bool editor,
  }) async {
    if (role != AppRole.admin) return '只有管理员可以修改成员权限';
    if (member.canAdmin) return '仓库管理员不能在 App 里改成只读';
    membersLoading = true;
    membersError = null;
    notifyListeners();
    GiteeClient? client;
    try {
      final cfg = config;
      if (cfg == null || token.isEmpty) {
        throw GiteeApiException('尚未配置 Gitee 仓库或令牌');
      }
      client = GiteeClient(owner: cfg.owner, repo: cfg.repo, token: token);
      await client.updateCollaboratorPermission(
        member.login,
        editor ? 'push' : 'pull',
      );
      members = await client.listCollaborators();
      return null;
    } catch (e) {
      membersError = _errText(e);
      return membersError;
    } finally {
      client?.close();
      membersLoading = false;
      notifyListeners();
    }
  }

  String _errText(Object e) {
    if (e is GiteeApiException) return e.message;
    if (e is FormatException) return e.message;
    return e.toString();
  }

  // ---------- 配置 / 解锁 ----------
  Future<String?> completeSetup({
    required AppRole role,
    required String nickname,
    required String owner,
    required String repo,
    required String giteeToken,
    required String syncKeyRaw,
    required String editPassword,
    required String recyclePassword,
  }) async {
    final o = owner.trim();
    final r = repo.trim();
    final t = giteeToken.trim();
    if (o.isEmpty || r.isEmpty) return '请填写 Gitee 仓库地址（owner/repo）';
    if (t.isEmpty) return '请填写 Gitee 私有令牌';
    final kb = CryptoService.parseSyncKey(syncKeyRaw);
    if (kb == null) return '同步密钥格式不正确：应为 44 位左右的 base64 文本（管理员点“生成”即可）';
    if (role != AppRole.viewer && editPassword.length < 4)
      return '请填写管理员给的编辑密码（至少 4 位）';
    if (recyclePassword.length < 4)
      return role == AppRole.admin ? '回收站密码至少 4 位' : '请填写管理员给的回收站密码（至少 4 位）';

    final editHash = role == AppRole.viewer
        ? null
        : await PasswordHasher.hash(editPassword);
    final recycleHash = await PasswordHasher.hash(recyclePassword);

    final cfg = AppConfig(
      role: role,
      nickname: nickname.trim().isEmpty ? roleLabel(role.key) : nickname.trim(),
      owner: o,
      repo: r,
      mainBranch: '',
      viewHash: '',
      editHash: editHash,
      recycleHash: recycleHash,
    );

    try {
      await secrets.write(_kToken, t);
      await secrets.write(_kKey, base64Encode(kb));
    } catch (e) {
      return e is StateError ? e.message : '保存令牌失败，请检查手机系统安全设置后重试';
    }
    await store.saveConfig(cfg);

    config = cfg;
    token = t;
    keyBytes = kb;
    syncKeyText = base64Encode(kb);
    store.setLocalCryptoKey(kb);
    lastSyncError = null;
    _sessionEditPassword = null;
    editorUpgradeReady = false;
    roleChangeNotice = null;
    phase = AppPhase.ready;
    notifyListeners();

    await refresh();
    return null;
  }

  /// 用令牌向 Gitee 查这个账号对仓库的权限，自动识别身份（不用成员自己选）。
  Future<AppRole> detectRole({
    required String owner,
    required String repo,
    required String giteeToken,
  }) async {
    final client = GiteeClient(
      owner: owner.trim(),
      repo: repo.trim(),
      token: giteeToken.trim(),
    );
    try {
      final key = await client.detectRoleKey();
      return AppRole.parse(key);
    } finally {
      client.close();
    }
  }

  Future<bool> unlock(String password) async {
    if (config == null) return false;
    phase = AppPhase.ready;
    notifyListeners();
    unawaited(refresh(silent: true));
    return true;
  }

  void lock() {}

  Future<bool> verifyPassword(String kind, String password) async {
    final cfg = config;
    if (cfg == null) return false;
    final hash = kind == 'edit' ? cfg.editHash : cfg.recycleHash;
    if (hash == null || hash.isEmpty) return false;
    final ok = await PasswordHasher.verify(password, hash);
    if (ok && kind == 'edit') {
      // 验证成功后在本次打开期间复用，避免每添加/修改一条都重新输入。
      _sessionEditPassword = password;
    }
    return ok;
  }

  /// 管理员把本机账号改为编辑者后，输入一次编辑密码即可启用编辑，无需退出重登。
  Future<String?> promoteToEditor(String password) async {
    final cfg = config;
    if (cfg == null) return '尚未配置本机';
    if (!editorUpgradeReady || cfg.role != AppRole.viewer) {
      return '当前没有待启用的编辑权限';
    }
    if (password.length < 4) return '请输入管理员给的编辑密码（至少 4 位）';
    cfg.role = AppRole.member;
    cfg.editHash = await PasswordHasher.hash(password);
    await store.saveConfig(cfg);
    _sessionEditPassword = password;
    editorUpgradeReady = false;
    notifyListeners();
    return null;
  }

  /// 名单分页开关（设置页使用）。
  Future<void> setListPaging(bool enabled) async {
    final cfg = config;
    if (cfg == null) return;
    cfg.listPaging = enabled;
    await store.saveConfig(cfg);
    notifyListeners();
  }

  /// 每页显示条数（5~200，设置页提供常用档位）。
  Future<void> setListPageSize(int size) async {
    final cfg = config;
    if (cfg == null) return;
    final n = size < 5 ? 5 : (size > 200 ? 200 : size);
    cfg.pageSize = n;
    await store.saveConfig(cfg);
    notifyListeners();
  }

  /// 退出账号是否已有可验证的密码（新版所有角色都有回收站密码；旧版成员可用编辑密码）。
  bool get hasLogoutPassword =>
      ((config?.recycleHash ?? '').isNotEmpty) ||
      ((config?.editHash ?? '').isNotEmpty);

  /// 退出账号必须输入回收站密码；旧版非管理员没有回收站哈希时，成员退回编辑密码。
  Future<bool> verifyLogoutPassword(String password) async {
    final cfg = config;
    if (cfg == null) return false;
    final h = (cfg.recycleHash ?? '').isNotEmpty
        ? cfg.recycleHash
        : cfg.editHash;
    if (h == null || h.isEmpty) return false;
    return PasswordHasher.verify(password, h);
  }

  Future<String?> changePassword(
    String kind,
    String oldPassword,
    String newPassword,
  ) async {
    final cfg = config;
    if (cfg == null) return '尚未配置';
    if (cfg.role != AppRole.admin) return '密码由管理员统一设置';
    if (kind != 'edit' && kind != 'recycle') return '不支持修改该密码';
    if (newPassword.length < 4) return '新密码至少 4 位';
    final ok = await verifyPassword(kind, oldPassword);
    if (!ok) return '原密码不正确';
    final hash = await PasswordHasher.hash(newPassword);
    if (kind == 'edit') {
      cfg.editHash = hash;
      // 改成新密码后，本次打开期间直接沿用新密码，免得马上又弹验证。
      _sessionEditPassword = newPassword;
    } else {
      cfg.recycleHash = hash;
    }
    await store.saveConfig(cfg);
    notifyListeners();
    return null;
  }

  Future<void> resetLocal() async {
    await secrets.delete(_kToken);
    await secrets.delete(_kKey);
    store.setLocalCryptoKey(null);
    await store.clearLocalData();
    localDataWarning = null;
    config = null;
    cache = null;
    outbox = <OutboxItem>[];
    pendingList = <PendingRemote>[];
    skippedPending = 0;
    token = '';
    syncKeyText = '';
    keyBytes = null;
    lastSyncError = null;
    lastSyncAt = null;
    _sessionEditPassword = null;
    editorUpgradeReady = false;
    roleChangeNotice = null;
    phase = AppPhase.setup;
    notifyListeners();
  }

  // ---------- 同步 ----------
  Future<String> _resolveMainBranch(GiteeClient client) async {
    final cfg = config!;
    if (cfg.mainBranch.isNotEmpty) return cfg.mainBranch;
    try {
      final info = await client.getRepoInfo();
      final db = (info['default_branch'] ?? '').toString();
      if (db.isNotEmpty) {
        cfg.mainBranch = db;
        await store.saveConfig(cfg);
        return db;
      }
    } catch (_) {
      // 探测失败时先按常见默认分支，下次刷新会重试探测
    }
    return 'master';
  }

  Future<SyncService?> _makeSync() async {
    final cfg = config;
    final kb = keyBytes;
    if (cfg == null || kb == null || token.isEmpty) return null;
    final client = GiteeClient(owner: cfg.owner, repo: cfg.repo, token: token);
    final branch = await _resolveMainBranch(client);
    return SyncService(client: client, keyBytes: kb, mainBranch: branch);
  }

  Future<bool>? _refreshing;

  /// 同一时刻只跑一个刷新任务；并发调用复用同一个 Future，避免误报失败。
  Future<bool> refresh({bool silent = false}) {
    final existing = _refreshing;
    if (existing != null) return existing;
    final fut = _doRefresh(silent: silent);
    _refreshing = fut;
    fut.whenComplete(() {
      if (identical(_refreshing, fut)) _refreshing = null;
    });
    return fut;
  }

  Future<bool> _quickOnline() async {
    try {
      final socket = await Socket.connect(
        GiteeClient.host,
        443,
        timeout: const Duration(seconds: 2),
      );
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _doRefresh({bool silent = false}) async {
    if (config == null || phase != AppPhase.ready) return false;
    syncing = true;
    if (!silent) lastSyncError = null;
    notifyListeners();
    try {
      if (!await _quickOnline()) {
        throw GiteeApiException('当前没有网络，本机数据可正常使用；联网后再点“待上传/同步”');
      }
      // 每次刷新都顺便核对 Gitee 上的真实权限：管理员改权限后重进或刷新即可感知。
      final remoteRole = await _detectRemoteRole();
      if (remoteRole != null) await _reconcileRemoteRole(remoteRole);
      final sync = await _makeSync();
      if (sync == null) throw GiteeApiException('本机缺少令牌或同步密钥，请重新配置');
      if (config!.role == AppRole.admin) {
        await _refreshAdmin(sync);
      } else {
        await _refreshReader(sync);
      }
      lastSyncAt = nowIsoStr();
      lastSyncError = null;
      conflict = null;
      return true;
    } catch (e) {
      final msg = _errText(e);
      // 启动时的静默刷新遇到没网不弹错误横幅，保留本机离线可用体验。
      if (!silent || !msg.contains('当前没有网络')) {
        lastSyncError = msg;
      }
      return false;
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  Future<AppRole?> _detectRemoteRole() async {
    final cfg = config;
    if (cfg == null || token.isEmpty) return null;
    final client = GiteeClient(owner: cfg.owner, repo: cfg.repo, token: token);
    try {
      final key = await client.detectRoleKey();
      return AppRole.parse(key);
    } catch (_) {
      // 权限探测失败不阻塞正常同步，下次刷新再试。
      return null;
    } finally {
      client.close();
    }
  }

  Future<void> _reconcileRemoteRole(AppRole remoteRole) async {
    final cfg = config;
    if (cfg == null) return;
    if (cfg.role == AppRole.viewer && remoteRole == AppRole.member) {
      editorUpgradeReady = true;
      return;
    }
    editorUpgradeReady = false;
    if (cfg.role == AppRole.member && remoteRole == AppRole.viewer) {
      cfg.role = AppRole.viewer;
      cfg.editHash = null;
      _sessionEditPassword = null;
      await store.saveConfig(cfg);
      roleChangeNotice = '管理员已将你的账号改为只读，现在只能查看';
    }
  }

  Future<SyncConflict?> _captureConflict(SyncService sync) async {
    try {
      final remote = await sync.pullMain();
      if (remote == null) return null;
      return SyncConflict(
        remote: remote.data,
        remoteSha: remote.sha,
        remoteFetchedAt: remote.fetchedAt,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _refreshAdmin(SyncService sync) async {
    var c = cache;
    // 先补推管理员离线改动；必须有冲突保护，不能覆盖其他设备的新改动。
    if (c != null && c.dirty) {
      try {
        final newSha = await sync.pushMain(c.data, expectedSha: c.sha);
        c.sha = newSha;
        c.fetchedAt = nowIsoStr();
        c.dirty = false;
        c.dirtyCount = 0;
        await store.saveCache(c);
        await store.saveAutoBackup(c.data);
      } on GiteeConflictException {
        conflict = await _captureConflict(sync);
        throw GiteeConflictException(
          conflict == null
              ? '云端账本已被其他设备更新，请稍后再试'
              : '云端账本已被其他设备更新：本机有 ${c.dirtyCount > 0 ? c.dirtyCount : 1} 条修改待上传，点首页“待上传”选择保留本机还是使用云端',
        );
      }
    }
    final remote = await sync.pullMain();
    if (remote != null) {
      cache = remote;
      await store.saveCache(remote);
    } else {
      // 远端还没有 data/main.json：首次初始化空库，或把本机已有数据补推上去
      if (cache == null) {
        cache = MainCache(
          data: MainData.empty(),
          sha: '',
          fetchedAt: '',
          dirty: true,
          dirtyCount: 1,
        );
        await store.saveCache(cache!);
      }
      final local = cache!;
      local.dirty = true;
      final newSha = await sync.pushMain(local.data, expectedSha: local.sha);
      local.sha = newSha;
      local.fetchedAt = nowIsoStr();
      local.dirty = false;
      local.dirtyCount = 0;
      await store.saveCache(local);
      await store.saveAutoBackup(local.data);
    }
    // 确保 pending 分支存在（失败不阻塞主流程，成员提交时会提示）
    try {
      await sync.ensurePendingBranch();
    } catch (_) {}
    final res = await sync.listPending();
    pendingList = res.items;
    skippedPending = res.skipped;
  }

  /// 冲突时：保留本机修改并覆盖云端（明确由用户选择）。
  Future<String?> resolveConflictKeepLocal() async {
    final conf = conflict;
    final c = cache;
    if (conf == null || c == null) return '没有需要处理的冲突';
    try {
      final sync = await _makeSync();
      if (sync == null) return '尚未配置同步';
      final newSha = await sync.pushMain(c.data, expectedSha: conf.remoteSha);
      c.sha = newSha;
      c.fetchedAt = nowIsoStr();
      c.dirty = false;
      c.dirtyCount = 0;
      await store.saveCache(c);
      await store.saveAutoBackup(c.data);
      conflict = null;
      lastSyncAt = c.fetchedAt;
      lastSyncError = null;
      notifyListeners();
      return null;
    } catch (e) {
      return _errText(e);
    }
  }

  /// 冲突时：放弃本机待上传修改，改用云端最新账本。
  Future<String?> resolveConflictUseRemote() async {
    final conf = conflict;
    if (conf == null) return '没有需要处理的冲突';
    final nc = MainCache(
      data: conf.remote,
      sha: conf.remoteSha,
      fetchedAt: conf.remoteFetchedAt.isEmpty ? nowIsoStr() : conf.remoteFetchedAt,
      dirty: false,
      dirtyCount: 0,
    );
    cache = nc;
    await store.saveCache(nc);
    await store.saveAutoBackup(conf.remote);
    conflict = null;
    lastSyncError = null;
    lastSyncAt = nc.fetchedAt;
    notifyListeners();
    await syncAllReminders();
    return null;
  }

  void dismissConflict() {
    conflict = null;
    notifyListeners();
  }

  Future<void> _refreshReader(SyncService sync) async {
    // 编辑成员和普通读者共用此路径：编辑成员的离线直接修改要先补推 main（带冲突保护）。
    final c = cache;
    if (config!.role == AppRole.member && c != null && c.dirty) {
      try {
        final newSha = await sync.pushMain(c.data, expectedSha: c.sha);
        c.sha = newSha;
        c.fetchedAt = nowIsoStr();
        c.dirty = false;
        c.dirtyCount = 0;
        await store.saveCache(c);
        await store.saveAutoBackup(c.data);
      } on GiteeConflictException {
        conflict = await _captureConflict(sync);
        throw GiteeConflictException(
          conflict == null
              ? '云端账本已被其他设备更新，请稍后再试'
              : '云端账本已被其他设备更新：本机有待上传修改，请在首页选择保留本机还是使用云端',
        );
      }
    }
    final remote = await sync.pullMain();
    if (remote == null) {
      throw const FormatException(
        '仓库里还没有 data/main.json：请管理员先在本机完成初始化并点“同步刷新”',
      );
    }
    cache = remote;
    await store.saveCache(remote);
    if (config!.role == AppRole.member) {
      await _flushOutbox(sync);
    }
    await syncAllReminders();
  }

  Future<void> _flushOutbox(SyncService sync) async {
    if (outbox.isEmpty) return;
    final remain = <OutboxItem>[];
    for (final item in outbox) {
      try {
        await sync.submitPending(item.apply, item.fileName);
      } catch (e) {
        item.lastError = _errText(e);
        remain.add(item);
      }
    }
    outbox = remain;
    await store.saveOutbox(outbox);
    notifyListeners();
  }

  // ---------- 写入（管理员直推 / 成员提待审 / 只读拒绝） ----------
  Future<SaveResult> _adminCommit(MainData newData) async {
    final oldSha = cache?.sha ?? '';
    final oldCount = cache?.dirty == true
        ? (cache!.dirtyCount > 0 ? cache!.dirtyCount : 1)
        : 0;
    final c = MainCache(
      data: newData,
      sha: oldSha,
      fetchedAt: cache?.fetchedAt ?? '',
      dirty: true,
      dirtyCount: oldCount + 1,
    );
    cache = c;
    await store.saveCache(c);
    await store.saveAutoBackup(newData);
    notifyListeners();

    if (!await _quickOnline()) {
      return SaveResult(
        ok: true,
        synced: false,
        message: '已保存到本机，首页显示待上传 ${c.dirtyCount} 条；有网后点“待上传”上传',
      );
    }
    SyncService? sync;
    try {
      sync = await _makeSync();
    } catch (_) {
      sync = null;
    }
    if (sync == null) {
      return SaveResult(
        ok: true,
        synced: false,
        message: '已保存到本机，首页显示待上传 ${c.dirtyCount} 条；配置好同步后再上传',
      );
    }
    try {
      final newSha = await sync.pushMain(newData, expectedSha: oldSha);
      c.sha = newSha;
      c.fetchedAt = nowIsoStr();
      c.dirty = false;
      c.dirtyCount = 0;
      await store.saveCache(c);
      lastSyncAt = c.fetchedAt;
      lastSyncError = null;
      conflict = null;
      notifyListeners();
      return const SaveResult(ok: true, synced: true, message: '已保存并同步');
    } on GiteeConflictException catch (e) {
      conflict = await _captureConflict(sync);
      lastSyncError = _errText(e);
      notifyListeners();
      return SaveResult(
        ok: true,
        synced: false,
        message: '已保存到本机（首页显示待上传 ${c.dirtyCount} 条）。云端账本已被其他设备更新，请点“待上传”选择保留本机还是使用云端',
      );
    } catch (e) {
      lastSyncError = _errText(e);
      notifyListeners();
      return SaveResult(
        ok: true,
        synced: false,
        message: '已保存到本机，首页显示待上传 ${c.dirtyCount} 条；同步失败：$lastSyncError',
      );
    }
  }

  String _pendingFileName() {
    final n = DateTime.now();
    String two(int x) => x.toString().padLeft(2, '0');
    return '${n.year}${two(n.month)}${two(n.day)}_${two(n.hour)}${two(n.minute)}${two(n.second)}_${genRandomToken(6)}.json';
  }

  Future<SaveResult> _submitPending({
    required String changeType,
    required RecordModel data,
  }) async {
    final cfg = config!;
    final apply = PendingApply(
      applyId: genUuid(),
      submitUser: cfg.nickname.isEmpty ? cfg.role.label : cfg.nickname,
      submitTime: nowIsoStr(),
      changeType: changeType,
      baseVersion: cache?.data.version ?? 0,
      data: data,
    );
    final fileName = _pendingFileName();

    if (!await _quickOnline()) {
      outbox.add(
        OutboxItem(apply: apply, fileName: fileName, lastError: '当前没有网络'),
      );
      await store.saveOutbox(outbox);
      notifyListeners();
      return SaveResult(
        ok: true,
        synced: false,
        message: '已存入本机，首页显示待上传 ${outbox.length} 条；有网后点“待上传”上传给管理员审核',
      );
    }
    SyncService? sync;
    try {
      sync = await _makeSync();
    } catch (_) {
      sync = null;
    }
    if (sync != null) {
      try {
        await sync.submitPending(apply, fileName);
        return const SaveResult(ok: true, synced: true, message: '已提交，等待管理员审核');
      } catch (e) {
        final msg = _errText(e);
        outbox.add(
          OutboxItem(apply: apply, fileName: fileName, lastError: msg),
        );
        await store.saveOutbox(outbox);
        notifyListeners();
        return SaveResult(
          ok: true,
          synced: false,
          message: '已存入本机，首页显示待上传 ${outbox.length} 条（$msg）；有网后点“待上传”重试',
        );
      }
    }
    outbox.add(
      OutboxItem(apply: apply, fileName: fileName, lastError: '尚未配置同步'),
    );
    await store.saveOutbox(outbox);
    notifyListeners();
    return SaveResult(
      ok: true,
      synced: false,
      message: '已存入本机，首页显示待上传 ${outbox.length} 条；有网后点“待上传”重试',
    );
  }

  Future<SaveResult> saveRecord(
    RecordModel draft, {
    required bool isNew,
  }) async {
    final cfg = config;
    if (cfg == null)
      return const SaveResult(ok: false, synced: false, message: '尚未配置本机');
    if (cfg.role == AppRole.viewer) {
      return const SaveResult(ok: false, synced: false, message: '只读访客不能修改记录');
    }
    final now = nowIsoStr();

    final actor = cfg.nickname.trim().isEmpty ? cfg.role.label : cfg.nickname.trim();

    // 管理员和编辑者都直接改正式库；只有回收站相关操作需要管理员审核。
    final current = cache?.data ?? MainData.empty();
    final list = current.list
        .map((e) => RecordModel.fromJson(e.toJson()))
        .toList();
    RecordModel saved;
    if (isNew) {
      saved = draft.copyWith(
        id: draft.id.isEmpty ? genUuid() : draft.id,
        createTime: now,
        updateTime: now,
        isDeleted: false,
        history: <RecordChange>[
          RecordChange(
            time: now,
            user: actor,
            action: '新增',
            detail: describeRecordEdit(null, draft),
          ),
        ],
      );
      list.add(saved);
    } else {
      final idx = list.indexWhere((r) => r.id == draft.id);
      if (idx < 0) {
        return const SaveResult(
          ok: false,
          synced: false,
          message: '原记录不存在，可能已被删除',
        );
      }
      final old = list[idx];
      saved = draft.copyWith(
        id: old.id,
        createTime: old.createTime,
        updateTime: now,
        isDeleted: old.isDeleted,
        history: <RecordChange>[
          ...old.history,
          RecordChange(
            time: now,
            user: actor,
            action: '修改',
            detail: describeRecordEdit(old, draft),
          ),
        ],
      );
      list[idx] = saved;
    }
    final newData = MainData(
      version: current.version + 1,
      updatedAt: now,
      list: list,
      reminders: current.reminders,
    );
    return _adminCommit(newData);
  }

  Future<SaveResult> deleteRecord(String id) async {
    final cfg = config;
    if (cfg == null)
      return const SaveResult(ok: false, synced: false, message: '尚未配置本机');
    if (cfg.role == AppRole.viewer) {
      return const SaveResult(ok: false, synced: false, message: '只读访客不能删除记录');
    }
    final current = cache?.data ?? MainData.empty();
    final idx = current.list.indexWhere((r) => r.id == id && !r.isDeleted);
    if (idx < 0)
      return const SaveResult(ok: false, synced: false, message: '记录不存在或已被删除');
    final old = current.list[idx];

    if (cfg.role == AppRole.member) {
      return _submitPending(
        changeType: 'delete',
        data: RecordModel.fromJson(old.toJson()),
      );
    }

    final now = nowIsoStr();
    final list = current.list
        .map((e) => RecordModel.fromJson(e.toJson()))
        .toList();
    list[idx] = old.copyWith(
      isDeleted: true,
      updateTime: now,
      history: <RecordChange>[
        ...old.history,
        RecordChange(
          time: now,
          user: cfg.role.label,
          action: '删除',
          detail: '移入回收站',
        ),
      ],
    );
    final res = await _adminCommit(
      MainData(version: current.version + 1, updatedAt: now, list: list, reminders: current.reminders),
    );
    if (res.ok) await NativeBridge.cancelReminder(id);
    return res;
  }

  Future<SaveResult> restoreRecord(String id) async {
    if (role != AppRole.admin && role != AppRole.member) {
      return const SaveResult(ok: false, synced: false, message: '只读访客不能恢复记录');
    }
    final current = cache?.data ?? MainData.empty();
    final idx = current.list.indexWhere((r) => r.id == id && r.isDeleted);
    if (idx < 0)
      return const SaveResult(ok: false, synced: false, message: '回收站里没有这条记录');
    final oldForMember = current.list[idx];
    if (role == AppRole.member) {
      return _submitPending(
        changeType: 'restore',
        data: RecordModel.fromJson(oldForMember.toJson()),
      );
    }
    final now = nowIsoStr();
    final list = current.list
        .map((e) => RecordModel.fromJson(e.toJson()))
        .toList();
    final old = list[idx];
    list[idx] = old.copyWith(
      isDeleted: false,
      updateTime: now,
      history: <RecordChange>[
        ...old.history,
        RecordChange(time: now, user: '管理员', action: '恢复', detail: '从回收站恢复'),
      ],
    );
    final res = await _adminCommit(
      MainData(version: current.version + 1, updatedAt: now, list: list, reminders: current.reminders),
    );
    return res;
  }

  Future<SaveResult> purgeRecord(String id) async {
    if (role != AppRole.admin) {
      return const SaveResult(ok: false, synced: false, message: '只有管理员可以彻底删除');
    }
    final current = cache?.data ?? MainData.empty();
    final idx = current.list.indexWhere((r) => r.id == id && r.isDeleted);
    if (idx < 0)
      return const SaveResult(ok: false, synced: false, message: '回收站里没有这条记录');
    final now = nowIsoStr();
    final list = current.list
        .map((e) => RecordModel.fromJson(e.toJson()))
        .toList();
    list.removeAt(idx);
    final res = await _adminCommit(
      MainData(version: current.version + 1, updatedAt: now, list: list, reminders: current.reminders),
    );
    if (res.ok) await NativeBridge.cancelReminder(id);
    return res;
  }

  // ---------- 审核 ----------
  /// 通过并合并。返回 null 表示完全成功；返回非空字符串表示需要提示的告警/错误。
  Future<String?> approvePending(PendingRemote p) async {
    if (role != AppRole.admin) return '只有管理员可以审核';
    SyncService? sync;
    try {
      sync = await _makeSync();
    } catch (e) {
      return _errText(e);
    }
    if (sync == null) return '尚未配置同步';
    final c = cache;
    if (c == null) return '本机还没有正式库缓存，请先点“同步刷新”';
    if (c.dirty) return '本机有未同步的修改，请先点“同步刷新”';

    MainData newData;
    try {
      newData = applyPending(c.data, p.apply);
      // 审核通过也留一条历史，方便日后查是谁改的、什么时候通过的。
      final now = nowIsoStr();
      final adjusted = newData.list.map((r) {
        if (r.id != p.apply.data.id) return r;
        return r.copyWith(
          history: <RecordChange>[
            ...r.history,
            RecordChange(
              time: now,
              user: '管理员',
              action: '审核通过',
              detail:
                  '${p.apply.changeType == 'create'
                      ? '同意新增'
                      : p.apply.changeType == 'delete'
                      ? '同意删除'
                      : p.apply.changeType == 'restore'
                      ? '同意从回收站恢复'
                      : '同意修改'}（提交人：${p.apply.submitUser}）',
            ),
          ],
        );
      }).toList();
      newData = MainData(
        version: newData.version,
        updatedAt: newData.updatedAt,
        list: adjusted,
        reminders: c.data.reminders,
      );
    } catch (e) {
      return _errText(e);
    }

    String newSha;
    try {
      newSha = await sync.pushMain(newData, expectedSha: c.sha);
    } catch (e) {
      lastSyncError = _errText(e);
      notifyListeners();
      return '合并失败：$lastSyncError';
    }
    final nc = MainCache(
      data: newData,
      sha: newSha,
      fetchedAt: nowIsoStr(),
      dirty: false,
    );
    cache = nc;
    await store.saveCache(nc);
    pendingList = pendingList.where((e) => e.fileName != p.fileName).toList();
    lastSyncAt = nc.fetchedAt;
    notifyListeners();

    try {
      await sync.deletePending(p, reason: 'approve');
      return null;
    } catch (e) {
      lastSyncError = _errText(e);
      return '已合并到正式库，但清理待审文件失败：$lastSyncError。请稍后点“同步刷新”，若这条申请再次出现，点“驳回”即可清理';
    }
  }

  Future<String?> rejectPending(PendingRemote p) async {
    if (role != AppRole.admin) return '只有管理员可以审核';
    SyncService? sync;
    try {
      sync = await _makeSync();
    } catch (e) {
      return _errText(e);
    }
    if (sync == null) return '尚未配置同步';
    try {
      await sync.deletePending(p, reason: 'reject');
      pendingList = pendingList.where((e) => e.fileName != p.fileName).toList();
      notifyListeners();
      return null;
    } catch (e) {
      lastSyncError = _errText(e);
      notifyListeners();
      return '驳回失败：$lastSyncError';
    }
  }

  // ---------- 独立提醒 ----------
  Future<SaveResult> addReminder({
    required String title,
    required String date,
  }) async {
    final cfg = config;
    if (cfg == null)
      return const SaveResult(ok: false, synced: false, message: '尚未配置本机');
    if (cfg.role != AppRole.admin && cfg.role != AppRole.member) {
      return const SaveResult(ok: false, synced: false, message: '只读访客不能添加提醒');
    }
    final t = title.trim();
    if (t.isEmpty) {
      return const SaveResult(ok: false, synced: false, message: '请填写提醒的事由');
    }
    if (!isValidYmd(date)) {
      return const SaveResult(ok: false, synced: false, message: '提醒日期格式应为 2026-12-31');
    }
    final current = cache?.data ?? MainData.empty();
    final now = nowIsoStr();
    final item = ReminderItem(
      id: genUuid(),
      title: t,
      date: date,
      createTime: now,
      updateTime: now,
    );
    final list = <ReminderItem>[...current.reminders, item];
    final res = await _adminCommit(
      MainData(
        version: current.version + 1,
        updatedAt: now,
        list: current.list,
        reminders: list,
      ),
    );
    if (res.ok) await _applyReminder(item);
    return res;
  }

  Future<SaveResult> deleteReminder(String id) async {
    if (role != AppRole.admin && role != AppRole.member) {
      return const SaveResult(ok: false, synced: false, message: '只读访客不能删除提醒');
    }
    final current = cache?.data ?? MainData.empty();
    if (!current.reminders.any((e) => e.id == id)) {
      return const SaveResult(ok: false, synced: false, message: '提醒不存在或已删除');
    }
    final now = nowIsoStr();
    final list = current.reminders.where((e) => e.id != id).toList();
    final res = await _adminCommit(
      MainData(
        version: current.version + 1,
        updatedAt: now,
        list: current.list,
        reminders: list,
      ),
    );
    if (res.ok) await NativeBridge.cancelReminder(id);
    return res;
  }

  // ---------- 导入导出 ----------
  String exportJson() => buildBackupJson(cache?.data ?? MainData.empty());

  /// 导出备份文件：用同步密钥 AES-256-GCM 加密，旧版明文备份仍可恢复。
  Future<String> exportEncryptedBackup() async {
    final key = keyBytes;
    if (key == null) throw StateError('本机缺少同步密钥，无法加密备份');
    final obj = jsonDecode(exportJson());
    if (obj is! Map) throw const FormatException('备份生成失败');
    return CryptoService.encryptEnvelope(
      obj.cast<String, dynamic>(),
      key,
      aad: 'backup',
    );
  }

  /// 解析备份文本（自动识别加密备份与旧版明文备份），失败抛 FormatException。
  Future<BackupInfo> previewBackup(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) throw const FormatException('备份文件是空的');
    dynamic obj;
    try {
      obj = jsonDecode(trimmed);
    } catch (_) {
      throw const FormatException('文件内容不是有效的备份文件（JSON 格式错误）');
    }
    if (obj is Map) {
      final map = obj.cast<String, dynamic>();
      if (map['format'] == 'rq-envelope-v1') {
        final key = keyBytes;
        if (key == null) {
          throw const FormatException('这是加密备份，但本机没有同步密钥，无法恢复');
        }
        final payload = await CryptoService.decryptEnvelope(
          trimmed,
          key,
          expectedAad: 'backup',
        );
        return parseBackupJson(jsonEncode(payload));
      }
    }
    return parseBackupJson(text);
  }

  Future<String?> autoBackupText() => store.loadAutoBackupText();

  /// 用备份整个替换正式账本（管理员，先由界面验证回收站密码并二次确认）。
  /// 离线也能恢复：先保存本机并标记待上传，有网再上传。
  Future<SaveResult> restoreBackup(BackupInfo info) async {
    if (role != AppRole.admin) {
      return const SaveResult(ok: false, synced: false, message: '只有管理员可以恢复备份');
    }
    final current = cache?.data ?? MainData.empty();
    final now = nowIsoStr();
    final list = info.data.list
        .map((e) => RecordModel.fromJson(e.toJson()))
        .toList();
    final reminders = info.data.reminders
        .map(
          (e) => ReminderItem.fromJson({
            'id': e.id,
            'title': e.title,
            'date': e.date,
            'createTime': e.createTime,
            'updateTime': e.updateTime,
          }),
        )
        .toList();
    final res = await _adminCommit(
      MainData(
        version: (current.version > info.data.version ? current.version : info.data.version) + 1,
        updatedAt: now,
        list: list,
        reminders: reminders,
      ),
    );
    if (res.ok) await syncAllReminders();
    return res;
  }

  Future<String?> importJson(String text) async {
    if (role != AppRole.admin) return '只有管理员可以导入';
    MainData imported;
    try {
      final obj = jsonDecode(text);
      if (obj is! Map) return '内容不是有效的 JSON 对象';
      final map = obj.cast<String, dynamic>();
      final dataMap = map['data'] is Map
          ? (map['data'] as Map).cast<String, dynamic>()
          : map;
      if (dataMap['list'] is! List) return 'JSON 里没有找到记录列表 list';
      imported = MainData.fromJson(dataMap);
    } catch (e) {
      return '导入失败：内容不是有效的 JSON（${_errText(e)}）';
    }

    final current = cache?.data ?? MainData.empty();
    final list = current.list
        .map((e) => RecordModel.fromJson(e.toJson()))
        .toList();
    var changed = 0;
    for (final r in imported.list) {
      if (r.id.isEmpty || r.name.trim().isEmpty) continue;
      final i = list.indexWhere((e) => e.id == r.id);
      if (i >= 0) {
        list[i] = r;
      } else {
        list.add(r);
      }
      changed++;
    }
    if (changed == 0) return '没有可导入的有效记录（每条记录需要有 id 和姓名）';
    final now = nowIsoStr();
    final res = await _adminCommit(
      MainData(version: current.version + 1, updatedAt: now, list: list, reminders: current.reminders),
    );
    return res.synced ? null : res.message;
  }

  /// 批量导入旧账（管理员）。返回导入条数；失败抛异常。
  Future<int> importBulkRecords(List<RecordModel> records) async {
    if (role != AppRole.admin) throw Exception('只有管理员可以批量导入');
    if (records.isEmpty) return 0;
    final current = cache?.data ?? MainData.empty();
    final now = nowIsoStr();
    final list = current.list
        .map((e) => RecordModel.fromJson(e.toJson()))
        .toList();
    for (final r in records) {
      list.add(
        r.copyWith(id: r.id.isEmpty ? genUuid() : r.id, updateTime: now),
      );
    }
    final res = await _adminCommit(
      MainData(version: current.version + 1, updatedAt: now, list: list, reminders: current.reminders),
    );
    if (!res.ok) throw Exception(res.message);
    return records.length;
  }
}
