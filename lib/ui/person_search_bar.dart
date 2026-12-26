import 'package:material_ui/material_ui.dart';

import '../core/native_bridge.dart';
import 'theme.dart';
import 'widgets.dart';

/// 待回礼 / 已回礼 / 已送礼列表顶部的找人区：
/// 最上方是醒目的大按钮“听名字找人”，下面一行是缩小后的搜索框和话筒。
class PersonSearchBar extends StatefulWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback? onListenNames;
  final String hintText;

  const PersonSearchBar({
    super.key,
    required this.controller,
    required this.onChanged,
    this.onListenNames,
    this.hintText = '搜索姓名、事由或备注',
  });

  @override
  State<PersonSearchBar> createState() => _PersonSearchBarState();
}

class _PersonSearchBarState extends State<PersonSearchBar> {
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant PersonSearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  void _onTextChanged(String value) {
    widget.onChanged(value);
  }

  void _clear() {
    widget.controller.clear();
    widget.onChanged('');
  }

  Future<void> _voiceSearch() async {
    if (_listening) return;
    FocusScope.of(context).unfocus();
    setState(() => _listening = true);
    try {
      final raw = await NativeBridge.voiceSearch();
      if (!mounted) return;
      if (raw == null) return; // 被朗读/退出等操作打断，不提示
      final text = raw.trim();
      if (text.isNotEmpty) {
        widget.controller.text = text;
        widget.controller.selection = TextSelection.collapsed(
          offset: text.length,
        );
        widget.onChanged(text);
      } else {
        showAppSnack(context, '没有听清，请再点一下麦克风说姓名，或直接输入', error: true);
      }
    } catch (e) {
      if (!mounted) return;
      final msg = NativeBridge.friendlyError(e);
      final noSpeech =
          msg.contains('没有可用的语音识别') ||
          msg.contains('不支持语音搜索') ||
          msg.contains('不能使用中文语音识别') ||
          msg.contains('没有语音识别权限') ||
          msg.contains('没有麦克风权限') ||
          msg.contains('语音识别启动失败');
      if (noSpeech && widget.onListenNames != null) {
        showAppSnack(context, '这台手机语音识别用不了，改成念名字给您听');
        widget.onListenNames!();
      } else {
        showAppSnack(context, '语音搜索不可用：$msg', error: true);
      }
    } finally {
      if (mounted) setState(() => _listening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (widget.onListenNames != null) ...<Widget>[
            SizedBox(
              height: 54,
              child: FilledButton.icon(
                onPressed: widget.onListenNames,
                icon: const Icon(Icons.volume_up_rounded, size: 28),
                label: const Text(
                  '听名字找人',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.green,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: <Widget>[
              Expanded(
                child: Container(
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.border, width: 1.5),
                  ),
                  alignment: Alignment.center,
                  child: TextField(
                    controller: widget.controller,
                    onChanged: _onTextChanged,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => FocusScope.of(context).unfocus(),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                    decoration: InputDecoration(
                      hintText: widget.hintText,
                      hintStyle: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.inkSub,
                      ),
                      border: InputBorder.none,
                      isCollapsed: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        size: 19,
                        color: AppColors.inkSub,
                      ),
                      prefixIconConstraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      suffixIcon: widget.controller.text.isEmpty
                          ? null
                          : IconButton(
                              onPressed: _clear,
                              tooltip: '清空搜索',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 34,
                                minHeight: 34,
                              ),
                              icon: const Icon(
                                Icons.cancel_rounded,
                                size: 19,
                                color: AppColors.inkSub,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: AppColors.green,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _listening ? null : _voiceSearch,
                  child: SizedBox(
                    width: 48,
                    height: 40,
                    child: _listening
                        ? const Padding(
                            padding: EdgeInsets.all(11),
                            child: CircularProgressIndicator(
                              strokeWidth: 2.6,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(
                            Icons.mic_rounded,
                            size: 22,
                            color: Colors.white,
                          ),
                  ),
                ),
              ),
            ],
          ),
          if (_listening)
            const Padding(
              padding: EdgeInsets.only(left: 4, top: 5),
              child: Text(
                '正在听，请说出姓名…',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.green,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
