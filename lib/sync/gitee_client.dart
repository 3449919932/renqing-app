import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class GiteeApiException implements Exception {
  final int? statusCode;
  final String message;

  GiteeApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class GiteeConflictException extends GiteeApiException {
  GiteeConflictException(String message) : super(message, statusCode: 409);
}

class GiteeFile {
  final String name;
  final String path;
  final String sha;
  final String content; // 原始 base64 文本（列表结果为空）

  GiteeFile({
    required this.name,
    required this.path,
    required this.sha,
    this.content = '',
  });

  factory GiteeFile.fromJson(Map<String, dynamic> j) => GiteeFile(
    name: (j['name'] ?? '').toString(),
    path: (j['path'] ?? '').toString(),
    sha: (j['sha'] ?? '').toString(),
    content: (j['content'] ?? '').toString(),
  );

  /// 解码文件内容为 UTF-8 文本。
  String decodedText() {
    final clean = content.replaceAll(RegExp(r'\s+'), '');
    return utf8.decode(base64Decode(clean));
  }
}

/// 仓库成员（用于管理员在 App 内切换编辑者/只读）。
class GiteeMember {
  final String login;
  final String name;
  final String avatarUrl;
  final bool canPull;
  final bool canPush;
  final bool canAdmin;

  const GiteeMember({
    required this.login,
    this.name = '',
    this.avatarUrl = '',
    this.canPull = true,
    this.canPush = false,
    this.canAdmin = false,
  });

  String get permission => canAdmin ? 'admin' : (canPush ? 'push' : 'pull');

  String get permissionLabel {
    if (canAdmin) return '管理员';
    if (canPush) return '编辑者';
    return '只读';
  }

  factory GiteeMember.fromJson(Map<String, dynamic> j) {
    final perms = j['permissions'];
    bool flag(String key) {
      if (perms is Map && perms[key] is bool) return perms[key] == true;
      return false;
    }

    final permStr = (j['permission'] ?? '').toString();
    final canAdmin = flag('admin') || permStr == 'admin';
    final canPush = flag('push') || canAdmin || permStr == 'push';
    final canPull = flag('pull') || canPush || permStr == 'pull';
    return GiteeMember(
      login: (j['login'] ?? '').toString(),
      name: (j['name'] ?? '').toString(),
      avatarUrl: (j['avatar_url'] ?? '').toString(),
      canPull: canPull,
      canPush: canPush,
      canAdmin: canAdmin,
    );
  }
}

/// Release 附件（家庭相册里的照片/视频）。
class GiteeAttachment {
  final int id;
  final String name;
  final int size;
  final String uploaderLogin;
  final String browserDownloadUrl;

  const GiteeAttachment({
    required this.id,
    required this.name,
    required this.size,
    this.uploaderLogin = '',
    this.browserDownloadUrl = '',
  });

  factory GiteeAttachment.fromJson(Map<String, dynamic> j) {
    final uploader = j['uploader'];
    return GiteeAttachment(
      id: (j['id'] is num)
          ? (j['id'] as num).toInt()
          : int.tryParse('${j['id']}') ?? 0,
      name: (j['name'] ?? '').toString(),
      size: (j['size'] is num)
          ? (j['size'] as num).toInt()
          : int.tryParse('${j['size']}') ?? 0,
      uploaderLogin: uploader is Map
          ? (uploader['login'] ?? '').toString()
          : '',
      browserDownloadUrl: (j['browser_download_url'] ?? '').toString(),
    );
  }
}

class GiteeReleaseInfo {
  final int id;
  final String tagName;

  const GiteeReleaseInfo({required this.id, required this.tagName});

  factory GiteeReleaseInfo.fromJson(Map<String, dynamic> j) =>
      GiteeReleaseInfo(
        id: (j['id'] is num)
            ? (j['id'] as num).toInt()
            : int.tryParse('${j['id']}') ?? 0,
        tagName: (j['tag_name'] ?? '').toString(),
      );
}

/// Gitee OpenAPI v5：仓库文件读写（Contents API）。
/// 密钥不写死在代码里：owner/repo/token 由首次配置向导填写，存在本机。
class GiteeClient {
  final String owner;
  final String repo;
  final String token;
  final http.Client _http;
  static const String host = 'gitee.com';
  static const Duration _timeout = Duration(seconds: 25);

  GiteeClient({
    required this.owner,
    required this.repo,
    required this.token,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  void close() => _http.close();

  Uri _contentsUri(String pathInRepo, Map<String, String> query) {
    final encodedPath = pathInRepo
        .split('/')
        .where((e) => e.isNotEmpty)
        .map(Uri.encodeComponent)
        .join('/');
    return Uri.https(
      host,
      '/api/v5/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/contents/$encodedPath',
      <String, String>{...query, 'access_token': token},
    );
  }

  Never _fail(int status, String body, {String? hint}) {
    String serverMsg = '';
    try {
      final obj = jsonDecode(body);
      if (obj is Map) {
        serverMsg = (obj['message'] ?? obj['error'] ?? '').toString();
      }
    } catch (_) {
      serverMsg = body.length > 200 ? body.substring(0, 200) : body;
    }
    String msg;
    switch (status) {
      case 400:
        msg = '请求参数有误${serverMsg.isEmpty ? '' : '：$serverMsg'}';
        break;
      case 401:
        msg = 'Gitee 令牌无效或已过期（401）';
        break;
      case 403:
        msg = '没有操作权限（403）${serverMsg.isEmpty ? '' : '：$serverMsg'}';
        break;
      case 404:
        msg = '仓库或分支/文件不存在（404）${serverMsg.isEmpty ? '' : '：$serverMsg'}';
        break;
      case 409:
      case 422:
        msg = '文件冲突或参数不被接受（$status）${serverMsg.isEmpty ? '' : '：$serverMsg'}';
        break;
      case 429:
        msg = '请求太频繁，请稍后再试（429）';
        break;
      default:
        if (status >= 500) {
          msg = 'Gitee 服务暂时不可用（$status），请稍后再试';
        } else {
          msg = 'Gitee 请求失败（$status）${serverMsg.isEmpty ? '' : '：$serverMsg'}';
        }
    }
    if (hint != null && hint.isNotEmpty) msg = '$msg\n$hint';
    throw GiteeApiException(msg, statusCode: status);
  }

  Future<dynamic> _send(Future<http.Response> Function() run) async {
    try {
      final resp = await run().timeout(_timeout);
      return resp;
    } on TimeoutException {
      throw GiteeApiException('网络超时：连不上 gitee.com，请检查网络后重试');
    } on SocketException catch (e) {
      throw GiteeApiException('网络连接失败：${e.message}');
    } on HandshakeException {
      throw GiteeApiException('HTTPS 握手失败，请检查系统时间或网络');
    } on http.ClientException catch (e) {
      throw GiteeApiException('网络请求失败：${e.message}');
    }
  }

  /// 获取仓库基本信息（用于读取默认分支名 default_branch）。
  Future<Map<String, dynamic>> getRepoInfo() async {
    final uri = Uri.https(
      host,
      '/api/v5/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}',
      <String, String>{'access_token': token},
    );
    final resp = await _send(() => _http.get(uri));
    if (resp.statusCode != 200) {
      _fail(
        resp.statusCode,
        utf8.decode(resp.bodyBytes, allowMalformed: true),
        hint: '请检查仓库地址 $owner/$repo 是否填写正确、Gitee 令牌是否有效',
      );
    }
    final obj = jsonDecode(utf8.decode(resp.bodyBytes));
    if (obj is! Map) throw GiteeApiException('Gitee 返回格式异常');
    return obj.cast<String, dynamic>();
  }

  /// 当前令牌对应的 Gitee 账号名。
  Future<String> getCurrentLogin() async {
    final uri = Uri.https(host, '/api/v5/user', <String, String>{
      'access_token': token,
    });
    final resp = await _send(() => _http.get(uri));
    if (resp.statusCode != 200) {
      _fail(
        resp.statusCode,
        utf8.decode(resp.bodyBytes, allowMalformed: true),
        hint: '请检查 Gitee 私人令牌是否有效',
      );
    }
    final obj = jsonDecode(utf8.decode(resp.bodyBytes));
    if (obj is! Map) throw GiteeApiException('Gitee 返回格式异常');
    return (obj['login'] ?? '').toString();
  }

  /// 用令牌自动识别本机身份，不需要用户自己选：
  /// 仓库拥有者/管理员 → admin；能推送 → member；只能读取 → viewer。
  Future<String> detectRoleKey() async {
    final login = await getCurrentLogin();
    if (login.isNotEmpty && login.toLowerCase() == owner.toLowerCase())
      return 'admin';
    final info = await getRepoInfo();
    final perm = info['permission'];
    if (perm is Map) {
      if (perm['admin'] == true) return 'admin';
      if (perm['push'] == true) return 'member';
      return 'viewer';
    }
    return 'viewer';
  }

  /// 获取单个文件；文件不存在（404）返回 null；仓库/分支不存在也会走 404。
  Future<GiteeFile?> getFile(String pathInRepo, {required String ref}) async {
    final uri = _contentsUri(pathInRepo, <String, String>{'ref': ref});
    final resp = await _send(() => _http.get(uri));
    if (resp.statusCode == 404) return null;
    if (resp.statusCode != 200)
      _fail(resp.statusCode, utf8.decode(resp.bodyBytes, allowMalformed: true));
    final obj = jsonDecode(utf8.decode(resp.bodyBytes));
    if (obj is List) {
      // 返回了目录列表而不是文件
      return null;
    }
    if (obj is! Map) throw GiteeApiException('Gitee 返回格式异常');
    final map = obj.cast<String, dynamic>();
    if ((map['type'] ?? 'file') != 'file') return null;
    return GiteeFile.fromJson(map);
  }

  /// 列出目录下所有 .json 文件；目录/分支不存在（404）返回空列表。
  Future<List<GiteeFile>> listDir(
    String pathInRepo, {
    required String ref,
  }) async {
    final uri = _contentsUri(pathInRepo, <String, String>{'ref': ref});
    final resp = await _send(() => _http.get(uri));
    if (resp.statusCode == 404) return <GiteeFile>[];
    if (resp.statusCode != 200)
      _fail(resp.statusCode, utf8.decode(resp.bodyBytes, allowMalformed: true));
    final obj = jsonDecode(utf8.decode(resp.bodyBytes));
    if (obj is! List) return <GiteeFile>[];
    final out = <GiteeFile>[];
    for (final item in obj) {
      if (item is! Map) continue;
      final f = GiteeFile.fromJson(item.cast<String, dynamic>());
      if (f.name.endsWith('.json')) out.add(f);
    }
    out.sort((a, b) => a.name.compareTo(b.name));
    return out;
  }

  /// 写入文件（自动新建或更新），返回新文件 sha。
  /// 关键：每次写入前都先向 Gitee 读取最新 sha，不再信任本地缓存的旧 sha；
  /// 遇到 Blob SHA / 冲突错误时重新取一次 sha 再重试一次。
  /// [expectedSha] 不为 null 时启用冲突保护：
  /// 传入空串表示“预期远端还没有这个文件”；非空表示“预期远端 sha 必须一致”。
  /// 远端不一致时抛 [GiteeConflictException]，不会覆盖别人的修改。
  /// 传 null（如提交新待审文件）保持原有的自动对齐最新 sha 行为。
  Future<String> putFile({
    required String pathInRepo,
    required String contentText,
    required String message,
    required String branch,
    String? sha,
    String? expectedSha,
    String? committerName,
    String? committerEmail,
  }) async {
    final uri = _contentsUri(pathInRepo, const <String, String>{});
    final headers = const <String, String>{
      'Content-Type': 'application/json; charset=utf-8',
    };
    final baseBody = <String, dynamic>{
      'content': base64Encode(utf8.encode(contentText)),
      'message': message,
      'branch': branch,
    };

    if (expectedSha != null) {
      GiteeFile? existing;
      try {
        existing = await getFile(pathInRepo, ref: branch);
      } catch (_) {
        existing = null;
      }
      final currentSha = existing?.sha ?? '';
      if (currentSha != expectedSha) {
        throw GiteeConflictException(
          '云端账本已被其他设备更新，需要先处理冲突，不能直接覆盖',
        );
      }
      http.Response resp;
      if (currentSha.isNotEmpty) {
        final body = Map<String, dynamic>.from(baseBody)..['sha'] = currentSha;
        resp = await _send(
          () => _http.put(uri, headers: headers, body: jsonEncode(body)),
        );
      } else {
        resp = await _send(
          () => _http.post(uri, headers: headers, body: jsonEncode(baseBody)),
        );
        if (resp.statusCode == 400 && branch.isNotEmpty) {
          final retryBody = Map<String, dynamic>.from(baseBody)
            ..remove('branch');
          resp = await _send(
            () =>
                _http.post(uri, headers: headers, body: jsonEncode(retryBody)),
          );
        }
      }
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        return _extractSha(resp, pathInRepo, branch);
      }
      if (resp.statusCode == 409 || resp.statusCode == 422) {
        throw GiteeConflictException(
          '云端账本已被其他设备更新，需要先处理冲突，不能直接覆盖',
        );
      }
      _fail(
        resp.statusCode,
        utf8.decode(resp.bodyBytes, allowMalformed: true),
        hint: '写入 $pathInRepo（分支 $branch）失败',
      );
    }

    Future<http.Response> sendWithLatestSha({int attempt = 0}) async {
      GiteeFile? existing;
      try {
        existing = await getFile(pathInRepo, ref: branch);
      } catch (_) {
        existing = null;
      }
      final currentSha = existing?.sha ?? '';
      http.Response resp;
      if (currentSha.isNotEmpty) {
        final body = Map<String, dynamic>.from(baseBody)..['sha'] = currentSha;
        resp = await _send(
          () => _http.put(uri, headers: headers, body: jsonEncode(body)),
        );
      } else {
        resp = await _send(
          () => _http.post(uri, headers: headers, body: jsonEncode(baseBody)),
        );
        // 空仓库可能还没生成分支：去掉 branch 再试一次（Gitee 落到默认分支）
        if (resp.statusCode == 400 && branch.isNotEmpty) {
          final retryBody = Map<String, dynamic>.from(baseBody)
            ..remove('branch');
          resp = await _send(
            () =>
                _http.post(uri, headers: headers, body: jsonEncode(retryBody)),
          );
        }
      }
      final ok = resp.statusCode == 200 || resp.statusCode == 201;
      if (!ok && attempt == 0) {
        // 文件可能刚被创建/更新导致 sha 变化：重新读取最新 sha 再试一次
        return sendWithLatestSha(attempt: 1);
      }
      return resp;
    }

    final resp = await sendWithLatestSha();
    if (resp.statusCode != 200 && resp.statusCode != 201) {
      _fail(
        resp.statusCode,
        utf8.decode(resp.bodyBytes, allowMalformed: true),
        hint: '写入 $pathInRepo（分支 $branch）失败',
      );
    }
    return _extractSha(resp, pathInRepo, branch);
  }

  Future<String> _extractSha(
    http.Response resp,
    String pathInRepo,
    String branch,
  ) async {
    try {
      final obj = jsonDecode(utf8.decode(resp.bodyBytes));
      if (obj is Map) {
        final c = obj['content'];
        if (c is Map && (c['sha'] ?? '').toString().isNotEmpty) {
          return c['sha'].toString();
        }
      }
    } catch (_) {}
    final again = await getFile(pathInRepo, ref: branch);
    if (again == null || again.sha.isEmpty) {
      throw GiteeApiException('文件已写入但读取不到新的 sha，请稍后刷新');
    }
    return again.sha;
  }

  /// 删除文件。
  Future<void> deleteFile({
    required String pathInRepo,
    required String sha,
    required String message,
    required String branch,
  }) async {
    // 删除前也先取最新 sha，避免列表缓存过期导致 Blob SHA 不匹配
    String deleteSha = sha;
    try {
      final existing = await getFile(pathInRepo, ref: branch);
      if (existing != null && existing.sha.isNotEmpty) deleteSha = existing.sha;
    } catch (_) {}
    final encodedPath = pathInRepo
        .split('/')
        .where((e) => e.isNotEmpty)
        .map(Uri.encodeComponent)
        .join('/');
    final uri = Uri.https(
      host,
      '/api/v5/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/contents/$encodedPath',
      <String, String>{
        'access_token': token,
        'sha': deleteSha,
        'message': message,
        'branch': branch,
      },
    );
    final resp = await _send(() => _http.delete(uri));
    if (resp.statusCode != 200 && resp.statusCode != 204) {
      _fail(resp.statusCode, utf8.decode(resp.bodyBytes, allowMalformed: true));
    }
  }

  /// 创建分支（若已存在则忽略）。Gitee v5：refs=来源分支，branch_name=新分支名。
  Future<bool> createBranch({
    required String newBranch,
    required String fromBranch,
  }) async {
    final uri = Uri.https(
      host,
      '/api/v5/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/branches',
      const <String, String>{},
    );
    final resp = await _send(
      () => _http.post(
        uri,
        headers: const <String, String>{
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonEncode(<String, dynamic>{
          'access_token': token,
          'refs': fromBranch,
          'branch_name': newBranch,
        }),
      ),
    );
    if (resp.statusCode == 200 || resp.statusCode == 201) return true;
    if (resp.statusCode == 400 ||
        resp.statusCode == 422 ||
        resp.statusCode == 409) {
      // 可能已存在；具体由后续写文件时再判断
      final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
      if (text.contains('already exists') ||
          text.contains('已存在') ||
          text.contains('branch_name')) {
        return false;
      }
    }
    if (resp.statusCode == 404) {
      throw GiteeApiException(
        '创建 pending 分支失败：仓库或来源分支 main 不存在（404）',
        statusCode: 404,
      );
    }
    _fail(resp.statusCode, utf8.decode(resp.bodyBytes, allowMalformed: true));
  }

  // ---------- 仓库成员（管理员在 App 内切换编辑者/只读） ----------

  Future<List<GiteeMember>> listCollaborators() async {
    final uri = Uri.https(
      host,
      '/api/v5/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/collaborators',
      <String, String>{'access_token': token, 'per_page': '100'},
    );
    final resp = await _send(() => _http.get(uri));
    if (resp.statusCode != 200) {
      _fail(
        resp.statusCode,
        utf8.decode(resp.bodyBytes, allowMalformed: true),
        hint: '读取仓库成员失败：请确认当前账号是仓库管理员',
      );
    }
    final obj = jsonDecode(utf8.decode(resp.bodyBytes));
    final out = <GiteeMember>[];
    if (obj is List) {
      for (final item in obj) {
        if (item is Map) {
          final m = GiteeMember.fromJson(item.cast<String, dynamic>());
          if (m.login.isNotEmpty) out.add(m);
        }
      }
    }
    out.sort((a, b) {
      if (a.canAdmin != b.canAdmin) return a.canAdmin ? -1 : 1;
      return a.login.toLowerCase().compareTo(b.login.toLowerCase());
    });
    return out;
  }

  /// permission: pull（只读）或 push（编辑者）。
  Future<GiteeMember> updateCollaboratorPermission(
    String username,
    String permission,
  ) async {
    final uri = Uri.https(
      host,
      '/api/v5/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/collaborators/${Uri.encodeComponent(username)}',
      <String, String>{
        'access_token': token,
        'permission': permission,
      },
    );
    final resp = await _send(
      () => _http.put(
        uri,
        headers: const <String, String>{
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonEncode(<String, dynamic>{'permission': permission}),
      ),
    );
    if (resp.statusCode != 200 && resp.statusCode != 201) {
      _fail(
        resp.statusCode,
        utf8.decode(resp.bodyBytes, allowMalformed: true),
        hint: '修改成员权限失败：请确认当前账号是仓库管理员，且对方已是仓库成员',
      );
    }
    try {
      final obj = jsonDecode(utf8.decode(resp.bodyBytes));
      if (obj is Map) return GiteeMember.fromJson(obj.cast<String, dynamic>());
    } catch (_) {}
    return GiteeMember(
      login: username,
      canPush: permission == 'push',
      canAdmin: permission == 'admin',
    );
  }

  // ---------- Release 附件（家庭相册） ----------

  Future<GiteeReleaseInfo?> getReleaseByTag(String tag) async {
    final uri = Uri.https(
      host,
      '/api/v5/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/releases/tags/${Uri.encodeComponent(tag)}',
      <String, String>{'access_token': token},
    );
    final resp = await _send(() => _http.get(uri));
    if (resp.statusCode == 404) return null;
    if (resp.statusCode != 200) {
      _fail(resp.statusCode, utf8.decode(resp.bodyBytes, allowMalformed: true));
    }
    final text = utf8.decode(resp.bodyBytes, allowMalformed: true).trim();
    if (text.isEmpty || text == 'null') return null;
    final obj = jsonDecode(text);
    if (obj == null) return null;
    if (obj is! Map) throw GiteeApiException('Gitee Release 返回格式异常');
    return GiteeReleaseInfo.fromJson(obj.cast<String, dynamic>());
  }

  Future<GiteeReleaseInfo> createRelease({
    required String tag,
    required String name,
    required String body,
    required String branch,
  }) async {
    final uri = Uri.https(
      host,
      '/api/v5/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/releases',
      <String, String>{'access_token': token},
    );
    final resp = await _send(
      () => _http.post(
        uri,
        headers: const <String, String>{
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonEncode(<String, dynamic>{
          'tag_name': tag,
          'name': name,
          'body': body,
          'prerelease': true,
          'target_commitish': branch,
        }),
      ),
    );
    if (resp.statusCode == 200 || resp.statusCode == 201) {
      final obj = jsonDecode(utf8.decode(resp.bodyBytes));
      if (obj is Map) {
        return GiteeReleaseInfo.fromJson(obj.cast<String, dynamic>());
      }
    }
    // 可能并发创建或 tag 已存在：再按 tag 查一次。
    final existing = await getReleaseByTag(tag);
    if (existing != null) return existing;
    _fail(
      resp.statusCode,
      utf8.decode(resp.bodyBytes, allowMalformed: true),
      hint: '创建相册 Release 失败',
    );
  }

  Future<List<GiteeAttachment>> listReleaseAttachments(int releaseId) async {
    final out = <GiteeAttachment>[];
    for (var page = 1; page <= 20; page++) {
      final uri = Uri.https(
        host,
        '/api/v5/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/releases/$releaseId/attach_files',
        <String, String>{
          'access_token': token,
          'per_page': '100',
          'page': '$page',
        },
      );
      final resp = await _send(() => _http.get(uri));
      if (resp.statusCode == 404) return out;
      if (resp.statusCode != 200) {
        _fail(
          resp.statusCode,
          utf8.decode(resp.bodyBytes, allowMalformed: true),
          hint: '读取相册附件失败',
        );
      }
      final obj = jsonDecode(utf8.decode(resp.bodyBytes));
      if (obj is! List || obj.isEmpty) break;
      for (final item in obj) {
        if (item is Map) {
          out.add(GiteeAttachment.fromJson(item.cast<String, dynamic>()));
        }
      }
      if (obj.length < 100) break;
    }
    return out;
  }

  Future<GiteeAttachment> uploadReleaseAttachment(
    int releaseId,
    String fileName,
    Uint8List bytes,
  ) async {
    final uri = Uri.https(
      host,
      '/api/v5/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/releases/$releaseId/attach_files',
      const <String, String>{},
    );
    try {
      final req = http.MultipartRequest('POST', uri)
        ..fields['access_token'] = token
        ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: fileName));
      final streamed = await _http.send(req).timeout(const Duration(seconds: 180));
      final resp = await http.Response.fromStream(streamed);
      if (resp.statusCode != 200 && resp.statusCode != 201) {
        _fail(
          resp.statusCode,
          utf8.decode(resp.bodyBytes, allowMalformed: true),
          hint: '上传相册附件失败',
        );
      }
      final obj = jsonDecode(utf8.decode(resp.bodyBytes));
      if (obj is Map) {
        final att = GiteeAttachment.fromJson(obj.cast<String, dynamic>());
        if (att.id > 0 && att.name.isNotEmpty) return att;
      }
      throw GiteeApiException('上传成功但返回的附件信息不完整');
    } on TimeoutException {
      throw GiteeApiException('上传超时，请检查网络后重试');
    } on SocketException catch (e) {
      throw GiteeApiException('网络连接失败：${e.message}');
    } on http.ClientException catch (e) {
      throw GiteeApiException('网络请求失败：${e.message}');
    }
  }

  Future<Uint8List> downloadReleaseAttachment(
    int releaseId,
    int attachmentId,
  ) async {
    final uri = Uri.https(
      host,
      '/api/v5/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/releases/$releaseId/attach_files/$attachmentId/download',
      <String, String>{'access_token': token},
    );
    try {
      final resp = await _http
          .get(uri)
          .timeout(const Duration(seconds: 180));
      if (resp.statusCode != 200) {
        _fail(
          resp.statusCode,
          utf8.decode(resp.bodyBytes, allowMalformed: true),
          hint: '下载相册文件失败',
        );
      }
      return resp.bodyBytes;
    } on TimeoutException {
      throw GiteeApiException('下载超时，请检查网络后重试');
    } on SocketException catch (e) {
      throw GiteeApiException('网络连接失败：${e.message}');
    } on http.ClientException catch (e) {
      throw GiteeApiException('网络请求失败：${e.message}');
    }
  }

  Future<void> deleteReleaseAttachment(
    int releaseId,
    int attachmentId,
  ) async {
    final uri = Uri.https(
      host,
      '/api/v5/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/releases/$releaseId/attach_files/$attachmentId',
      <String, String>{'access_token': token},
    );
    final resp = await _send(() => _http.delete(uri));
    if (resp.statusCode != 200 && resp.statusCode != 204) {
      _fail(
        resp.statusCode,
        utf8.decode(resp.bodyBytes, allowMalformed: true),
        hint: '删除相册文件失败',
      );
    }
  }
}
