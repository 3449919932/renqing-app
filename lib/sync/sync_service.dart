import '../core/crypto.dart';
import '../core/format.dart';
import '../data/models.dart';
import 'gitee_client.dart';

class PendingListResult {
  final List<PendingRemote> items;
  final int skipped;

  PendingListResult({required this.items, required this.skipped});
}

/// 业务级同步：分支隔离 + AES-256-GCM 信封。
/// 正式分支（仓库默认分支，通常 master）放 data/main.json（仅管理员可推）；
/// pending 分支放 pending/*.json（成员可写）。
class SyncService {
  final GiteeClient client;
  final List<int> keyBytes;
  final String mainBranch;

  static const String mainPath = 'data/main.json';
  static const String pendingDir = 'pending';
  static const String pendingBranch = 'pending';

  SyncService({
    required this.client,
    required this.keyBytes,
    required this.mainBranch,
  });

  Future<MainCache?> pullMain() async {
    final f = await client.getFile(mainPath, ref: mainBranch);
    if (f == null) return null;
    final map = await CryptoService.decryptEnvelope(
      f.decodedText(),
      keyBytes,
      expectedAad: 'main',
    );
    final data = MainData.fromJson(map);
    return MainCache(data: data, sha: f.sha, fetchedAt: nowIsoStr());
  }

  /// [expectedSha] 传 null 表示不检查冲突（仅兼容旧测试/初始化）；
  /// 传空串表示预期远端无文件；传非空 sha 表示必须与远端一致，否则冲突。
  Future<String> pushMain(MainData data, {String? expectedSha}) async {
    final env = await CryptoService.encryptEnvelope(
      data.toJson(),
      keyBytes,
      aad: 'main',
    );
    return client.putFile(
      pathInRepo: mainPath,
      contentText: env,
      message: 'main: version ${data.version} (${data.updatedAt})',
      branch: mainBranch,
      expectedSha: expectedSha,
    );
  }

  Future<String> submitPending(PendingApply apply, String fileName) async {
    final env = await CryptoService.encryptEnvelope(
      apply.toJson(),
      keyBytes,
      aad: 'pending',
    );
    return client.putFile(
      pathInRepo: '$pendingDir/$fileName',
      contentText: env,
      message: 'pending: ${apply.changeType} ${apply.data.id}',
      branch: pendingBranch,
    );
  }

  Future<PendingListResult> listPending() async {
    final files = await client.listDir(pendingDir, ref: pendingBranch);
    final items = <PendingRemote>[];
    var skipped = 0;
    for (final f in files) {
      try {
        final full = await client.getFile(
          '$pendingDir/${f.name}',
          ref: pendingBranch,
        );
        if (full == null) continue;
        final map = await CryptoService.decryptEnvelope(
          full.decodedText(),
          keyBytes,
          expectedAad: 'pending',
        );
        final apply = PendingApply.fromJson(map);
        items.add(PendingRemote(apply: apply, fileName: f.name, sha: full.sha));
      } on FormatException {
        skipped++;
      }
    }
    return PendingListResult(items: items, skipped: skipped);
  }

  Future<void> deletePending(PendingRemote p, {required String reason}) async {
    await client.deleteFile(
      pathInRepo: '$pendingDir/${p.fileName}',
      sha: p.sha,
      message: '$reason: ${p.fileName}',
      branch: pendingBranch,
    );
  }

  /// 管理员初始化时确保 pending 分支存在（已存在则忽略）。
  Future<void> ensurePendingBranch() async {
    await client.createBranch(newBranch: pendingBranch, fromBranch: mainBranch);
  }
}
