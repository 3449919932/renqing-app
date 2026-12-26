import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../core/native_bridge.dart';
import '../data/models.dart';
import '../sync/album_service.dart';
import 'theme.dart';
import 'widgets.dart';

/// 家庭相册：照片和短视频存到人情簿数据仓库的 Release 附件里。
class AlbumScreen extends StatefulWidget {
  const AlbumScreen({super.key});

  @override
  State<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends State<AlbumScreen> {
  bool _picking = false;
  final Set<int> _loadingIds = <int>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.of(context).loadAlbum();
    });
  }

  bool get _busy => _picking;

  Future<void> _pickPhoto(String source) async {
    if (_busy) return;
    final app = AppScope.of(context);
    setState(() => _picking = true);
    try {
      final b64 = await NativeBridge.pickPhoto(source: source);
      if (b64 == null || b64.isEmpty) return;
      if (!mounted) return;
      final err = await app.uploadAlbumPhoto(base64Decode(b64));
      if (!mounted) return;
      if (err != null) {
        showAppSnack(context, err, error: true);
      } else {
        showAppSnack(context, '照片已上传，大家刷新相册就能看到');
      }
    } catch (e) {
      if (mounted) {
        showAppSnack(context, NativeBridge.friendlyError(e), error: true);
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _pickVideo(String source) async {
    if (_busy) return;
    final app = AppScope.of(context);
    setState(() => _picking = true);
    try {
      final path = await NativeBridge.pickVideo(source: source);
      if (path == null || path.isEmpty) return;
      final file = File(path);
      if (!await file.exists()) {
        if (mounted) showAppSnack(context, '没有读取到视频文件', error: true);
        return;
      }
      final bytes = await file.readAsBytes();
      var ext = path.contains('.') ? path.split('.').last.toLowerCase() : 'mp4';
      if (ext.length > 5 || !RegExp(r'^[a-z0-9]+$').hasMatch(ext)) ext = 'mp4';
      if (!mounted) return;
      final err = await app.uploadAlbumVideo(bytes, ext);
      if (!mounted) return;
      if (err != null) {
        showAppSnack(context, err, error: true);
      } else {
        showAppSnack(context, '视频已上传，大家刷新相册就能看到');
      }
      try {
        await file.delete();
      } catch (_) {}
    } catch (e) {
      if (mounted) {
        showAppSnack(context, NativeBridge.friendlyError(e), error: true);
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<File> _cacheFile(AlbumItem item) async {
    final app = AppScope.of(context);
    final base = await getTemporaryDirectory();
    final dir = Directory('${base.path}/album_cache');
    if (!await dir.exists()) await dir.create(recursive: true);
    final f = File('${dir.path}/${item.id}_${item.name}');
    if (await f.exists() && await f.length() == item.size && item.size > 0) {
      return f;
    }
    final bytes = await app.downloadAlbumItem(item);
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }

  Future<void> _openItem(AlbumItem item) async {
    if (_loadingIds.contains(item.id)) return;
    setState(() => _loadingIds.add(item.id));
    try {
      final file = await _cacheFile(item);
      if (!mounted) return;
      setState(() => _loadingIds.remove(item.id));
      if (!item.isVideo) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => Dialog(
            backgroundColor: Colors.black,
            insetPadding: const EdgeInsets.all(10),
            child: Stack(
              children: <Widget>[
                InteractiveViewer(
                  child: Center(
                    child: Image.file(
                      file,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Padding(
                        padding: EdgeInsets.all(30),
                        child: Text(
                          '照片无法显示',
                          style: TextStyle(color: Colors.white, fontSize: 18),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 4,
                  top: 4,
                  child: IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white, size: 32),
                  ),
                ),
              ],
            ),
          ),
        );
      } else {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => _AlbumVideoPage(file: file, title: item.timeLabel),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        showAppSnack(context, '打开失败：${NativeBridge.friendlyError(e)}', error: true);
      }
    } finally {
      if (mounted) setState(() => _loadingIds.remove(item.id));
    }
  }

  Future<void> _deleteItem(AlbumItem item) async {
    final app = AppScope.of(context);
    if (app.albumWorking) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          '删除这张内容？',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        content: Text(
          '确定删除 ${item.isVideo ? '这个视频' : '这张照片'}？删除后其他成员的相册里也会同步消失，不能恢复。',
          style: const TextStyle(fontSize: 16, height: 1.5),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消', style: TextStyle(fontSize: 17)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              '删除',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppColors.red,
              ),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final err = await app.deleteAlbumItem(item);
    if (!mounted) return;
    if (err != null) {
      showAppSnack(context, err, error: true);
    } else {
      showAppSnack(context, '已删除');
    }
  }

  Future<void> _cleanupNow() async {
    final app = AppScope.of(context);
    if (app.albumWorking) return;
    final msg = await app.cleanupAlbum(manual: true);
    if (mounted) showAppSnack(context, msg, error: app.albumError != null);
  }

  Future<void> _openSettings() async {
    final app = AppScope.of(context);
    var s = app.albumSettings;
    final saved = await showDialog<AlbumSettings>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          Widget choiceRow({
            required List<int> options,
            required int value,
            required String Function(int) label,
            required void Function(int) onPick,
          }) {
            final all = <int>{...options, value}.toList()..sort();
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: all
                  .map(
                    (n) => ChoiceChip(
                      label: Text(label(n), style: const TextStyle(fontSize: 15)),
                      selected: n == value,
                      onSelected: (_) => onPick(n),
                    ),
                  )
                  .toList(),
            );
          }

          return AlertDialog(
            title: const Text(
              '相册设置',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '自动清理',
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              '超过保留天数或容量上限时，自动删最旧的',
                              style: TextStyle(fontSize: 13, color: AppColors.inkSub),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: s.autoCleanup,
                        onChanged: (v) => setD(() => s = s.copyWith(autoCleanup: v)),
                        activeThumbColor: AppColors.red,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text('相册总容量上限', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  choiceRow(
                    options: const <int>[50, 100, 200, 500],
                    value: s.maxTotalMb,
                    label: (n) => '$n MB',
                    onPick: (n) => setD(() => s = s.copyWith(maxTotalMb: n)),
                  ),
                  const SizedBox(height: 14),
                  const Text('单个视频大小上限', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  choiceRow(
                    options: const <int>[5, 10, 15, 20, 30],
                    value: s.maxVideoMb,
                    label: (n) => '$n MB',
                    onPick: (n) => setD(() => s = s.copyWith(maxVideoMb: n)),
                  ),
                  const SizedBox(height: 14),
                  const Text('保留天数', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  choiceRow(
                    options: const <int>[0, 30, 90, 180, 365],
                    value: s.retentionDays,
                    label: (n) => n == 0 ? '永久保留' : '$n 天',
                    onPick: (n) => setD(() => s = s.copyWith(retentionDays: n)),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    '设置保存在仓库里，所有成员共享；只有管理员能改。',
                    style: TextStyle(fontSize: 13, color: AppColors.inkMuted, height: 1.4),
                  ),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('取消', style: TextStyle(fontSize: 17)),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(s),
                child: const Text(
                  '保存',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppColors.red,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
    if (saved == null || !mounted) return;
    final err = await app.saveAlbumSettings(saved);
    if (!mounted) return;
    if (err != null) {
      showAppSnack(context, err, error: true);
    } else {
      showAppSnack(context, '相册设置已保存');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final role = app.role;
    final canUpload = role == AppRole.admin || role == AppRole.member;
    final canClean = canUpload;
    final limitBytes = app.albumSettings.maxTotalMb * 1024 * 1024;
    final ratio = limitBytes <= 0
        ? 0.0
        : (app.albumTotalBytes / limitBytes).clamp(0.0, 1.0);
    final usedMb = (app.albumTotalBytes / 1024 / 1024).toStringAsFixed(1);
    final days = app.albumSettings.retentionDays;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: '家庭相册',
              leading: BackTextButton(onTap: () => Navigator.of(context).pop()),
              trailing: role == AppRole.admin
                  ? TopTextButton(label: '设置', onTap: _openSettings)
                  : TopTextButton(
                      label: app.albumLoading ? '刷新中' : '刷新',
                      onTap: app.albumLoading ? null : () => app.loadAlbum(),
                    ),
            ),
            if (app.albumLoading || app.albumWorking || _busy)
              const LinearProgressIndicator(
                minHeight: 2,
                color: AppColors.red,
                backgroundColor: AppColors.border,
              ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.red,
                onRefresh: () => app.loadAlbum(),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 36),
                  children: <Widget>[
                    AppCard(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              const Icon(Icons.photo_library_rounded, color: AppColors.red),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '已用 $usedMb MB / 上限 ${app.albumSettings.maxTotalMb} MB',
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.ink,
                                  ),
                                ),
                              ),
                              if (canClean)
                                TextButton(
                                  onPressed: app.albumWorking ? null : _cleanupNow,
                                  child: const Text(
                                    '立即清理',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.red,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(
                              value: ratio,
                              minHeight: 10,
                              color: ratio > 0.9 ? AppColors.red : AppColors.green,
                              backgroundColor: AppColors.border,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '保留：${days == 0 ? '永久' : '$days 天'}'
                            ' · 单个视频上限 ${app.albumSettings.maxVideoMb} MB'
                            ' · ${app.albumSettings.autoCleanup ? '自动清理已开' : '自动清理已关'}',
                            style: const TextStyle(
                              fontSize: 13.5,
                              color: AppColors.inkSub,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (!canUpload)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.amberSoft,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Text(
                          '只读成员只能看照片和视频，不能上传或删除。',
                          style: TextStyle(
                            fontSize: 15,
                            color: AppColors.amber,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    if (canUpload)
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _AlbumActionButton(
                              icon: Icons.photo_camera_rounded,
                              label: '拍照',
                              onTap: (_busy || app.albumWorking) ? null : () => _pickPhoto('camera'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _AlbumActionButton(
                              icon: Icons.photo_outlined,
                              label: '选照片',
                              onTap: (_busy || app.albumWorking) ? null : () => _pickPhoto('gallery'),
                            ),
                          ),
                        ],
                      ),
                    if (canUpload) ...<Widget>[
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _AlbumActionButton(
                              icon: Icons.videocam_rounded,
                              label: '拍短视频',
                              onTap: (_busy || app.albumWorking) ? null : () => _pickVideo('camera'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _AlbumActionButton(
                              icon: Icons.video_library_outlined,
                              label: '选视频',
                              onTap: (_busy || app.albumWorking) ? null : () => _pickVideo('gallery'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        '照片会自动压缩；视频建议 15 秒内，超过单个上限会被拦下。',
                        style: TextStyle(fontSize: 13, color: AppColors.inkMuted),
                      ),
                    ],
                    if (app.albumError != null) ...<Widget>[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.redSoft,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          '相册加载失败：${app.albumError}',
                          style: const TextStyle(
                            fontSize: 15,
                            color: AppColors.red,
                            fontWeight: FontWeight.w700,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (app.albumLoading && app.albumItems.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 40),
                        child: Center(
                          child: CircularProgressIndicator(color: AppColors.red),
                        ),
                      )
                    else if (app.albumItems.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 34),
                        child: Center(
                          child: Column(
                            children: <Widget>[
                              Icon(Icons.photo_library_outlined, size: 48, color: AppColors.inkMuted),
                              SizedBox(height: 10),
                              Text(
                                '相册里还没有照片或视频',
                                style: TextStyle(fontSize: 17, color: AppColors.inkSub, fontWeight: FontWeight.w700),
                              ),
                              SizedBox(height: 4),
                              Text(
                                '点上面的按钮拍一张或选一个，大家都能看到',
                                style: TextStyle(fontSize: 14, color: AppColors.inkMuted),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      ...app.albumItems.map((item) {
                        final canDel = role == AppRole.admin ||
                            (role == AppRole.member &&
                                app.albumCurrentLogin.isNotEmpty &&
                                item.uploader.toLowerCase() == app.albumCurrentLogin.toLowerCase());
                        final loading = _loadingIds.contains(item.id) || app.albumWorking;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: AppCard(
                            padding: const EdgeInsets.all(10),
                            onTap: loading ? null : () => _openItem(item),
                            child: Row(
                              children: <Widget>[
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(14),
                                  child: SizedBox(
                                    width: 92,
                                    height: 92,
                                    child: item.isVideo
                                        ? Container(
                                            color: const Color(0xFF2C2621),
                                            child: Stack(
                                              alignment: Alignment.center,
                                              children: <Widget>[
                                                const Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 44),
                                                Positioned(
                                                  bottom: 4,
                                                  child: Text(
                                                    item.sizeLabel,
                                                    style: const TextStyle(fontSize: 11, color: Colors.white70),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          )
                                        : FutureBuilder<File>(
                                            future: _cacheFile(item),
                                            builder: (ctx, snap) {
                                              if (!snap.hasData) {
                                                return Container(
                                                  color: AppColors.redSoft,
                                                  child: Center(
                                                    child: snap.hasError
                                                        ? const Icon(Icons.broken_image_outlined, color: AppColors.inkMuted)
                                                        : const SizedBox(
                                                            width: 22,
                                                            height: 22,
                                                            child: CircularProgressIndicator(strokeWidth: 2.2, color: AppColors.red),
                                                          ),
                                                  ),
                                                );
                                              }
                                              return Image.file(
                                                snap.data!,
                                                fit: BoxFit.cover,
                                                cacheWidth: 360,
                                                errorBuilder: (_, _, _) => Container(
                                                  color: AppColors.redSoft,
                                                  child: const Icon(Icons.broken_image_outlined, color: AppColors.inkMuted),
                                                ),
                                              );
                                            },
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Row(
                                        children: <Widget>[
                                          Icon(
                                            item.isVideo ? Icons.videocam_rounded : Icons.image_rounded,
                                            size: 18,
                                            color: item.isVideo ? AppColors.amber : AppColors.green,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            item.isVideo ? '短视频' : '照片',
                                            style: const TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.ink,
                                            ),
                                          ),
                                          if (loading) ...<Widget>[
                                            const SizedBox(width: 8),
                                            const SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.red),
                                            ),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        item.timeLabel.isEmpty ? '时间未知' : item.timeLabel,
                                        style: const TextStyle(fontSize: 14, color: AppColors.inkSub, fontWeight: FontWeight.w600),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '上传：${item.uploader.isEmpty ? '未知' : item.uploader} · ${item.sizeLabel}',
                                        style: const TextStyle(fontSize: 13, color: AppColors.inkMuted),
                                      ),
                                    ],
                                  ),
                                ),
                                if (canDel)
                                  IconButton(
                                    onPressed: loading ? null : () => _deleteItem(item),
                                    icon: const Icon(Icons.delete_outline_rounded, color: AppColors.red),
                                    tooltip: '删除',
                                  ),
                              ],
                            ),
                          ),
                        );
                      }),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AlbumActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _AlbumActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 22),
        label: Text(
          label,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(50),
          foregroundColor: AppColors.red,
          backgroundColor: AppColors.card,
          side: const BorderSide(color: AppColors.borderStrong),
        ),
      ),
    );
  }
}

class _AlbumVideoPage extends StatefulWidget {
  final File file;
  final String title;

  const _AlbumVideoPage({required this.file, required this.title});

  @override
  State<_AlbumVideoPage> createState() => _AlbumVideoPageState();
}

class _AlbumVideoPageState extends State<_AlbumVideoPage> {
  VideoPlayerController? _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final c = VideoPlayerController.file(widget.file);
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _controller = c);
      c.addListener(_onTick);
      await c.play();
    } catch (e) {
      if (mounted) setState(() => _error = '视频无法播放：$e');
    }
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller?.removeListener(_onTick);
    _controller?.dispose();
    super.dispose();
  }

  String _dur(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title.isEmpty ? '短视频' : widget.title),
      ),
      body: SafeArea(
        child: Center(
          child: _error != null
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.white, fontSize: 17),
                  ),
                )
              : c == null
              ? const CircularProgressIndicator(color: Colors.white)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    AspectRatio(
                      aspectRatio: c.value.aspectRatio == 0 ? 16 / 9 : c.value.aspectRatio,
                      child: GestureDetector(
                        onTap: () {
                          if (c.value.isPlaying) {
                            c.pause();
                          } else {
                            c.play();
                          }
                        },
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            VideoPlayer(c),
                            if (!c.value.isPlaying)
                              const Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 72),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        IconButton(
                          onPressed: () {
                            if (c.value.isPlaying) {
                              c.pause();
                            } else {
                              c.play();
                            }
                          },
                          icon: Icon(
                            c.value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 34,
                          ),
                        ),
                        Expanded(
                          child: VideoProgressIndicator(
                            c,
                            allowScrubbing: true,
                            colors: const VideoProgressColors(
                              playedColor: AppColors.redLight,
                              bufferedColor: Colors.white30,
                              backgroundColor: Colors.white12,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: Text(
                            '${_dur(c.value.position)} / ${_dur(c.value.duration)}',
                            style: const TextStyle(color: Colors.white, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}