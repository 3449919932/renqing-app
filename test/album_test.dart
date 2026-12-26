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
    expect(kAppVersion, '1.3.0');
  });
}