import 'package:material_ui/material_ui.dart';

import '../core/native_bridge.dart';
import 'theme.dart';
import 'widgets.dart';

/// 待回礼 / 已回礼列表顶部的大字搜索栏：可直接输入姓名、事由或备注，
/// 也可以点右侧麦克风直接说名字（方便不太会打字的老人）。
class PersonSearchBar extends StatefulWidget {
  final ValueChanged<String> onChanged;
  final String hintText;

  const PersonSearchBar({
    super.key,
    required this.onChanged,
    this.hintText = '搜索姓名、事由或备注',
  });

  @override
  State<PersonSearchBar> createState() => _PersonSearchBarState();
}

class _PersonSearchBarState extends State<PersonSearchBar> {
  final TextEditingController _ctrl = TextEditingController();
  bool _listening = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _onTextChanged(String value) {
    setState(() {});
    widget.onChanged(value);
  }

  void _clear() {
    _ctrl.clear();
    setState(() {});
    widget.onChanged('');
  }

  Future<void> _voiceSearch() async {
    if (_listening) return;
    FocusScope.of(context).unfocus();
    setState(() => _listening = true);
    try {
      final text = (await NativeBridge.voiceSearch())?.trim() ?? '';
      if (!mounted) return;
      if (text.isNotEmpty) {
        _ctrl.text = text;
        _ctrl.selection = TextSelection.collapsed(offset: text.length);
        widget.onChanged(text);
      } else {
        showAppSnack(context, '没有听清，请再点一下麦克风说姓名，或直接输入', error: true);
      }
    } catch (e) {
      if (mounted) {
        showAppSnack(
          context,
          '语音搜索不可用：${NativeBridge.friendlyError(e)}',
          error: true,
        );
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Container(
                  height: 58,
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.border, width: 1.5),
                  ),
                  alignment: Alignment.center,
                  child: TextField(
                    controller: _ctrl,
                    onChanged: _onTextChanged,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => FocusScope.of(context).unfocus(),
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                    decoration: InputDecoration(
                      hintText: widget.hintText,
                      hintStyle: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w500,
                        color: AppColors.inkSub,
                      ),
                      border: InputBorder.none,
                      isCollapsed: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 17),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        size: 28,
                        color: AppColors.inkSub,
                      ),
                      prefixIconConstraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      suffixIcon: _ctrl.text.isEmpty
                          ? null
                          : IconButton(
                              onPressed: _clear,
                              tooltip: '清空搜索',
                              icon: const Icon(
                                Icons.cancel_rounded,
                                size: 28,
                                color: AppColors.inkSub,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Material(
                color: AppColors.green,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: _listening ? null : _voiceSearch,
                  child: SizedBox(
                    width: 58,
                    height: 58,
                    child: _listening
                        ? const Padding(
                            padding: EdgeInsets.all(17),
                            child: CircularProgressIndicator(
                              strokeWidth: 3,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(
                            Icons.mic_rounded,
                            size: 32,
                            color: Colors.white,
                          ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              _listening ? '正在听，请说出姓名…' : '不认识字？点右边话筒，说出名字也能找',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: _listening ? AppColors.green : AppColors.inkSub,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
