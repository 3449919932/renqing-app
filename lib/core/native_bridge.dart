import 'package:flutter/services.dart';

/// 与 iOS/Android 原生能力通信：系统语音朗读、拍照/相册文字识别。
/// 不联网，不上传照片或文字。
class NativeBridge {
  static const MethodChannel _channel = MethodChannel('renqing/native');

  static Future<void> speak(String text) async {
    final t = text.trim();
    if (t.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('speak', <String, dynamic>{'text': t});
    } on PlatformException catch (e) {
      throw Exception(e.message ?? '朗读失败');
    } on MissingPluginException {
      throw Exception('当前设备不支持朗读');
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
}
