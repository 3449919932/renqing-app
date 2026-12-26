import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/native_bridge.dart';
import '../data/models.dart';
import 'person_avatar.dart';
import 'theme.dart';
import 'widgets.dart';

enum ListenNamesMode { due, done, gift }

/// 听名字找人：不会打字、手机也没有语音识别时，由软件逐个念名字和金额，
/// 听到要找的人就点大按钮“找到了”，自动把搜索框填成该姓名。
Future<RecordModel?> showListenNamesScreen(
  BuildContext context, {
  required List<RecordModel> records,
  required ListenNamesMode mode,
}) {
  return Navigator.of(context).push<RecordModel>(
    MaterialPageRoute<RecordModel>(
      fullscreenDialog: true,
      builder: (_) => ListenNamesScreen(records: records, mode: mode),
    ),
  );
}

class ListenNamesScreen extends StatefulWidget {
  final List<RecordModel> records;
  final ListenNamesMode mode;

  const ListenNamesScreen({
    super.key,
    required this.records,
    required this.mode,
  });

  @override
  State<ListenNamesScreen> createState() => _ListenNamesScreenState();
}

class _ListenNamesScreenState extends State<ListenNamesScreen> {
  int _index = 0;
  bool _speaking = false;
  bool _paused = false;
  bool _finished = false;
  Timer? _nextTimer;
  int _session = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _playCurrent();
    });
  }

  @override
  void dispose() {
    _nextTimer?.cancel();
    NativeBridge.stopSpeak();
    super.dispose();
  }

  RecordModel get _current => widget.records[_index];

  String _displayName(RecordModel r) =>
      r.name.trim().isEmpty ? '未填姓名' : r.name.trim();

  String _phrase(RecordModel r) {
    final name = _displayName(r);
    switch (widget.mode) {
      case ListenNamesMode.due:
        return speakDueText(name, r.balance);
      case ListenNamesMode.done:
        final event = r.event.trim().isEmpty ? '礼金' : r.event.trim();
        return '$name，$event';
      case ListenNamesMode.gift:
        return speakGiftText(name, -r.balance);
    }
  }

  String _amountLine(RecordModel r) {
    switch (widget.mode) {
      case ListenNamesMode.due:
        return '还差对方 ${fmtYuan(r.balance)}';
      case ListenNamesMode.done:
        final event = r.event.trim().isEmpty ? '礼金' : r.event.trim();
        return '$event${r.remark.trim().isEmpty ? '' : ' · ${r.remark.trim()}'}';
      case ListenNamesMode.gift:
        return '还欠我 ${fmtYuan(-r.balance)}';
    }
  }

  Future<void> _playCurrent() async {
    if (widget.records.isEmpty) return;
    _nextTimer?.cancel();
    final session = ++_session;
    final text = _phrase(_current);
    setState(() => _speaking = true);
    try {
      await NativeBridge.speak(text);
      if (!mounted || session != _session) return;
      // 朗读约按每字 0.21 秒估算；到时间后自动念下一个，暂停时只停在本页
      final waitMs = 800 + text.runes.length * 220;
      _nextTimer = Timer(Duration(milliseconds: waitMs), () {
        if (!mounted || session != _session) return;
        if (_paused) {
          setState(() => _speaking = false);
          return;
        }
        if (_index >= widget.records.length - 1) {
          setState(() {
            _speaking = false;
            _finished = true;
            _paused = true;
          });
          return;
        }
        setState(() {
          _index += 1;
          _finished = false;
        });
        _playCurrent();
      });
    } catch (e) {
      if (!mounted || session != _session) return;
      setState(() => _speaking = false);
      showAppSnack(
        context,
        '朗读失败：${NativeBridge.friendlyError(e)}',
        error: true,
      );
    }
  }

  void _repeat() {
    _playCurrent();
  }

  void _togglePause() {
    if (_finished) {
      _nextTimer?.cancel();
      NativeBridge.stopSpeak();
      setState(() {
        _index = 0;
        _finished = false;
        _paused = false;
      });
      _playCurrent();
      return;
    }
    if (_paused) {
      setState(() => _paused = false);
      _playCurrent();
    } else {
      _nextTimer?.cancel();
      _session += 1;
      NativeBridge.stopSpeak();
      setState(() {
        _paused = true;
        _speaking = false;
      });
    }
  }

  void _next() {
    _nextTimer?.cancel();
    NativeBridge.stopSpeak();
    _session += 1;
    setState(() {
      _index = _index >= widget.records.length - 1 ? 0 : _index + 1;
      _finished = false;
    });
    _playCurrent();
  }

  void _choose() {
    _nextTimer?.cancel();
    NativeBridge.stopSpeak();
    Navigator.of(context).pop(_current);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.records.isEmpty) {
      return const Scaffold(
        body: SafeArea(child: Center(child: Text('没有记录'))),
      );
    }
    final r = _current;
    final total = widget.records.length;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Expanded(
                    child: Text(
                      '听名字找人',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text(
                      '关闭',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: AppColors.inkSub,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _finished
                    ? '已经念完最后一位了；没找到可以点“从头再念”'
                    : (_paused
                          ? '已暂停；可以点“再念一遍”或“下一个”'
                          : '听到要找的人，就点下面的大按钮“找到了”'),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.inkSub,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: Center(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(20, 26, 20, 26),
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(color: AppColors.border, width: 1.5),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          '第 ${_index + 1} 个 / 共 $total 个',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppColors.inkSub,
                          ),
                        ),
                        const SizedBox(height: 18),
                        PersonAvatar(name: _displayName(r), size: 76),
                        const SizedBox(height: 18),
                        Text(
                          _displayName(r),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 40,
                            fontWeight: FontWeight.w900,
                            color: AppColors.ink,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _amountLine(r),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: AppColors.inkSub,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _speaking ? '正在念…' : (_paused ? '已暂停' : '念完了'),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _togglePause,
                      icon: Icon(
                        _finished
                            ? Icons.replay_rounded
                            : (_paused
                                  ? Icons.play_arrow_rounded
                                  : Icons.pause_rounded),
                        size: 24,
                      ),
                      label: Text(
                        _finished ? '从头再念' : (_paused ? '继续念' : '暂停'),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 54),
                        foregroundColor: AppColors.ink,
                        side: const BorderSide(color: AppColors.borderStrong),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _repeat,
                      icon: const Icon(Icons.replay_rounded, size: 22),
                      label: const Text(
                        '再念一遍',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 54),
                        foregroundColor: AppColors.ink,
                        side: const BorderSide(color: AppColors.borderStrong),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _next,
                      icon: Icon(
                        _index >= total - 1
                            ? Icons.skip_previous_rounded
                            : Icons.skip_next_rounded,
                        size: 24,
                      ),
                      label: Text(
                        _index >= total - 1 ? '从头' : '下一个',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 54),
                        foregroundColor: AppColors.ink,
                        side: const BorderSide(color: AppColors.borderStrong),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _choose,
                icon: const Icon(Icons.check_circle_rounded, size: 30),
                label: const Text(
                  '找到了，就是这个人',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
                ),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(68),
                  backgroundColor: AppColors.green,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
