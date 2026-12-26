import 'dart:convert';

import 'package:http/http.dart' as http;

/// 当前版本号（发布时与 pubspec.yaml 保持一致）。
const String kAppVersion = '1.3.1';

class UpdateInfo {
  final String version;
  final String notes;
  final String androidUrl;
  final String androidSha256;
  final String iosUrl;
  final String iosSha256;
  final String pageUrl;

  const UpdateInfo({
    required this.version,
    this.notes = '',
    this.androidUrl = '',
    this.androidSha256 = '',
    this.iosUrl = '',
    this.iosSha256 = '',
    this.pageUrl = '',
  });
}

int compareVersions(String a, String b) {
  List<int> parse(String v) {
    final clean = v.replaceAll(RegExp(r'[^0-9.]'), '');
    final parts = clean.split('.').where((e) => e.isNotEmpty).toList();
    final nums = parts.map((e) => int.tryParse(e) ?? 0).toList();
    while (nums.length < 3) {
      nums.add(0);
    }
    return nums;
  }

  final x = parse(a);
  final y = parse(b);
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i].compareTo(y[i]);
  }
  return 0;
}

class UpdateService {
  static const String githubLatestApi =
      'https://api.github.com/repos/3449919932/renqing-app/releases/latest';

  /// 默认更新清单：优先 Gitee（国内稳定，且不受 CDN 缓存影响），再退回 jsDelivr/GitHub。
  static const List<String> defaultManifestUrls = <String>[
    'https://gitee.com/dafeiyu_x/renqingpu-updata/raw/master/latest.json',
    'https://cdn.jsdelivr.net/gh/3449919932/renqing-app@main/docs/latest.json',
    'https://raw.githubusercontent.com/3449919932/renqing-app/main/docs/latest.json',
    githubLatestApi,
  ];

  /// 检查更新。传入自定义 latest.json 地址时优先从该地址读取；否则依次尝试默认清单地址。
  static Future<UpdateInfo> check({String customUrl = ''}) async {
    final custom = customUrl.trim();
    final urls = custom.isNotEmpty ? <String>[custom] : defaultManifestUrls;
    Object? lastError;
    for (final url in urls) {
      try {
        return await _checkUrl(url);
      } catch (e) {
        lastError = e;
      }
    }
    throw Exception(
      lastError == null
          ? '检查更新失败，请检查网络'
          : lastError.toString().replaceAll('Exception: ', ''),
    );
  }

  static Future<UpdateInfo> _checkUrl(String url) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'User-Agent': 'renqing-app',
    };
    final resp = await http
        .get(Uri.parse(url), headers: headers)
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      throw Exception('检查更新失败（HTTP ${resp.statusCode}）');
    }
    final body = jsonDecode(utf8.decode(resp.bodyBytes));
    if (body is! Map) throw Exception('更新信息格式不正确');
    final map = body.cast<String, dynamic>();
    var info = (map.containsKey('tag_name') || map.containsKey('assets'))
        ? _fromGithub(map)
        : _fromManifest(map);
    final aSha = await _resolveSha(info.androidSha256);
    final iSha = await _resolveSha(info.iosSha256);
    if (aSha != info.androidSha256 || iSha != info.iosSha256) {
      info = UpdateInfo(
        version: info.version,
        notes: info.notes,
        androidUrl: info.androidUrl,
        androidSha256: aSha,
        iosUrl: info.iosUrl,
        iosSha256: iSha,
        pageUrl: info.pageUrl,
      );
    }
    return info;
  }

  /// GitHub Release 的 .sha256 是另一个小文件地址，这里下载并取出哈希值。
  /// 自定义 latest.json 里可以直接写哈希字符串。
  static Future<String> _resolveSha(String raw) async {
    final s = raw.trim();
    if (s.isEmpty || !s.startsWith('http')) {
      final m = RegExp(r'[0-9a-fA-F]{64}').firstMatch(s);
      return m?.group(0)?.toLowerCase() ?? '';
    }
    try {
      final r = await http
          .get(
            Uri.parse(s),
            headers: const <String, String>{'User-Agent': 'renqing-app'},
          )
          .timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return '';
      final m = RegExp(r'[0-9a-fA-F]{64}').firstMatch(r.body);
      return m?.group(0)?.toLowerCase() ?? '';
    } catch (_) {
      return '';
    }
  }

  static UpdateInfo _fromGithub(Map<String, dynamic> map) {
    var version = (map['tag_name'] ?? map['name'] ?? '').toString();
    version = version.replaceAll(RegExp(r'^[vV]'), '').trim();
    var notes = (map['body'] ?? '').toString().trim();
    var pageUrl = (map['html_url'] ?? '').toString();
    String androidUrl = '';
    String iosUrl = '';
    String androidSha = '';
    String iosSha = '';
    final assets = map['assets'];
    if (assets is List) {
      for (final a in assets) {
        if (a is! Map) continue;
        final name = (a['name'] ?? '').toString();
        final url = (a['browser_download_url'] ?? '').toString();
        if (name.startsWith('renqing-android-v') && name.endsWith('.apk')) {
          androidUrl = url;
        } else if (name.startsWith('renqing-ios-v') && name.endsWith('.ipa')) {
          iosUrl = url;
        } else if (name == 'renqing-android-v$version.apk.sha256') {
          androidSha = (a['browser_download_url'] ?? '').toString();
        } else if (name == 'renqing-ios-v$version.ipa.sha256') {
          iosSha = (a['browser_download_url'] ?? '').toString();
        }
      }
    }
    return UpdateInfo(
      version: version,
      notes: notes,
      androidUrl: androidUrl,
      androidSha256: androidSha,
      iosUrl: iosUrl,
      iosSha256: iosSha,
      pageUrl: pageUrl,
    );
  }

  static UpdateInfo _fromManifest(Map<String, dynamic> map) {
    final android = map['android'];
    final ios = map['ios'];
    String field(dynamic o, String key, [String fallback = '']) {
      if (o is Map) return (o[key] ?? fallback).toString();
      return fallback;
    }

    String aUrl = (map['androidUrl'] ?? '').toString();
    String iUrl = (map['iosUrl'] ?? '').toString();
    String aSha = (map['androidSha256'] ?? map['androidSha'] ?? '').toString();
    String iSha = (map['iosSha256'] ?? map['iosSha'] ?? '').toString();
    if (aUrl.isEmpty) aUrl = field(android, 'url');
    if (iUrl.isEmpty) iUrl = field(ios, 'url');
    if (aSha.isEmpty) aSha = field(android, 'sha256');
    if (iSha.isEmpty) iSha = field(ios, 'sha256');
    final notesRaw = map['notes'] ?? map['changelog'] ?? '';
    final notes = notesRaw is List
        ? notesRaw.map((e) => e.toString()).join('\n')
        : notesRaw.toString();
    return UpdateInfo(
      version: (map['version'] ?? map['tag_name'] ?? '')
          .toString()
          .replaceAll(RegExp(r'^[vV]'), '')
          .trim(),
      notes: notes,
      androidUrl: aUrl,
      androidSha256: aSha,
      iosUrl: iUrl,
      iosSha256: iSha,
      pageUrl: (map['pageUrl'] ?? map['html_url'] ?? '').toString(),
    );
  }
}
