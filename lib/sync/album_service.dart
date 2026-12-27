import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../data/models.dart' show AppRole;
import 'gitee_client.dart';

/// 家庭相册设置（保存在仓库 data/album_config.json，所有成员共享；只有管理员可改）。
class AlbumSettings {
  final int maxTotalMb; // 相册总容量上限（MB）
  final int maxVideoMb; // 单个视频大小上限（MB）
  final int retentionDays; // 保留天数，0 表示永久保留
  final bool autoCleanup; // 是否自动清理过期/超量内容

  const AlbumSettings({
    this.maxTotalMb = 100,
    this.maxVideoMb = 10,
    this.retentionDays = 90,
    this.autoCleanup = true,
  });

  AlbumSettings copyWith({
    int? maxTotalMb,
    int? maxVideoMb,
    int? retentionDays,
    bool? autoCleanup,
  }) => AlbumSettings(
    maxTotalMb: maxTotalMb ?? this.maxTotalMb,
    maxVideoMb: maxVideoMb ?? this.maxVideoMb,
    retentionDays: retentionDays ?? this.retentionDays,
    autoCleanup: autoCleanup ?? this.autoCleanup,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'version': 1,
    'maxTotalMb': maxTotalMb,
    'maxVideoMb': maxVideoMb,
    'retentionDays': retentionDays,
    'autoCleanup': autoCleanup,
  };

  factory AlbumSettings.fromJson(Map<String, dynamic> j) {
    int asInt(dynamic v, int fallback) {
      if (v is num) return v.round();
      if (v is String) return int.tryParse(v) ?? fallback;
      return fallback;
    }

    final total = asInt(j['maxTotalMb'], 100).clamp(20, 1024);
    final video = asInt(j['maxVideoMb'], 10).clamp(2, 60);
    final days = asInt(j['retentionDays'], 90).clamp(0, 3650);
    return AlbumSettings(
      maxTotalMb: total,
      maxVideoMb: video,
      retentionDays: days,
      autoCleanup: j['autoCleanup'] != false,
    );
  }
}

/// 相册里的一条照片/视频（对应一个 Gitee Release 附件）。
class AlbumItem {
  final GiteeAttachment attachment;
  final bool isVideo;
  final DateTime? uploadedAt;
  final String ext;

  /// 列表用小缩略图（`albumthumb_<原文件名>`），旧附件可能没有。
  GiteeAttachment? thumbAttachment;

  AlbumItem({
    required this.attachment,
    required this.isVideo,
    required this.uploadedAt,
    required this.ext,
    this.thumbAttachment,
  });

  int get id => attachment.id;
  String get name => attachment.name;
  int get size => attachment.size;
  int get storageBytes => size + (thumbAttachment?.size ?? 0);
  int? get thumbId => thumbAttachment?.id;
  String get uploader => attachment.uploaderLogin;

  String get timeLabel {
    final t = uploadedAt;
    if (t == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  String get sizeLabel {
    if (size >= 1024 * 1024) {
      return '${(size / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    if (size >= 1024) return '${(size / 1024).toStringAsFixed(0)} KB';
    return '$size B';
  }

  static final RegExp _namePattern = RegExp(
    r'^album_(\d{8})_(\d{6})_(\d+)_([A-Za-z0-9]+)\.([A-Za-z0-9]+)$',
  );

  static String thumbNameFor(String originalName) => 'albumthumb_$originalName';

  static String? originalNameFromThumb(String name) {
    const prefix = 'albumthumb_';
    if (!name.startsWith(prefix)) return null;
    final original = name.substring(prefix.length);
    final m = _namePattern.firstMatch(original);
    if (m == null) return null;
    return original;
  }

  static AlbumItem? fromAttachment(GiteeAttachment a) {
    final m = _namePattern.firstMatch(a.name);
    if (m == null) return null;
    final ext = m.group(5)!.toLowerCase();
    const imageExts = <String>{'jpg', 'jpeg', 'png'};
    const videoExts = <String>{'mp4', 'mov', 'm4v', '3gp'};
    final isVideo = videoExts.contains(ext);
    if (!isVideo && !imageExts.contains(ext)) return null;
    DateTime? time;
    try {
      final d = m.group(1)!;
      final t = m.group(2)!;
      time = DateTime(
        int.parse(d.substring(0, 4)),
        int.parse(d.substring(4, 6)),
        int.parse(d.substring(6, 8)),
        int.parse(t.substring(0, 2)),
        int.parse(t.substring(2, 4)),
        int.parse(t.substring(4, 6)),
      );
    } catch (_) {}
    return AlbumItem(
      attachment: a,
      isVideo: isVideo,
      uploadedAt: time,
      ext: ext,
    );
  }
}

class AlbumSnapshot {
  final AlbumSettings settings;
  final List<AlbumItem> items;
  final int totalBytes;
  final String currentLogin;
  final int cleanedCount;
  final int pendingCleanupCount;

  const AlbumSnapshot({
    required this.settings,
    required this.items,
    required this.totalBytes,
    required this.currentLogin,
    this.cleanedCount = 0,
    this.pendingCleanupCount = 0,
  });
}

/// 家庭相册：照片/短视频作为人情簿数据仓库里一个固定 Release 的附件存放。
/// 不新建仓库，也不影响安装包更新用的 Release。
class AlbumService {
  final GiteeClient client;
  final String branch;

  AlbumService({required this.client, required this.branch});

  static const String releaseTag = 'family-album';
  static const String releaseName = '家庭相册（人情簿 App 附件）';
  static const String settingsPath = 'data/album_config.json';

  Future<GiteeReleaseInfo?> findRelease() => client.getReleaseByTag(releaseTag);

  Future<GiteeReleaseInfo> ensureRelease({bool createIfMissing = true}) async {
    var rel = await client.getReleaseByTag(releaseTag);
    if (rel != null && rel.id > 0) return rel;
    if (!createIfMissing) return const GiteeReleaseInfo(id: 0, tagName: releaseTag);
    rel = await client.createRelease(
      tag: releaseTag,
      name: releaseName,
      body: '家庭相册照片与短视频附件。请在“人情簿”App 的家庭相册里上传、查看和管理，不要手动删除。',
      branch: branch,
    );
    if (rel.id <= 0) {
      throw GiteeApiException('创建家庭相册 Release 失败：返回的 Release 编号无效');
    }
    return rel;
  }

  Future<AlbumSettings> loadSettings() async {
    final file = await client.getFile(settingsPath, ref: branch);
    if (file == null || file.content.trim().isEmpty) {
      return const AlbumSettings();
    }
    try {
      final obj = jsonDecode(file.decodedText());
      if (obj is Map) {
        return AlbumSettings.fromJson(obj.cast<String, dynamic>());
      }
    } catch (_) {}
    return const AlbumSettings();
  }

  Future<void> saveSettings(AlbumSettings settings) async {
    await client.putFile(
      pathInRepo: settingsPath,
      contentText: jsonEncode(settings.toJson()),
      message: 'chore: 更新家庭相册容量与清理设置',
      branch: branch,
    );
  }

  Future<List<AlbumItem>> listItems(int releaseId) async {
    final attachments = await client.listReleaseAttachments(releaseId);
    final thumbs = <String, GiteeAttachment>{};
    for (final a in attachments) {
      final original = AlbumItem.originalNameFromThumb(a.name);
      if (original != null) thumbs[original] = a;
    }
    final items = <AlbumItem>[];
    for (final a in attachments) {
      if (AlbumItem.originalNameFromThumb(a.name) != null) continue;
      final item = AlbumItem.fromAttachment(a);
      if (item != null) {
        item.thumbAttachment = thumbs[item.name];
        items.add(item);
      }
    }
    items.sort((a, b) {
      final at = a.uploadedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bt = b.uploadedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final c = bt.compareTo(at);
      if (c != 0) return c;
      return b.id.compareTo(a.id);
    });
    return items;
  }

  int totalBytesOf(List<AlbumItem> items) =>
      items.fold<int>(0, (sum, e) => sum + e.storageBytes);

  String buildFileName({required bool video, required String ext}) {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final rand = Random().nextInt(0xFFFFFF).toRadixString(16).padLeft(6, '0');
    final cleanExt = ext.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase();
    return 'album_${stamp}_${now.millisecondsSinceEpoch}_$rand.${cleanExt.isEmpty ? (video ? 'mp4' : 'jpg') : cleanExt}';
  }

  Future<Uint8List> download(AlbumItem item) async {
    final rel = await ensureRelease();
    return client.downloadReleaseAttachment(rel.id, item.id);
  }

  Future<Uint8List?> downloadThumb(AlbumItem item) async {
    final thumb = item.thumbAttachment;
    if (thumb == null) return null;
    final rel = await ensureRelease();
    return client.downloadReleaseAttachment(rel.id, thumb.id);
  }

  Future<AlbumItem> upload({
    required int releaseId,
    required bool isVideo,
    required String ext,
    required Uint8List bytes,
    Uint8List? thumbBytes,
  }) async {
    final name = buildFileName(video: isVideo, ext: ext);
    final att = await client.uploadReleaseAttachment(releaseId, name, bytes);
    GiteeAttachment? thumbAtt;
    if (thumbBytes != null && thumbBytes.isNotEmpty) {
      try {
        thumbAtt = await client.uploadReleaseAttachment(
          releaseId,
          AlbumItem.thumbNameFor(name),
          thumbBytes,
        );
      } catch (_) {
        // 缩略图失败不影响原图上传，阅读时会回退到下载原图。
        thumbAtt = null;
      }
    }
    return AlbumItem.fromAttachment(att) ??
        AlbumItem(
          attachment: att,
          isVideo: isVideo,
          uploadedAt: DateTime.now(),
          ext: ext,
          thumbAttachment: thumbAtt,
        );
  }

  /// 删除一条内容（连同缩略图附件）。
  Future<void> deleteItem(int releaseId, AlbumItem item) async {
    await client.deleteReleaseAttachment(releaseId, item.id);
    final thumbId = item.thumbId;
    if (thumbId != null) {
      try {
        await client.deleteReleaseAttachment(releaseId, thumbId);
      } catch (_) {}
    }
  }

  /// 计算按当前设置需要清理的条目（只计算、不删除）。
  List<AlbumItem> cleanupCandidates({
    required AlbumSettings settings,
    required List<AlbumItem> items,
    required DateTime now,
  }) {
    final candidates = <AlbumItem>[];
    var remaining = List<AlbumItem>.from(items);
    DateTime timeOf(AlbumItem e) => e.uploadedAt ?? DateTime.fromMillisecondsSinceEpoch(0);

    if (settings.retentionDays > 0) {
      final cutoff = now.subtract(Duration(days: settings.retentionDays));
      final expired = items.where((e) {
        final t = e.uploadedAt;
        return t != null && t.isBefore(cutoff);
      }).toList()..sort((a, b) => timeOf(a).compareTo(timeOf(b)));
      for (final item in expired) {
        candidates.add(item);
        remaining.removeWhere((e) => e.id == item.id);
      }
    }

    final limitBytes = settings.maxTotalMb * 1024 * 1024;
    var total = totalBytesOf(remaining);
    if (total > limitBytes) {
      remaining.sort((a, b) => timeOf(a).compareTo(timeOf(b)));
      for (final item in List<AlbumItem>.from(remaining)) {
        if (total <= limitBytes) break;
        candidates.add(item);
        total -= item.storageBytes;
      }
    }
    return candidates;
  }

  /// 清理过期、超过总容量的旧文件（只在管理员确认后调用）。返回删除数量。
  Future<int> cleanup({
    required int releaseId,
    required AlbumSettings settings,
    required List<AlbumItem> items,
    required DateTime now,
    bool manual = false,
  }) async {
    final candidates = cleanupCandidates(
      settings: settings,
      items: items,
      now: now,
    );
    var deleted = 0;
    for (final item in candidates) {
      await deleteItem(releaseId, item);
      deleted++;
    }
    return deleted;
  }

  bool canDelete(AlbumItem item, {required AppRole role, required String currentLogin}) {
    if (role == AppRole.admin) return true;
    if (role == AppRole.member &&
        currentLogin.isNotEmpty &&
        item.uploader.toLowerCase() == currentLogin.toLowerCase()) {
      return true;
    }
    return false;
  }

  Future<String> currentLogin() => client.getCurrentLogin();
}