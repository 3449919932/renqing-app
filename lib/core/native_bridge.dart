import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';

import 'update_service.dart';

/// 与 iOS/Android 原生能力通信：系统语音朗读、拍照/相册文字识别。
/// 不联网，不上传照片或文字。
class NativeBridge {
  static const MethodChannel _channel = MethodChannel('renqing/native');
  static const MethodChannel _downloadProgressChannel = MethodChannel(
    'renqing/download_progress',
  );

  /// 全局朗读参数：由设置页保存后传入原生端（语速 0.6~1.4，音高 0.8~1.2）。
  static double speechRate = 1.0;
  static double speechPitch = 1.0;

  static void setSpeechStyle({required double rate, required double pitch}) {
    speechRate = rate.clamp(0.6, 1.4);
    speechPitch = pitch.clamp(0.8, 1.2);
  }

  static Future<void> speak(String text) async {
    final t = text.trim();
    if (t.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('speak', <String, dynamic>{
        'text': t,
        'rate': speechRate,
        'pitch': speechPitch,
      });
    } on PlatformException catch (e) {
      throw Exception(e.message ?? '朗读失败');
    } on MissingPluginException {
      throw Exception('当前设备不支持朗读');
    }
  }

  /// 立即停止正在朗读的内容。
  static Future<void> stopSpeak() async {
    try {
      await _channel.invokeMethod<void>('stopSpeak');
    } catch (_) {}
  }

  /// 把异常整理成适合直接显示给用户的一句话。
  static String friendlyError(Object e) {
    var s = e.toString();
    if (s.startsWith('Exception: ')) s = s.substring('Exception: '.length);
    if (s.startsWith('PlatformException(')) {
      final m = RegExp(r'message: ([^,)]+)').firstMatch(s);
      if (m != null) return m.group(1)!.trim();
    }
    return s;
  }

  /// 语音搜索：调起系统语音识别，返回识别出的一句话；失败抛出带中文原因的异常。
  static Future<String?> voiceSearch() async {
    try {
      return await _channel.invokeMethod<String>('voiceSearch');
    } on PlatformException catch (e) {
      throw Exception(e.message ?? '语音搜索失败');
    } on MissingPluginException {
      throw Exception('当前设备不支持语音搜索，请手动输入姓名');
    }
  }

  /// 退出软件：安卓正常关闭任务；iOS 直接退出（巨魔安装，非 App Store）。
  static Future<void> exitApp() async {
    try {
      await _channel.invokeMethod<void>('exitApp');
    } on MissingPluginException {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await SystemNavigator.pop();
      }
    }
  }

  /// source: 'camera' 拍照，'gallery' 从相册选择。
  /// 返回识别到的原始文字（多行）；用户取消返回 null。
  static Future<String?> recognizeText({String source = 'camera'}) async {
    try {
      final res = await _channel.invokeMethod<String>(
        'recognizeText',
        <String, dynamic>{'source': source},
      );
      return res;
    } on PlatformException catch (e) {
      throw Exception(e.message ?? '识别失败');
    } on MissingPluginException {
      throw Exception('当前设备不支持拍照识别');
    }
  }

  // ---------- 回礼提醒（本机通知） ----------
  static Future<void> scheduleReminder({
    required String id,
    required String title,
    required String body,
    required DateTime at,
  }) async {
    try {
      await _channel.invokeMethod<void>('scheduleReminder', <String, dynamic>{
        'id': id,
        'title': title,
        'body': body,
        'millis': at.millisecondsSinceEpoch,
      });
    } on MissingPluginException {
      // 测试环境或旧原生端：忽略，不阻断记账
    } catch (_) {}
  }

  static Future<void> cancelReminder(String id) async {
    try {
      await _channel.invokeMethod<void>('cancelReminder', <String, dynamic>{
        'id': id,
      });
    } catch (_) {}
  }

  // ---------- 凭证照片 ----------
  /// source: 'camera' 拍照，'gallery' 相册。返回压缩后的 JPEG base64；取消返回 null。
  static Future<String?> pickPhoto({String source = 'camera'}) async {
    try {
      return await _channel.invokeMethod<String>('pickPhoto', <String, dynamic>{
        'source': source,
      });
    } on PlatformException catch (e) {
      throw Exception(e.message ?? '选择照片失败');
    } on MissingPluginException {
      throw Exception('当前设备不支持选择照片');
    }
  }

  /// source: 'camera' 拍短视频，'gallery' 从相册选择。返回本地视频文件路径；取消返回 null。
  static Future<String?> pickVideo({String source = 'gallery'}) async {
    try {
      return await _channel.invokeMethod<String>('pickVideo', <String, dynamic>{
        'source': source,
      });
    } on PlatformException catch (e) {
      throw Exception(e.message ?? '选择视频失败');
    } on MissingPluginException {
      throw Exception('当前设备不支持选择视频');
    }
  }

  // ---------- 分享 ----------
  static Future<void> shareText(String text, {String? subject}) async {
    try {
      await _channel.invokeMethod<void>('shareText', <String, dynamic>{
        'text': text,
        'subject': subject ?? '人情簿',
      });
    } on PlatformException catch (e) {
      throw Exception(e.message ?? '分享失败');
    } on MissingPluginException {
      throw Exception('当前设备不支持分享');
    }
  }

  /// 把文本写成文件后调用系统分享（CSV / JSON 用）。
  static Future<void> shareFile({
    required String fileName,
    required String content,
    String mime = 'text/csv',
  }) async {
    try {
      await _channel.invokeMethod<void>('shareFile', <String, dynamic>{
        'fileName': fileName,
        'content': content,
        'mime': mime,
      });
    } on PlatformException catch (e) {
      throw Exception(e.message ?? '分享失败');
    } on MissingPluginException {
      throw Exception('当前设备不支持分享文件');
    }
  }

  /// 把二进制文件（Excel .xlsx）写成文件后调用系统分享。
  static Future<void> shareBytes({
    required String fileName,
    required Uint8List bytes,
    String mime = 'application/octet-stream',
  }) async {
    try {
      await _channel.invokeMethod<void>('shareBytes', <String, dynamic>{
        'fileName': fileName,
        'bytes': bytes,
        'mime': mime,
      });
    } on PlatformException catch (e) {
      throw Exception(e.message ?? '分享失败');
    } on MissingPluginException {
      throw Exception('当前设备不支持分享文件');
    }
  }

  /// 选择本机文件（备份恢复用），返回临时文件路径；取消返回 null。
  static Future<String?> pickFile() async {
    try {
      return await _channel.invokeMethod<String>('pickFile');
    } on PlatformException catch (e) {
      throw Exception(e.message ?? '选择文件失败');
    } on MissingPluginException {
      throw Exception('当前设备不支持选择文件');
    }
  }

  // ---------- 应用内更新 ----------
  /// 安卓：下载 APK、校验 SHA-256 后拉起系统安装。
  static Future<void> downloadAndInstall({
    required String url,
    String sha256 = '',
    String fileName = 'renqing-update.apk',
    void Function(int received, int total)? onProgress,
  }) async {
    if (!UpdateService.isAllowedUrl(url)) {
      throw Exception('更新地址不在受信任列表中，已拒绝下载');
    }
    if (onProgress != null) {
      _downloadProgressChannel.setMethodCallHandler((call) async {
        if (call.method != 'progress') return;
        final args = call.arguments;
        if (args is Map) {
          final received = (args['received'] as num?)?.toInt() ?? 0;
          final total = (args['total'] as num?)?.toInt() ?? 0;
          onProgress(received, total < 0 ? 0 : total);
        }
      });
    }
    try {
      await _channel.invokeMethod<void>('downloadAndInstall', <String, dynamic>{
        'url': url,
        'sha256': sha256,
        'fileName': fileName,
      });
    } on PlatformException catch (e) {
      throw Exception(e.message ?? '下载安装失败');
    } on MissingPluginException {
      throw Exception('当前设备不支持应用内安装');
    } finally {
      if (onProgress != null) {
        _downloadProgressChannel.setMethodCallHandler(null);
      }
    }
  }

  /// iOS：尝试用 TrollStore 安装远程 IPA；打不开时用浏览器打开下载页。
  static Future<String> installIosUpdate({
    required String ipaUrl,
    String pageUrl = '',
  }) async {
    if (!UpdateService.isAllowedUrl(ipaUrl)) {
      throw Exception('更新地址不在受信任列表中，已拒绝打开');
    }
    try {
      final r = await _channel.invokeMethod<String>(
        'installIosUpdate',
        <String, dynamic>{'ipaUrl': ipaUrl, 'pageUrl': pageUrl},
      );
      return r ?? 'ok';
    } on PlatformException catch (e) {
      throw Exception(e.message ?? '打开更新失败');
    } on MissingPluginException {
      throw Exception('当前设备不支持应用内更新');
    }
  }
}
