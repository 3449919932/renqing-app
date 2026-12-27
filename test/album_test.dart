import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:renqing_app/core/update_service.dart';
import 'package:renqing_app/sync/album_service.dart';
import 'package:renqing_app/sync/gitee_client.dart';

void main() {
  test('相册设置默认值与容错解析', () {
    const d = AlbumSettings();
    expect(d.maxTotalMb, 100);
    expect(d.maxVideoMb, 10);
    expect(d.retentionDays, 90);
    expect(d.autoCleanup, true);

    final s = AlbumSettings.fromJson(<String, dynamic>{
      'maxTotalMb': 200,
      'maxVideoMb': 15,
      'retentionDays': 30,
      'autoCleanup': false,
    });
    expect(s.maxTotalMb, 200);
    expect(s.maxVideoMb, 15);
    expect(s.retentionDays, 30);
    expect(s.autoCleanup, false);

    final clamped = AlbumSettings.fromJson(<String, dynamic>{
      'maxTotalMb': 99999,
      'maxVideoMb': 1,
      'retentionDays': -5,
    });
    expect(clamped.maxTotalMb, 1024);
    expect(clamped.maxVideoMb, 2);
    expect(clamped.retentionDays, 0);
  });

  test('相册文件名解析出时间、类型与扩展名', () {
    final jpg = AlbumItem.fromAttachment(
      const GiteeAttachment(
        id: 7,
        name: 'album_20261226_153045_1798270245000_abc123.jpg',
        size: 123456,
        uploaderLogin: 'dafeiyu_x',
      ),
    );
    expect(jpg, isNotNull);
    expect(jpg!.isVideo, false);
    expect(jpg.uploadedAt, DateTime(2026, 12, 26, 15, 30, 45));
    expect(jpg.sizeLabel, '121 KB');
    expect(jpg.timeLabel, '2026-12-26 15:30');

    final mp4 = AlbumItem.fromAttachment(
      const GiteeAttachment(
        id: 8,
        name: 'album_20261226_160000_1798272000000_ff00aa.mp4',
        size: 5 * 1024 * 1024,
      ),
    );
    expect(mp4, isNotNull);
    expect(mp4!.isVideo, true);
    expect(mp4.sizeLabel, '5.0 MB');

    expect(
      AlbumItem.fromAttachment(
        const GiteeAttachment(id: 9, name: 'renqing-android.apk', size: 1),
      ),
      isNull,
    );
    expect(
      AlbumItem.fromAttachment(
        const GiteeAttachment(id: 10, name: 'album_bad_name.txt', size: 1),
      ),
      isNull,
    );
  });

  test('Gitee 成员权限解析', () {
    final editor = GiteeMember.fromJson(<String, dynamic>{
      'login': 'family_editor',
      'permissions': <String, dynamic>{'pull': true, 'push': true, 'admin': false},
    });
    expect(editor.permission, 'push');
    expect(editor.permissionLabel, '编辑者');

    final viewer = GiteeMember.fromJson(<String, dynamic>{
      'login': 'family_viewer',
      'permissions': <String, dynamic>{'pull': true, 'push': false, 'admin': false},
    });
    expect(viewer.permission, 'pull');
    expect(viewer.permissionLabel, '只读');

    final admin = GiteeMember.fromJson(<String, dynamic>{
      'login': 'owner',
      'permissions': <String, dynamic>{'pull': true, 'push': true, 'admin': true},
    });
    expect(admin.permission, 'admin');
    expect(admin.permissionLabel, '管理员');
  });

  test('更新源优先使用 Gitee 且版本已升级', () {
    expect(UpdateService.defaultManifestUrls.first, contains('gitee.com'));
    expect(kAppVersion, '1.4.0');
  });

  test('相册缩略图命名与容量统计', () {
    const original = 'album_20261227_120000_1798344000000_abc123.jpg';
    final thumbName = AlbumItem.thumbNameFor(original);
    expect(thumbName, 'albumthumb_$original');
    expect(AlbumItem.originalNameFromThumb(thumbName), original);
    expect(AlbumItem.originalNameFromThumb(original), isNull);

    final item = AlbumItem(
      attachment: const GiteeAttachment(id: 11, name: original, size: 1000, uploaderLogin: 'editor'),
      isVideo: false,
      uploadedAt: DateTime(2026, 12, 27),
      ext: 'jpg',
      thumbAttachment: GiteeAttachment(
        id: 12,
        name: thumbName,
        size: 120,
        uploaderLogin: 'editor',
      ),
    );
    expect(item.storageBytes, 1120);
    expect(item.thumbId, 12);
  });

  test('更新清单 Ed25519 验签与地址白名单', () async {
    final keyPair = await Ed25519().newKeyPair();
    final pub = await keyPair.extractPublicKey();
    final pubB64 = base64Encode(pub.bytes);
    final info = UpdateInfo(
      version: '1.4.0',
      notes: 'test',
      androidUrl: 'https://gitee.com/dafeiyu_x/renqingpu-updata/releases/download/v1.4.0/a.apk',
      androidSha256: 'aa' * 32,
      iosUrl: 'https://gitee.com/dafeiyu_x/renqingpu-updata/releases/download/v1.4.0/a.ipa',
      iosSha256: 'bb' * 32,
      pageUrl: 'https://gitee.com/dafeiyu_x/renqingpu-updata/releases/tag/v1.4.0',
    );
    final payload = UpdateService.signingPayloadFromInfo(info);
    final sig = await Ed25519().sign(utf8.encode(payload), keyPair: keyPair);
    final sigB64 = base64Encode(sig.bytes);

    expect(
      await UpdateService.verifyUpdateSignature(
        info,
        signatureBase64: sigB64,
        publicKeyBase64: pubB64,
      ),
      true,
    );
    final tampered = UpdateInfo(
      version: '1.4.1',
      notes: 'test',
      androidUrl: 'https://gitee.com/dafeiyu_x/renqingpu-updata/releases/download/v1.4.1/a.apk',
      androidSha256: 'aa' * 32,
      iosUrl: 'https://gitee.com/dafeiyu_x/renqingpu-updata/releases/download/v1.4.1/a.ipa',
      iosSha256: 'bb' * 32,
      pageUrl: 'https://gitee.com/dafeiyu_x/renqingpu-updata/releases/tag/v1.4.1',
    );
    expect(
      await UpdateService.verifyUpdateSignature(
        tampered,
        signatureBase64: sigB64,
        publicKeyBase64: pubB64,
      ),
      false,
    );
    expect(
      await UpdateService.verifyUpdateSignature(
        info,
        signatureBase64: '',
        publicKeyBase64: pubB64,
      ),
      false,
    );

    expect(UpdateService.isAllowedUrl('https://gitee.com/a/b'), true);
    expect(UpdateService.isAllowedUrl('https://github.com/a/b'), true);
    expect(UpdateService.isAllowedUrl('http://gitee.com/a/b'), false);
    expect(UpdateService.isAllowedUrl('https://evil.example.com/a.apk'), false);
    expect(UpdateService.isAllowedUrl('not a url'), false);
  });
}
