import 'package:material_ui/material_ui.dart';

/// 姓名首字圆角矩形头像：同一个名字颜色固定；传入 onTap 时右下角带小喇叭，点击触发朗读。
class PersonAvatar extends StatelessWidget {
  final String name;
  final double size;
  final VoidCallback? onTap;

  const PersonAvatar({
    super.key,
    required this.name,
    this.size = 76,
    this.onTap,
  });

  static const List<Color> _palette = <Color>[
    Color(0xFFB83A2E),
    Color(0xFF20684B),
    Color(0xFFB06A1F),
    Color(0xFF3F5C9A),
    Color(0xFF7A4A91),
    Color(0xFF2C7B7B),
    Color(0xFF9B4D6B),
    Color(0xFF6B5B3E),
  ];

  String get _firstChar {
    final t = name.trim();
    if (t.isEmpty) return '?';
    return t.characters.first;
  }

  Color get _color {
    final t = name.trim();
    var hash = 0;
    for (final code in t.runes) {
      hash = (hash * 31 + code) & 0x7fffffff;
    }
    return _palette[hash % _palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final w = size;
    final h = size * 1.18;
    final rect = Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: _color,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x1A000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        _firstChar,
        style: TextStyle(
          fontSize: size * 0.54,
          fontWeight: FontWeight.w900,
          color: Colors.white,
          height: 1.0,
        ),
      ),
    );

    if (onTap == null) return rect;

    return Semantics(
      button: true,
      label: '朗读 $name 的账目',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: w,
          height: h,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              rect,
              Positioned(
                right: -3,
                bottom: -3,
                child: Container(
                  width: 27,
                  height: 27,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFFE3D6C3),
                      width: 1,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.volume_up_rounded,
                    size: 17,
                    color: _color,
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
