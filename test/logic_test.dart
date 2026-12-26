import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:renqing_app/core/backup_service.dart';
import 'package:renqing_app/core/bulk_import.dart';
import 'package:renqing_app/core/crypto.dart';
import 'package:renqing_app/core/export_service.dart';
import 'package:renqing_app/core/format.dart';
import 'package:renqing_app/core/ocr_parser.dart';
import 'package:renqing_app/core/update_service.dart';
import 'package:renqing_app/core/xlsx_service.dart';
import 'package:renqing_app/data/models.dart';
import 'package:renqing_app/domain/ledger.dart';
import 'package:renqing_app/sync/gitee_client.dart';
import 'package:renqing_app/sync/sync_service.dart';

void main() {
  _v120Tests();
  group('姓名搜索', () {
    RecordModel rec(String name, {String event = '', String remark = ''}) =>
        RecordModel(
          id: name,
          name: name,
          event: event,
          eventDate: '2026-01-01',
          moneyIn: 100,
          moneyBack: 0,
          remark: remark,
          createTime: '2026-01-01',
          updateTime: '2026-01-01',
        );
    final records = <RecordModel>[
      rec('张三', event: '结婚', remark: '老同学'),
      rec('李四', event: '乔迁'),
      rec('张小明', event: '生子'),
    ];

    test('姓名/事由/备注都能搜到，空查询返回全部', () {
      expect(filterRecordsByQuery(records, '').length, 3);
      expect(filterRecordsByQuery(records, '  ').length, 3);
      expect(filterRecordsByQuery(records, '张三').single.name, '张三');
      expect(filterRecordsByQuery(records, '张').length, 2);
      expect(filterRecordsByQuery(records, '结婚').single.name, '张三');
      expect(filterRecordsByQuery(records, '老同学').single.name, '张三');
      expect(filterRecordsByQuery(records, '王五'), isEmpty);
    });
  });

  group('金额与格式', () {
    test('人民币大写', () {
      expect(fmtYuanUpper(0), '零元整');
      expect(fmtYuanUpper(50000), '伍佰元整');
      expect(fmtYuanUpper(50050), '伍佰元伍角');
      expect(fmtYuanUpper(50005), '伍佰元零伍分');
      expect(fmtYuanUpper(50055), '伍佰元伍角伍分');
      expect(fmtYuanUpper(100500), '壹仟零伍元整');
      expect(fmtYuanUpper(100000000), '壹佰万元整');
      expect(fmtYuanUpper(-80000), '负捌佰元整');
    });

    test('元转分', () {
      expect(parseYuanToCents('800'), 80000);
      expect(parseYuanToCents('800.5'), 80050);
      expect(parseYuanToCents('800.50'), 80050);
      expect(parseYuanToCents('¥1,234.56'), 123456);
      expect(parseYuanToCents('0.01'), 1);
      expect(parseYuanToCents(''), null);
      expect(parseYuanToCents('abc'), null);
      expect(parseYuanToCents('1.234'), null);
      expect(parseYuanToCents('-5'), null);
    });

    test('分转显示', () {
      expect(fmtYuan(80000), '¥800.00');
      expect(fmtYuan(123456), '¥1,234.56');
      expect(fmtYuan(1), '¥0.01');
      expect(fmtYuan(-50000), '-¥500.00');
      expect(centsToPlain(80000), '800.00');
      expect(centsToPlain(1), '0.01');
    });

    test('日期与 UUID', () {
      expect(isValidYmd('2026-12-25'), true);
      expect(isValidYmd('2026-02-30'), false);
      expect(isValidYmd('2026-2-5'), false);
      final id = genUuid();
      expect(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(id),
        true,
      );
      expect(genUuid() != id, true);
    });
  });

  group('记录模型与状态', () {
    RecordModel rec({
      int moneyIn = 0,
      int moneyBack = 0,
      bool deleted = false,
    }) => RecordModel(
      id: 'id1',
      name: '张三',
      relation: '亲戚',
      event: '结婚',
      eventDate: '2026-12-20',
      moneyIn: moneyIn,
      moneyBack: moneyBack,
      backDate: '',
      remark: '随礼',
      createTime: '2026-12-20T10:00:00',
      updateTime: '2026-12-21T10:00:00',
      isDeleted: deleted,
    );

    test('状态分类', () {
      expect(rec(moneyIn: 80000).isDue, true);
      expect(rec(moneyIn: 80000).statusLabel, '待回礼');
      expect(rec(moneyIn: 80000, moneyBack: 30000).isDue, true);
      expect(rec(moneyIn: 80000, moneyBack: 30000).statusLabel, '部分回礼');
      expect(rec(moneyIn: 80000).balance, 80000);
      expect(rec(moneyIn: 80000, moneyBack: 80000).isDone, true);
      expect(rec(moneyIn: 80000, moneyBack: 80000).isReturned, true);
      expect(rec(moneyIn: 80000, moneyBack: 80000).isGiftGiven, false);
      expect(rec(moneyIn: 80000, moneyBack: 80000).statusLabel, '已回礼');
      expect(rec(moneyIn: 80000, moneyBack: 100000).isDone, false);
      expect(rec(moneyIn: 80000, moneyBack: 100000).isGiftGiven, true);
      expect(rec(moneyIn: 80000, moneyBack: 100000).statusLabel, '已送礼');
      expect(rec(moneyIn: 0, moneyBack: 50000).isGiftGiven, true);
      expect(rec(moneyIn: 0, moneyBack: 0).isDue, false);
      expect(rec(moneyIn: 0, moneyBack: 0).isReturned, false);
      expect(rec(moneyIn: 0, moneyBack: 0).isGiftGiven, false);
      expect(rec(moneyIn: 80000, deleted: true).isDue, false);
      expect(rec(moneyIn: 80000, deleted: true).isDone, false);
      expect(rec().isDone, false);
      final done = rec(moneyIn: 80000, moneyBack: 80000);
      expect(done.displayBackDate, '2026-12-21');
    });

    test('JSON 往返', () {
      final r = rec(moneyIn: 80000, moneyBack: 50000);
      final r2 = RecordModel.fromJson(r.toJson());
      expect(r2.id, r.id);
      expect(r2.moneyIn, 80000);
      expect(r2.moneyBack, 50000);
      expect(r2.balance, 30000);
    });

    test('统计', () {
      final all = <RecordModel>[
        rec(moneyIn: 80000),
        rec(moneyIn: 80000, moneyBack: 30000),
        rec(moneyIn: 80000, moneyBack: 80000),
        rec(moneyIn: 50000, moneyBack: 80000),
        rec(moneyIn: 10000, deleted: true),
      ];
      final s = computeStats(all);
      expect(s.totalIn, 290000);
      expect(s.totalBack, 190000);
      expect(s.dueCount, 2);
      expect(s.totalDue, 80000 + 50000);
      expect(s.doneCount, 1);
      expect(s.giftCount, 1);
      expect(s.totalOver, 30000);
      expect(s.deletedCount, 1);
    });
  });

  group('加解密与密码', () {
    test('信封 AES-GCM 往返与防篡改', () async {
      final key = CryptoService.randomBytes(32);
      final payload = <String, dynamic>{
        'version': 3,
        'updatedAt': '2026-12-25T10:00:00',
        'list': <dynamic>[],
      };
      final env = await CryptoService.encryptEnvelope(
        payload,
        key,
        aad: 'main',
      );
      final dec = await CryptoService.decryptEnvelope(
        env,
        key,
        expectedAad: 'main',
      );
      expect(dec['version'], 3);
      // 错误用途
      expect(
        () => CryptoService.decryptEnvelope(env, key, expectedAad: 'pending'),
        throwsFormatException,
      );
      // 错误密钥
      final badKey = CryptoService.randomBytes(32);
      expect(
        () => CryptoService.decryptEnvelope(env, badKey, expectedAad: 'main'),
        throwsFormatException,
      );
      // 篡改密文
      final map = jsonDecode(env) as Map<String, dynamic>;
      final ct = base64Decode(map['ciphertext'] as String);
      ct[0] = ct[0] ^ 0xff;
      map['ciphertext'] = base64Encode(ct);
      expect(
        () => CryptoService.decryptEnvelope(
          jsonEncode(map),
          key,
          expectedAad: 'main',
        ),
        throwsFormatException,
      );
      // 每次加密 nonce 不同
      final env2 = await CryptoService.encryptEnvelope(
        payload,
        key,
        aad: 'main',
      );
      expect(env2 != env, true);
    });

    test('同步密钥解析', () {
      final k = CryptoService.generateSyncKey();
      expect(CryptoService.parseSyncKey(k)?.length, 32);
      expect(
        CryptoService.keyFingerprint(CryptoService.parseSyncKey(k)!),
        isNotEmpty,
      );
      expect(CryptoService.parseSyncKey('not-a-key'), null);
    });

    test('Argon2id 密码哈希与校验', () async {
      final sw = Stopwatch()..start();
      final hash = await PasswordHasher.hash('1234');
      final cost = sw.elapsedMilliseconds;
      expect(hash.contains(':'), true);
      expect(await PasswordHasher.verify('1234', hash), true);
      expect(await PasswordHasher.verify('1235', hash), false);
      expect(await PasswordHasher.verify('1234', 'bad-format'), false);
      // 记录耗时，便于掌握真机解锁大致耗时（纯 Dart）
      // ignore: avoid_print
      print('Argon2id hash cost on this machine: ${cost}ms');
    }, timeout: const Timeout(Duration(seconds: 60)));
  });

  group('审核合并', () {
    MainData baseMain() => MainData(
      version: 5,
      updatedAt: '2026-12-20T00:00:00',
      list: <RecordModel>[
        RecordModel(
          id: 'rec1',
          name: '张三',
          relation: '亲戚',
          event: '结婚',
          eventDate: '2026-12-20',
          moneyIn: 80000,
          moneyBack: 0,
          remark: '',
          createTime: '2026-12-20T00:00:00',
          updateTime: '2026-12-20T00:00:00',
        ),
      ],
    );

    PendingApply apply(String type, RecordModel data) => PendingApply(
      applyId: 'a1',
      submitUser: '妈妈',
      submitTime: '2026-12-21T00:00:00',
      changeType: type,
      baseVersion: 5,
      data: data,
    );

    test('新增申请合并', () {
      final m = baseMain();
      final incoming = RecordModel.fromJson(m.list.first.toJson())
        ..id = 'rec2'
        ..name = '李四'
        ..moneyIn = 50000;
      final out = applyPending(
        m,
        apply('create', incoming),
        nowIso: '2026-12-25T10:00:00',
      );
      expect(out.version, 6);
      expect(out.list.length, 2);
      expect(out.list.firstWhere((r) => r.id == 'rec2').name, '李四');
      expect(m.list.length, 1); // 不修改入参
    });

    test('修改申请合并并保留 createTime/删除标记', () {
      final m = baseMain();
      final incoming = RecordModel.fromJson(m.list.first.toJson())
        ..moneyBack = 80000
        ..backDate = '2026-12-24'
        ..updateTime = 'fake';
      final out = applyPending(
        m,
        apply('update', incoming),
        nowIso: '2026-12-25T10:00:00',
      );
      final r = out.list.first;
      expect(r.moneyBack, 80000);
      expect(r.balance, 0);
      expect(r.isDone, true);
      expect(r.createTime, '2026-12-20T00:00:00');
      expect(r.updateTime, '2026-12-25T10:00:00');
    });

    test('修改不存在的记录报错', () {
      final m = baseMain();
      final incoming = RecordModel.fromJson(m.list.first.toJson())
        ..id = 'missing';
      expect(
        () => applyPending(m, apply('update', incoming)),
        throwsFormatException,
      );
    });

    test('删除申请移入回收站', () {
      final m = baseMain();
      final out = applyPending(
        m,
        apply('delete', m.list.first),
        nowIso: '2026-12-25T10:01:00',
      );
      expect(out.list.first.isDeleted, true);
      expect(out.list.first.isDue, false);
    });

    test('差异行', () {
      final m = baseMain();
      final incoming = RecordModel.fromJson(m.list.first.toJson())
        ..moneyBack = 80000
        ..remark = '回礼 800';
      final rows = diffPending(m, apply('update', incoming));
      final fields = rows.map((e) => e.field).toList();
      expect(fields.contains('我给他'), true);
      expect(fields.contains('备注'), true);
      expect(fields.contains('状态'), true);
      expect(fields.contains('姓名'), false);
      final remarkRow = rows.firstWhere((e) => e.field == '备注');
      expect(remarkRow.oldValue, '');
      expect(remarkRow.newValue, '回礼 800');
    });
  });

  group('Gitee 同步流程（模拟 HTTP）', () {
    test('管理员推 main 并拉回，成员提交 pending 并列出', () async {
      final key = CryptoService.randomBytes(32);
      final store = <String, String>{}; // path|ref -> content text
      final shas = <String, String>{};
      var shaCounter = 0;

      String keyOf(String path, String ref) => '$path|$ref';

      final mock = MockClient((request) async {
        final path = Uri.decodeComponent(
          request.url.path.split('/contents/').last,
        );
        if (request.method == 'GET') {
          if (path == 'pending') {
            // 目录列表
            final files = store.keys
                .where(
                  (k) => k.startsWith('pending/') && k.endsWith('|pending'),
                )
                .map((k) => k.split('|').first)
                .toList();
            final arr = files
                .map(
                  (p) => <String, dynamic>{
                    'type': 'file',
                    'name': p.split('/').last,
                    'path': p,
                    'sha': shas[keyOf(p, 'pending')] ?? '',
                  },
                )
                .toList();
            return http.Response(
              jsonEncode(arr),
              200,
              headers: <String, String>{'content-type': 'application/json'},
            );
          }
          final ref = request.url.queryParameters['ref'] ?? '';
          final content = store[keyOf(path, ref)];
          if (content == null)
            return http.Response('{"message":"Not Found"}', 404);
          return http.Response(
            jsonEncode(<String, dynamic>{
              'type': 'file',
              'name': path.split('/').last,
              'path': path,
              'sha': shas[keyOf(path, ref)],
              'content': base64Encode(utf8.encode(content)),
            }),
            200,
            headers: <String, String>{'content-type': 'application/json'},
          );
        }
        if (request.method == 'PUT' || request.method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final ref = body['branch'] as String;
          final k = keyOf(path, ref);
          if (request.method == 'POST') {
            // Gitee v5：POST 只能新建文件
            if (shas.containsKey(k))
              return http.Response('{"message":"file exists"}', 400);
          } else {
            // Gitee v5：PUT 只能更新已存在文件，且必须带正确 sha
            if (!shas.containsKey(k))
              return http.Response('{"message":"请求参数有误"}', 400);
            if (body['sha'] == null)
              return http.Response('{"message":"sha is required"}', 422);
            if (body['sha'] != shas[k])
              return http.Response('{"message":"sha mismatch"}', 409);
          }
          store[k] = utf8.decode(base64Decode(body['content'] as String));
          shas[k] = 'sha${++shaCounter}';
          return http.Response(
            jsonEncode(<String, dynamic>{
              'content': <String, dynamic>{'sha': shas[k], 'path': path},
            }),
            201,
            headers: <String, String>{'content-type': 'application/json'},
          );
        }
        if (request.method == 'DELETE') {
          final ref = request.url.queryParameters['branch'] ?? '';
          final k = keyOf(path, ref);
          if (!shas.containsKey(k))
            return http.Response('{"message":"Not Found"}', 404);
          store.remove(k);
          shas.remove(k);
          return http.Response(
            jsonEncode(<String, dynamic>{
              'commit': <String, dynamic>{'sha': 'c'},
            }),
            200,
          );
        }
        return http.Response('{"message":"unexpected"}', 500);
      });

      GiteeClient makeClient() =>
          GiteeClient(owner: 'u', repo: 'r', token: 't', httpClient: mock);

      final adminSync = SyncService(
        client: makeClient(),
        keyBytes: key,
        mainBranch: 'master',
      );
      // 首次空库
      expect(await adminSync.pullMain(), null);
      final m0 = MainData.empty()
        ..list.add(
          RecordModel(
            id: 'rec1',
            name: '张三',
            event: '结婚',
            eventDate: '2026-12-20',
            moneyIn: 80000,
            moneyBack: 0,
            createTime: '2026-12-20T00:00:00',
            updateTime: '2026-12-20T00:00:00',
          ),
        );
      final sha1 = await adminSync.pushMain(m0);
      expect(sha1, isNotEmpty);
      // 仓库里是密文，不含明文姓名
      expect(store['data/main.json|master']!.contains('张三'), false);
      final pulled = await adminSync.pullMain();
      expect(pulled, isNotNull);
      expect(pulled!.data.version, m0.version);
      expect(pulled.data.list.first.name, '张三');
      expect(pulled.sha, sha1);

      // 成员提交待审
      final memberSync = SyncService(
        client: makeClient(),
        keyBytes: key,
        mainBranch: 'master',
      );
      final newRec = RecordModel(
        id: 'rec2',
        name: '李四',
        event: '寿宴',
        eventDate: '2026-12-22',
        moneyIn: 30000,
        moneyBack: 0,
        createTime: '2026-12-22T00:00:00',
        updateTime: '2026-12-22T00:00:00',
      );
      final apply = PendingApply(
        applyId: 'a1',
        submitUser: '妈妈',
        submitTime: '2026-12-25T10:00:00',
        changeType: 'create',
        baseVersion: 1,
        data: newRec,
      );
      final fileName = '20261225_100000_abcdef.json';
      final pSha = await memberSync.submitPending(apply, fileName);
      expect(pSha, isNotEmpty);
      expect(store['pending/$fileName|pending']!.contains('李四'), false);

      // 管理员列待审并合并
      final list = await adminSync.listPending();
      expect(list.items.length, 1);
      expect(list.skipped, 0);
      expect(list.items.first.apply.data.name, '李四');
      final merged = applyPending(pulled.data, list.items.first.apply);
      final sha2 = await adminSync.pushMain(merged, expectedSha: pulled.sha);
      expect(sha2 != sha1, true);
      await adminSync.deletePending(list.items.first, reason: 'approve');
      final list2 = await adminSync.listPending();
      expect(list2.items.isEmpty, true);
      final pulled2 = await adminSync.pullMain();
      expect(pulled2!.data.version, 2);
      expect(pulled2.data.list.length, 2);

      // 1.2.0 起：本机 sha 过期必须报冲突，禁止静默覆盖其他设备的新改动
      await expectLater(
        adminSync.pushMain(merged, expectedSha: pulled.sha),
        throwsA(isA<GiteeConflictException>()),
      );
      final pulled3 = await adminSync.pullMain();
      expect(pulled3!.data.version, 2);
      expect(pulled3.sha, sha2);
    });

    test('仓库已有文件但本机预期为空时抛冲突，不静默覆盖；带对 sha 才更新', () async {
      var remote = 'old-ciphertext';
      var remoteSha = 'blob-old';
      var putSawSha = '';
      final mock = MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'type': 'file',
              'name': 'main.json',
              'path': 'data/main.json',
              'sha': remoteSha,
              'content': base64Encode(utf8.encode(remote)),
            }),
            200,
            headers: <String, String>{'content-type': 'application/json'},
          );
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (request.method == 'POST') {
          // 真实 Gitee：文件已存在时 POST 返回 Blob SHA does not match
          return http.Response(
            '{"message":"Blob SHA does not match"}',
            400,
            headers: <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        if (request.method == 'PUT') {
          putSawSha = (body['sha'] ?? '').toString();
          if (putSawSha != remoteSha) {
            return http.Response(
              '{"message":"Blob SHA does not match"}',
              400,
              headers: <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          remote = utf8.decode(base64Decode(body['content'] as String));
          remoteSha = 'blob-new';
          return http.Response(
            jsonEncode(<String, dynamic>{
              'content': <String, dynamic>{
                'sha': remoteSha,
                'path': 'data/main.json',
              },
            }),
            200,
            headers: <String, String>{'content-type': 'application/json'},
          );
        }
        return http.Response('{"message":"unexpected"}', 500);
      });
      final client = GiteeClient(
        owner: 'u',
        repo: 'r',
        token: 't',
        httpClient: mock,
      );
      await expectLater(
        client.putFile(
          pathInRepo: 'data/main.json',
          contentText: 'new-ciphertext',
          message: 'update',
          branch: 'master',
          expectedSha: '',
        ),
        throwsA(isA<GiteeConflictException>()),
      );
      expect(remote, 'old-ciphertext');
      final newSha = await client.putFile(
        pathInRepo: 'data/main.json',
        contentText: 'new-ciphertext',
        message: 'update',
        branch: 'master',
        expectedSha: 'blob-old',
      );
      expect(putSawSha, 'blob-old');
      expect(newSha, 'blob-new');
      expect(remote, 'new-ciphertext');
    });

    test('错误 key 无法解密', () async {
      final key = CryptoService.randomBytes(32);
      final otherKey = CryptoService.randomBytes(32);
      final env = await CryptoService.encryptEnvelope(
        <String, dynamic>{'version': 1, 'list': <dynamic>[]},
        key,
        aad: 'main',
      );
      expect(
        () => CryptoService.decryptEnvelope(env, otherKey, expectedAad: 'main'),
        throwsFormatException,
      );
    });
  });

  group('朗读文案与拍照识别解析', () {
    test('朗读金额口语', () {
      expect(speakYuan(50000), '500 元');
      expect(speakYuan(50050), '500 元 5 角');
      expect(speakYuan(50005), '500 元 5 分');
      expect(speakDueText('张三', 50000), '张三，还差对方 500 元');
      expect(speakDoneText('张三', 80000, 80000), '张三，他给我 800 元，我给他 800 元');
      expect(speakGiftText('张三', 30000), '张三，还欠我 300 元');
      expect(speakGiftText('', 50000), '这位亲友，还欠我 500 元');
    });

    test('识别文本解析姓名金额日期事由', () {
      final s = parseOcrText('张三\n礼金金额：800元\n2026年12月25日\n结婚');
      expect(s.name, '张三');
      expect(s.moneyCents, 80000);
      expect(s.date, '2026-12-25');
      expect(s.event, '结婚');
    });

    test('识别文本只有金额和事由也能解析', () {
      final s = parseOcrText('收礼 1200.5\n乔迁之喜');
      expect(s.moneyCents, 120050);
      expect(s.event, '乔迁');
    });
  });

  group('本机配置：分页与兼容旧版', () {
    test('旧版配置没有分页字段时默认开启、每页 20 人', () {
      final cfg = AppConfig.fromJson(<String, dynamic>{
        'role': 'admin',
        'nickname': '我',
        'owner': 'o',
        'repo': 'r',
        'viewHash': '',
      });
      expect(cfg.listPaging, isTrue);
      expect(cfg.pageSize, 20);
    });

    test('分页设置 JSON 往返', () {
      final cfg = AppConfig(
        role: AppRole.member,
        nickname: '家人',
        owner: 'o',
        repo: 'r',
        viewHash: '',
        listPaging: false,
        pageSize: 50,
      );
      final back = AppConfig.fromJson(cfg.toJson());
      expect(back.listPaging, isFalse);
      expect(back.pageSize, 50);
    });
  });

  group('v1.1.0 新功能：提醒/凭证/历史/批量导入/导出/更新', () {
    RecordModel base({String id = '1', String name = '张三'}) => RecordModel(
      id: id,
      name: name,
      event: '结婚',
      eventDate: '2026-01-01',
      moneyIn: 80000,
      moneyBack: 0,
      backDate: '',
      remark: '',
      createTime: '2026-01-01T10:00:00',
      updateTime: '2026-01-01T10:00:00',
    );

    test('提醒日期、凭证、历史、自定义更新源 JSON 往返与旧版兼容', () {
      final r = base().copyWith(
        remindDate: '2027-01-10',
        photo: 'YWJj',
        history: <RecordChange>[
          RecordChange(
            time: '2026-01-02T10:00:00',
            user: '管理员',
            action: '修改',
            detail: '金额从“¥800.00”改为“¥900.00”',
          ),
        ],
      );
      final back = RecordModel.fromJson(r.toJson());
      expect(back.remindDate, '2027-01-10');
      expect(back.photo, 'YWJj');
      expect(back.history.single.detail, contains('900'));
      final old = RecordModel.fromJson(<String, dynamic>{
        'id': 'x',
        'name': '旧记录',
        'moneyIn': 100,
      });
      expect(old.remindDate, '');
      expect(old.photo, '');
      expect(old.history, isEmpty);
      final cfg = AppConfig.fromJson(<String, dynamic>{
        'role': 'admin',
        'nickname': '我',
        'owner': 'o',
        'repo': 'r',
        'updateUrl': 'https://example.com/latest.json',
      });
      expect(cfg.updateUrl, 'https://example.com/latest.json');
    });

    test('批量导入：带表头 CSV、无表头格式、错误行', () {
      final rows = parseBulkImport(
        '姓名,事由,他给我,我给他,日期,备注\n'
        '张三,结婚,800,0,2025/10/1,随礼\n'
        '李四,满月,200,100,2025年11月3日,补记\n'
        '王五,乔迁,abc,0,2025-12-01,错金额\n'
        ',,100,0,2025-12-01,缺姓名\n',
      );
      expect(rows.length, 4);
      expect(rows.where((e) => e.record != null).length, 2);
      final a = rows[0].record!;
      expect(a.name, '张三');
      expect(a.event, '结婚');
      expect(a.moneyIn, 80000);
      expect(a.moneyBack, 0);
      expect(a.eventDate, '2025-10-01');
      expect(a.remark, '随礼');
      final b = rows[1].record!;
      expect(b.moneyIn, 20000);
      expect(b.moneyBack, 10000);
      expect(b.eventDate, '2025-11-03');
      expect(rows[2].error, isNotNull);
      expect(rows[3].error, isNotNull);
      final c = parseBulkImport('赵六,寿宴,1000,2026-01-02').single.record!;
      expect(c.eventDate, '2026-01-02');
      expect(c.event, '寿宴');
      expect(c.moneyIn, 100000);
      expect(c.remark, '');
    });

    test('无表头简单格式：姓名,金额 默认记为接收', () {
      final rows = parseBulkImport('张三,500\n李四，200\n');
      expect(rows.length, 2);
      expect(rows[0].record!.moneyIn, 50000);
      expect(rows[0].record!.event, '接收');
      expect(rows[1].record!.name, '李四');
      expect(rows[1].record!.moneyIn, 20000);
    });

    test('按人汇总与修改历史描述', () {
      final list = <RecordModel>[
        base(id: '1', name: '张三'),
        base(id: '2', name: '张三').copyWith(moneyIn: 20000, event: '满月'),
        base(id: '3', name: ' 李四 ').copyWith(moneyIn: 50000, moneyBack: 60000),
        base(id: '4', name: '张三').copyWith(isDeleted: true),
      ];
      final people = computePeople(list);
      expect(people.length, 2);
      final zhang = people.firstWhere((e) => e.name == '张三');
      expect(zhang.totalIn, 100000);
      expect(zhang.count, 2);
      expect(zhang.balance, 100000);
      final old = base();
      final draft = old.copyWith(
        moneyIn: 90000,
        remindDate: '2027-01-10',
        photo: 'YWJj',
      );
      final desc = describeRecordEdit(old, draft);
      expect(desc, contains('金额'.isEmpty ? '' : '他给我'));
      expect(desc, contains('¥900.00'));
      expect(desc, isNot(contains('提醒日期')));
      expect(desc, contains('凭证'));
    });

    test('导出 CSV 带 BOM、正确转义，汇总文字含待回礼', () {
      final list = <RecordModel>[
        base().copyWith(name: '张,三', remark: '说"好"的'),
        base(
          id: '2',
          name: '李四',
        ).copyWith(moneyIn: 50000, moneyBack: 50000, backDate: '2026-02-01'),
      ];
      final csv = buildRecordsCsv(list);
      expect(csv.startsWith('\uFEFF'), isTrue);
      expect(csv, contains('"张,三"'));
      expect(csv, contains('"说""好""的"'));
      // 李四是已回礼，不应出现在待回礼明细里
      final text = buildSummaryText(list);
      expect(text, contains('待回礼：¥800.00'));
      expect(text, contains('· 张,三'));
      expect(text, isNot(contains('· 李四')));
    });

    test('版本比较', () {
      expect(compareVersions('1.1.0', '1.0.6'), greaterThan(0));
      expect(compareVersions('v1.1.0', '1.1.0'), 0);
      expect(compareVersions('1.0.10', '1.0.9'), greaterThan(0));
      expect(compareVersions('1.0.9', '1.1.0'), lessThan(0));
    });
  });
}


void _v120Tests() {
  group('v1.2.0：分类/提醒/备份/Excel/语音', () {
    RecordModel rec(String id, int i, int b) => RecordModel(
      id: id,
      name: '张$id',
      event: '结婚',
      eventDate: '2026-12-20',
      moneyIn: i,
      moneyBack: b,
      createTime: '2026-12-20T00:00:00',
      updateTime: '2026-12-20T00:00:00',
    );

    test('三分类与统计口径', () {
      final d = rec('d', 80000, 30000);
      final r = rec('r', 80000, 80000);
      final g = rec('g', 50000, 80000);
      final pure = rec('p', 0, 30000);
      expect(d.isDue, true);
      expect(r.isReturned, true);
      expect(g.isGiftGiven, true);
      expect(pure.isGiftGiven, true);
      final s = computeStats(<RecordModel>[d, r, g, pure]);
      expect(s.dueCount, 1);
      expect(s.doneCount, 1);
      expect(s.giftCount, 2);
      expect(s.totalOver, 30000 + 30000);
    });

    test('旧提醒日期迁移成独立提醒且不重复', () {
      final m = MainData.empty()
        ..list.add(rec('a', 10000, 0).copyWith(remindDate: '2027-01-10'))
        ..list.add(rec('b', 10000, 0));
      final (m2, changed) = migrateLegacyReminders(m);
      expect(changed, true);
      expect(m2.reminders.length, 1);
      expect(m2.reminders.first.title, contains('张a'));
      expect(m2.reminders.first.date, '2027-01-10');
      final (m3, changed2) = migrateLegacyReminders(m2);
      expect(changed2, false);
      expect(m3.reminders.length, 1);
    });

    test('完整备份生成、解析和预览', () {
      final m = MainData(
        version: 7,
        updatedAt: '2026-12-26T12:00:00',
        list: <RecordModel>[
          rec('a', 10000, 0),
          rec('b', 10000, 0).copyWith(isDeleted: true),
        ],
        reminders: <ReminderItem>[
          ReminderItem(
            id: 'r1',
            title: '去江北参加婚礼',
            date: '2027-01-01',
            createTime: '2026-12-26T00:00:00',
            updateTime: '2026-12-26T00:00:00',
          ),
        ],
      );
      final text = buildBackupJson(m);
      final info = parseBackupJson(text);
      expect(info.activeCount, 1);
      expect(info.deletedCount, 1);
      expect(info.reminderCount, 1);
      expect(info.data.list.length, 2);
      expect(info.data.reminders.single.title, '去江北参加婚礼');
      expect(() => parseBackupJson('{"foo":1}'), throwsFormatException);
      expect(() => parseBackupJson('not json'), throwsFormatException);
    });

    test('Excel xlsx 包含 4 个分类工作表和中文内容', () {
      final m = MainData.empty()
        ..list.add(rec('a', 80000, 0))
        ..list.add(rec('b', 80000, 80000))
        ..list.add(rec('c', 50000, 80000));
      final bytes = buildRecordsXlsx(m);
      expect(bytes.length > 1000, true);
      final decoded = ZipDecoder().decodeBytes(bytes);
      final names = decoded.files.map((f) => f.name).toList();
      expect(names.contains('[Content_Types].xml'), true);
      expect(names.contains('xl/workbook.xml'), true);
      expect(names.contains('xl/worksheets/sheet4.xml'), true);
      final wb = utf8.decode(
        decoded.files.firstWhere((f) => f.name == 'xl/workbook.xml').content as List<int>,
      );
      expect(wb.contains('待回礼'), true);
      expect(wb.contains('已回礼'), true);
      expect(wb.contains('已送礼'), true);
      expect(wb.contains('全部'), true);
    });

    test('语音设置 JSON 默认值与范围限制', () {
      final old = AppConfig.fromJson(<String, dynamic>{
        'role': 'admin',
        'nickname': '我',
        'owner': 'o',
        'repo': 'r',
      });
      expect(old.speechRate, 1.0);
      expect(old.speechPitch, 1.0);
      old.speechRate = 9.0;
      final rate = AppConfig.fromJson(old.toJson()).speechRate;
      expect(rate, closeTo(1.4, 0.01));
      final cfg = AppConfig.fromJson(<String, dynamic>{
        'role': 'admin',
        'nickname': '我',
        'owner': 'o',
        'repo': 'r',
        'speechRate': 1.25,
        'speechPitch': 0.9,
      });
      expect(cfg.speechRate, closeTo(1.25, 0.001));
      expect(cfg.speechPitch, closeTo(0.9, 0.001));
    });

    test('待上传计数 JSON 兼容', () {
      final c = MainCache(
        data: MainData.empty(),
        sha: 's',
        fetchedAt: '',
        dirty: true,
        dirtyCount: 3,
      );
      expect(MainCache.fromJson(c.toJson()).dirtyCount, 3);
      final old = MainCache.fromJson(<String, dynamic>{
        'data': MainData.empty().toJson(),
        'sha': 's',
        'fetchedAt': '',
        'dirty': true,
      });
      expect(old.dirtyCount, 1);
      expect(old.dirty, true);
    });
  });
}
