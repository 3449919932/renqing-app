import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'core/crypto.dart';
import 'core/native_bridge.dart';
import 'core/update_service.dart';
import 'core/format.dart';
import 'data/local_store.dart';
import 'data/models.dart';
import 'domain/ledger.dart';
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

  // ---------- 应用内更新状态 ----------
  UpdateInfo? availableUpdate;
  bool checkingUpdate = false;
  String? updateError;

  AppState(this.store);

  static const String _kToken = 'gitee_token';
  static const String _kKey = 'sync_key';

  Future<void> init() async {
    secrets = SecretStore(store);
    config = await store.loadConfig();
    cache = await store.loadCache();
    outbox = await store.loadOutbox();
    lastSyncAt = cache?.fetchedAt;
    if (config == null) {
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
      phase = AppPhase.setup;
      notifyListeners();
      return;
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

  List<RecordModel> get doneRecords {
    final list = main.list.where((r) => r.isDone).toList();
    list.sort((a, b) {
      final c = b.displayBackDate.compareTo(a.displayBackDate);
      if (c != 0) return c;
      return b.updateTime.compareTo(a.updateTime);
    });
    return list;
  }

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

  /// 有提醒日期且已到期（今天或更早）的待回礼记录。
  List<RecordModel> get dueReminders {
    final today = todayYmd();
    final list = dueRecords
        .where(
          (r) =>
              r.remindDate.isNotEmpty &&
              isValidYmd(r.remindDate) &&
              r.remindDate.compareTo(today) <= 0,
        )
        .toList();
    list.sort((a, b) => a.remindDate.compareTo(b.remindDate));
    return list;
  }

  /// 未来 7 天内要提醒的待回礼。
  List<RecordModel> get upcomingReminders {
    final now = DateTime.now();
    final today = todayYmd();
    final end = DateTime(
      now.year,
      now.month,
      now.day,
    ).add(const Duration(days: 7));
    final endYmd =
        '${end.year}-${end.month.toString().padLeft(2, '0')}-${end.day.toString().padLeft(2, '0')}';
    final list = dueRecords
        .where(
          (r) =>
              r.remindDate.isNotEmpty &&
              isValidYmd(r.remindDate) &&
              r.remindDate.compareTo(today) > 0 &&
              r.remindDate.compareTo(endYmd) <= 0,
        )
        .toList();
    list.sort((a, b) => a.remindDate.compareTo(b.remindDate));
    return list;
  }

  DateTime _reminderTime(String ymd) {
    final p = ymd.split('-').map(int.parse).toList();
    final at = DateTime(p[0], p[1], p[2], 9, 0);
    final now = DateTime.now();
    if (at.isBefore(now)) return now.add(const Duration(seconds: 3));
    return at;
  }

  /// 把提醒写入系统日程通知（不支持的平台静默忽略）。
  Future<void> _applyNativeReminder(RecordModel r) async {
    if (r.id.isEmpty) return;
    if (!r.isDue || r.remindDate.isEmpty || !isValidYmd(r.remindDate)) {
      await NativeBridge.cancelReminder(r.id);
      return;
    }
    final who = r.name.trim().isEmpty ? '亲友' : r.name.trim();
    final event = r.event.trim().isEmpty ? '' : '（${r.event.trim()}）';
    final body = '$who$event 还欠回礼 ${fmtYuan(r.balance)}，记得回礼';
    await NativeBridge.scheduleReminder(
      id: r.id,
      title: '人情簿回礼提醒',
      body: body,
      at: _reminderTime(r.remindDate),
    );
  }

  /// 把正式库里所有有提醒日期的记录重新同步到本机通知（启动/刷新后调用）。
  Future<void> syncAllReminders() async {
    if (role != AppRole.admin) return;
    for (final r in main.list) {
      if (r.remindDate.isNotEmpty) {
        await _applyNativeReminder(r);
      }
    }
  }

  Future<void> saveRecordHistoryLocal(RecordModel r) async {
    await _applyNativeReminder(r);
  }

  /// 保存自定义更新源地址（空串表示恢复默认 GitHub Release）。
  Future<void> setUpdateUrl(String url) async {
    final cfg = config;
    if (cfg == null) return;
    cfg.updateUrl = url.trim();
    await store.saveConfig(cfg);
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

    await secrets.write(_kToken, t);
    await secrets.write(_kKey, base64Encode(kb));
    await store.saveConfig(cfg);

    config = cfg;
    token = t;
    keyBytes = kb;
    syncKeyText = base64Encode(kb);
    lastSyncError = null;
    _sessionEditPassword = null;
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
    await store.clearLocalData();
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

  Future<bool> _doRefresh({bool silent = false}) async {
    if (config == null || phase != AppPhase.ready) return false;
    syncing = true;
    if (!silent) lastSyncError = null;
    notifyListeners();
    try {
      final sync = await _makeSync();
      if (sync == null) throw GiteeApiException('本机缺少令牌或同步密钥，请重新配置');
      if (config!.role == AppRole.admin) {
        await _refreshAdmin(sync);
      } else {
        await _refreshReader(sync);
      }
      lastSyncAt = nowIsoStr();
      lastSyncError = null;
      return true;
    } catch (e) {
      lastSyncError = _errText(e);
      return false;
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  Future<void> _refreshAdmin(SyncService sync) async {
    var c = cache;
    // 先补推管理员离线改动
    if (c != null && c.dirty) {
      final newSha = await sync.pushMain(
        c.data,
        sha: c.sha.isEmpty ? null : c.sha,
      );
      c.sha = newSha;
      c.fetchedAt = nowIsoStr();
      c.dirty = false;
      await store.saveCache(c);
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
        );
        await store.saveCache(cache!);
      }
      final local = cache!;
      local.dirty = true;
      final newSha = await sync.pushMain(
        local.data,
        sha: local.sha.isEmpty ? null : local.sha,
      );
      local.sha = newSha;
      local.fetchedAt = nowIsoStr();
      local.dirty = false;
      await store.saveCache(local);
    }
    // 确保 pending 分支存在（失败不阻塞主流程，成员提交时会提示）
    try {
      await sync.ensurePendingBranch();
    } catch (_) {}
    final res = await sync.listPending();
    pendingList = res.items;
    skippedPending = res.skipped;
  }

  Future<void> _refreshReader(SyncService sync) async {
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
    final c = MainCache(
      data: newData,
      sha: oldSha,
      fetchedAt: cache?.fetchedAt ?? '',
      dirty: true,
    );
    cache = c;
    await store.saveCache(c);
    notifyListeners();

    SyncService? sync;
    try {
      sync = await _makeSync();
    } catch (_) {
      sync = null;
    }
    if (sync == null) {
      return const SaveResult(
        ok: true,
        synced: false,
        message: '已保存到本机，但尚未配置同步。配置好网络后点“同步刷新”重试',
      );
    }
    try {
      final newSha = await sync.pushMain(
        newData,
        sha: oldSha.isEmpty ? null : oldSha,
      );
      c.sha = newSha;
      c.fetchedAt = nowIsoStr();
      c.dirty = false;
      await store.saveCache(c);
      lastSyncAt = c.fetchedAt;
      lastSyncError = null;
      notifyListeners();
      return const SaveResult(ok: true, synced: true, message: '已保存并同步');
    } catch (e) {
      lastSyncError = _errText(e);
      notifyListeners();
      return SaveResult(
        ok: true,
        synced: false,
        message: '已保存到本机，但同步失败：$lastSyncError。联网后点“同步刷新”重试',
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
          message: '已存入本机待提交队列（$msg）。联网后点“同步刷新”会自动重试提交',
        );
      }
    }
    outbox.add(
      OutboxItem(apply: apply, fileName: fileName, lastError: '尚未配置同步'),
    );
    await store.saveOutbox(outbox);
    notifyListeners();
    return const SaveResult(
      ok: true,
      synced: false,
      message: '已存入本机待提交队列，联网后点“同步刷新”会自动重试提交',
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

    final actor = cfg.role.label;
    if (cfg.role == AppRole.member) {
      final old = isNew ? null : findRecord(draft.id);
      final hist = <RecordChange>[
        ...?old?.history,
        RecordChange(
          time: now,
          user: actor,
          action: isNew ? '成员新增' : '成员修改',
          detail: describeRecordEdit(old, draft),
        ),
      ];
      final data = draft.copyWith(
        id: draft.id.isEmpty ? genUuid() : draft.id,
        createTime: isNew || draft.createTime.isEmpty ? now : draft.createTime,
        updateTime: now,
        isDeleted: false,
        history: hist,
      );
      return _submitPending(
        changeType: isNew ? 'create' : 'update',
        data: data,
      );
    }

    // 管理员：直接改正式库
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
    );
    final res = await _adminCommit(newData);
    if (res.ok) await _applyNativeReminder(saved);
    return res;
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
      MainData(version: current.version + 1, updatedAt: now, list: list),
    );
    if (res.ok) await NativeBridge.cancelReminder(id);
    return res;
  }

  Future<SaveResult> restoreRecord(String id) async {
    if (role != AppRole.admin) {
      return const SaveResult(ok: false, synced: false, message: '只有管理员可以恢复记录');
    }
    final current = cache?.data ?? MainData.empty();
    final idx = current.list.indexWhere((r) => r.id == id && r.isDeleted);
    if (idx < 0)
      return const SaveResult(ok: false, synced: false, message: '回收站里没有这条记录');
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
      MainData(version: current.version + 1, updatedAt: now, list: list),
    );
    if (res.ok) await _applyNativeReminder(list[idx]);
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
      MainData(version: current.version + 1, updatedAt: now, list: list),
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
                      : '同意修改'}（提交人：${p.apply.submitUser}）',
            ),
          ],
        );
      }).toList();
      newData = MainData(
        version: newData.version,
        updatedAt: newData.updatedAt,
        list: adjusted,
      );
    } catch (e) {
      return _errText(e);
    }

    String newSha;
    try {
      newSha = await sync.pushMain(newData, sha: c.sha.isEmpty ? null : c.sha);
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
    for (final r in newData.list) {
      if (r.id == p.apply.data.id) await _applyNativeReminder(r);
    }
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

  // ---------- 导入导出 ----------
  String exportJson() {
    return const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
      'app': 'renqing',
      'version': 1,
      'exportedAt': nowIsoStr(),
      'data': (cache?.data ?? MainData.empty()).toJson(),
    });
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
      MainData(version: current.version + 1, updatedAt: now, list: list),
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
      MainData(version: current.version + 1, updatedAt: now, list: list),
    );
    if (!res.ok) throw Exception(res.message);
    for (final r in records) {
      if (r.remindDate.isNotEmpty) await _applyNativeReminder(r);
    }
    return records.length;
  }
}
