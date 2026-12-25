import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class GiteeApiException implements Exception {
  final int? statusCode;
  final String message;

  GiteeApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class GiteeFile {
  final String name;
  final String path;
  final String sha;
  final String content; // 原始 base64 文本（列表结果为空）

  GiteeFile({required this.name, required this.path, required this.sha, this.content = ''});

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
      _fail(resp.statusCode, utf8.decode(resp.bodyBytes, allowMalformed: true),
          hint: '请检查仓库地址 $owner/$repo 是否填写正确、Gitee 令牌是否有效');
    }
    final obj = jsonDecode(utf8.decode(resp.bodyBytes));
    if (obj is! Map) throw GiteeApiException('Gitee 返回格式异常');
    return obj.cast<String, dynamic>();
  }

  /// 获取单个文件；文件不存在（404）返回 null；仓库/分支不存在也会走 404。
  Future<GiteeFile?> getFile(String pathInRepo, {required String ref}) async {
    final uri = _contentsUri(pathInRepo, <String, String>{'ref': ref});
    final resp = await _send(() => _http.get(uri));
    if (resp.statusCode == 404) return null;
    if (resp.statusCode != 200) _fail(resp.statusCode, utf8.decode(resp.bodyBytes, allowMalformed: true));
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
  Future<List<GiteeFile>> listDir(String pathInRepo, {required String ref}) async {
    final uri = _contentsUri(pathInRepo, <String, String>{'ref': ref});
    final resp = await _send(() => _http.get(uri));
    if (resp.statusCode == 404) return <GiteeFile>[];
    if (resp.statusCode != 200) _fail(resp.statusCode, utf8.decode(resp.bodyBytes, allowMalformed: true));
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

  /// 新建或更新文件，返回新文件 sha（若响应未带则重新查询）。
  Future<String> putFile({
    required String pathInRepo,
    required String contentText,
    required String message,
    required String branch,
    String? sha,
    String? committerName,
    String? committerEmail,
  }) async {
    final uri = _contentsUri(pathInRepo, const <String, String>{});
    final body = <String, dynamic>{
      'content': base64Encode(utf8.encode(contentText)),
      'message': message,
      'branch': branch,
      if (sha != null && sha.isNotEmpty) 'sha': sha,
    };
    // Gitee v5：新建文件用 POST，更新文件用 PUT（并带 sha）。
    // 之前一律用 PUT，空仓库首次写 data/main.json 会被 Gitee 以 400「请求参数有误」拒绝。
    final isCreate = sha == null || sha.isEmpty;
    final headers = const <String, String>{'Content-Type': 'application/json; charset=utf-8'};
    var resp = await _send(() => isCreate
        ? _http.post(uri, headers: headers, body: jsonEncode(body))
        : _http.put(uri, headers: headers, body: jsonEncode(body)));
    if (isCreate && (resp.statusCode == 400 || resp.statusCode == 409 || resp.statusCode == 422)) {
      // 情况 A：仓库里其实已经有这个文件（例如本机 sha 丢失、旧版遗留），
      // POST 新建会被 Gitee 拒绝并返回「Blob SHA does not match」。
      // 此时先读出远端真实 sha，再按“更新文件”PUT 重试，自动对齐。
      GiteeFile? existing;
      try {
        existing = await getFile(pathInRepo, ref: branch);
      } catch (_) {
        existing = null;
      }
      if (existing != null && existing.sha.isNotEmpty) {
        final updateBody = Map<String, dynamic>.from(body)..['sha'] = existing.sha;
        resp = await _send(() => _http.put(uri, headers: headers, body: jsonEncode(updateBody)));
      } else if (resp.statusCode == 400 && branch.isNotEmpty) {
        // 情况 B：空仓库可能还没生成分支，去掉 branch 再试一次（Gitee 会落到默认分支）
        final retryBody = Map<String, dynamic>.from(body)..remove('branch');
        resp = await _send(() => _http.post(uri, headers: headers, body: jsonEncode(retryBody)));
      }
    }
    if (resp.statusCode != 200 && resp.statusCode != 201) {
      _fail(resp.statusCode, utf8.decode(resp.bodyBytes, allowMalformed: true));
    }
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
        'sha': sha,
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
  Future<bool> createBranch({required String newBranch, required String fromBranch}) async {
    final uri = Uri.https(
      host,
      '/api/v5/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/branches',
      const <String, String>{},
    );
    final resp = await _send(() => _http.post(
          uri,
          headers: const <String, String>{'Content-Type': 'application/json; charset=utf-8'},
          body: jsonEncode(<String, dynamic>{
            'access_token': token,
            'refs': fromBranch,
            'branch_name': newBranch,
          }),
        ));
    if (resp.statusCode == 200 || resp.statusCode == 201) return true;
    if (resp.statusCode == 400 || resp.statusCode == 422 || resp.statusCode == 409) {
      // 可能已存在；具体由后续写文件时再判断
      final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
      if (text.contains('already exists') || text.contains('已存在') || text.contains('branch_name')) {
        return false;
      }
    }
    if (resp.statusCode == 404) {
      throw GiteeApiException('创建 pending 分支失败：仓库或来源分支 main 不存在（404）', statusCode: 404);
    }
    _fail(resp.statusCode, utf8.decode(resp.bodyBytes, allowMalformed: true));
  }
}