import 'package:material_ui/material_ui.dart';

import '../core/native_bridge.dart';
import '../core/update_service.dart';
import 'theme.dart';
import 'widgets.dart';

/// 设置页/首页调用的检查入口。manual=false 时静默检查，只有发现新版本才弹窗。
Future<void> checkUpdateAndPrompt(
  BuildContext context, {
  bool manual = false,
}) async {
  final app = AppScope.of(context);
  if (app.checkingUpdate) return;
  if (manual) {
    // 先弹一个转圈提示，避免点了没反应。
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const AlertDialog(
        content: Row(
          children: <Widget>[
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.6,
                color: AppColors.red,
              ),
            ),
            SizedBox(width: 16),
            Expanded(
              child: Text(
                '正在检查更新…',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
  final found = await app.checkForUpdate(silent: !manual);
  if (!context.mounted) return;
  if (manual) {
    Navigator.of(context, rootNavigator: true).pop(); // 关闭转圈
  }
  if (found != null) {
    await showUpdateDialog(context, found);
    return;
  }
  if (!manual) return;
  if (app.updateError != null) {
    showAppSnack(
      context,
      '检查更新失败：${app.updateError}\n可稍后再试，或让家人把新版安装包发给你',
      error: true,
    );
  } else {
    showAppSnack(context, '已经是最新版本 v$kAppVersion');
  }
}

Future<void> showUpdateDialog(BuildContext context, UpdateInfo info) async {
  final isAndroid = Theme.of(context).platform == TargetPlatform.android;
  final isIOS = Theme.of(context).platform == TargetPlatform.iOS;
  final url = isAndroid
      ? info.androidUrl
      : (isIOS ? info.iosUrl : info.pageUrl);
  final hasPackage = url.isNotEmpty;
  String? status;
  var busy = false;
  var receivedBytes = 0;
  var totalBytes = 0;

  String fmtBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final mb = bytes / 1024 / 1024;
    return mb >= 100 ? '${mb.toStringAsFixed(0)} MB' : '${mb.toStringAsFixed(1)} MB';
  }

  int percentOf() {
    if (totalBytes <= 0) return 0;
    return (receivedBytes * 100 / totalBytes).round().clamp(0, 100).toInt();
  }

  await showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) {
        Future<void> startInstall() async {
          if (busy) return;
          if (!hasPackage) {
            setD(() => status = '更新信息里没有安装包地址，请让家人在发布页手动下载。');
            return;
          }
          setD(() {
            busy = true;
            status = null;
            receivedBytes = 0;
            totalBytes = 0;
          });
          try {
            if (isAndroid) {
              await NativeBridge.downloadAndInstall(
                url: info.androidUrl,
                sha256: info.androidSha256,
                fileName: 'renqing-android-v${info.version}.apk',
                onProgress: (received, total) {
                  if (!ctx.mounted) return;
                  setD(() {
                    receivedBytes = received;
                    totalBytes = total;
                  });
                },
              );
              if (!ctx.mounted) return;
              Navigator.of(ctx).pop();
              showAppSnack(
                context,
                '安装包已下载并通过校验，已打开系统安装界面。点“安装”即可覆盖升级，账本数据不会丢。',
              );
            } else if (isIOS) {
              final how = await NativeBridge.installIosUpdate(
                ipaUrl: info.iosUrl,
                pageUrl: info.pageUrl,
              );
              if (!ctx.mounted) return;
              if (how == 'browser') {
                setD(() {
                  busy = false;
                  status = '没能自动打开 TrollStore，已用浏览器打开下载页。请下载后点“分享 → 用 TrollStore 打开”，选择“覆盖安装”，数据不会丢。';
                });
              } else {
                Navigator.of(ctx).pop();
                showAppSnack(
                  context,
                  '已唤起 TrollStore 安装新版；如果没弹出，请手动打开 TrollStore 安装刚才的下载链接',
                );
              }
            } else {
              setD(() {
                busy = false;
                status = '当前设备请到发布页手动下载：${info.pageUrl}';
              });
            }
          } catch (e) {
            if (!ctx.mounted) return;
            setD(() {
              busy = false;
              status = NativeBridge.friendlyError(e);
            });
          }
        }

        final pct = percentOf();
        final hasTotal = totalBytes > 0;
        return AlertDialog(
          title: Text(
            '发现新版本 v${info.version}',
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  info.notes.trim().isEmpty
                      ? '修复问题并带来新功能，建议更新。更新不会影响账本数据。'
                      : info.notes.trim(),
                  style: const TextStyle(
                    fontSize: 15.5,
                    color: AppColors.ink,
                    height: 1.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  isAndroid
                      ? '安卓：下载完成后会打开系统安装界面，点“安装”即可覆盖升级。'
                      : isIOS
                      ? 'iPhone：会尝试唤起 TrollStore 安装；失败时用浏览器打开下载页。'
                      : '请在手机上下载安装。',
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppColors.inkSub,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (isAndroid && busy) ...<Widget>[
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: hasTotal ? (receivedBytes / totalBytes).clamp(0.0, 1.0).toDouble() : null,
                      minHeight: 10,
                      backgroundColor: AppColors.amberSoft,
                      color: AppColors.red,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    hasTotal
                        ? '已下载 ${fmtBytes(receivedBytes)} / ${fmtBytes(totalBytes)}（$pct%）'
                        : receivedBytes > 0
                        ? '已下载 ${fmtBytes(receivedBytes)}，正在下载…'
                        : '正在连接下载服务器…',
                    style: const TextStyle(
                      fontSize: 14.5,
                      color: AppColors.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                if (status != null) ...<Widget>[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: AppColors.amberSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      status!,
                      style: const TextStyle(
                        fontSize: 14.5,
                        color: AppColors.amber,
                        fontWeight: FontWeight.w700,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: busy ? null : () => Navigator.of(ctx).pop(),
              child: const Text(
                '稍后再说',
                style: TextStyle(fontSize: 17, color: AppColors.inkSub),
              ),
            ),
            TextButton(
              onPressed: busy || !hasPackage ? null : startInstall,
              child: busy
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: AppColors.red,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          isAndroid && hasTotal ? '下载中 $pct%' : '下载中…',
                          style: const TextStyle(
                            fontSize: 17,
                            color: AppColors.red,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    )
                  : const Text(
                      '立即更新',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: AppColors.red,
                      ),
                    ),
            ),
          ],
        );
      },
    ),
  );
}
