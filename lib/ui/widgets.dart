import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import 'theme.dart';

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope 未挂载');
    return scope!.notifier!;
  }
}

/// 通用顶栏：左侧返回/设置，中间标题，右侧功能按钮。
class AppTopBar extends StatelessWidget {
  final String title;
  final Widget? leading;
  final Widget? trailing;

  const AppTopBar({
    super.key,
    required this.title,
    this.leading,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.bg,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 58,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 88,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: leading ?? const SizedBox.shrink(),
                  ),
                ),
                Expanded(
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                      letterSpacing: 1.0,
                    ),
                  ),
                ),
                SizedBox(
                  width: 88,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: trailing ?? const SizedBox.shrink(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class TopTextButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  const TopTextButton({super.key, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: AppColors.ink,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        minimumSize: const Size(0, 40),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      child: Text(label),
    );
  }
}

class BackTextButton extends StatelessWidget {
  final VoidCallback onTap;

  const BackTextButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: AppColors.ink,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        minimumSize: const Size(0, 40),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
      ),
      child: const Text('‹ 返回'),
    );
  }
}

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final double radius;
  final VoidCallback? onTap;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.color = AppColors.card,
    this.radius = 22,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: AppColors.border),
      ),
      child: child,
    );
    if (onTap == null) return box;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: box,
      ),
    );
  }
}

class GradientButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final List<Color> colors;
  final double height;
  final IconData? icon;
  final bool busy;
  final double fontSize;

  const GradientButton({
    super.key,
    required this.label,
    required this.onPressed,
    required this.colors,
    this.height = 58,
    this.icon,
    this.busy = false,
    this.fontSize = 22,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: colors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          boxShadow: enabled
              ? <BoxShadow>[
                  BoxShadow(
                    color: colors.last.withValues(alpha: 0.28),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                  ),
                ]
              : const <BoxShadow>[],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: enabled ? onPressed : null,
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (busy)
                    const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    )
                  else if (icon != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Icon(
                        icon,
                        color: Colors.white,
                        size: fontSize + 4,
                      ),
                    ),
                  Text(
                    label,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: fontSize,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  final String label;
  final Color color;
  final Color bg;

  const StatusChip({
    super.key,
    required this.label,
    required this.color,
    required this.bg,
  });

  factory StatusChip.forRecord({required String status, Key? key}) {
    switch (status) {
      case '已还礼':
        return StatusChip(
          key: key,
          label: status,
          color: AppColors.green,
          bg: AppColors.greenSoft,
        );
      case '部分回礼':
        return StatusChip(
          key: key,
          label: status,
          color: AppColors.amber,
          bg: AppColors.amberSoft,
        );
      case '已回礼':
        return StatusChip(
          key: key,
          label: status,
          color: AppColors.green,
          bg: AppColors.greenSoft,
        );
      case '已送礼':
      case '我方多送':
        return StatusChip(
          key: key,
          label: status,
          color: AppColors.amber,
          bg: AppColors.amberSoft,
        );
      default:
        return StatusChip(
          key: key,
          label: status,
          color: AppColors.red,
          bg: AppColors.redSoft,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 14,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class PasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String hint;
  final bool enabled;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;

  const PasswordField({
    super.key,
    required this.controller,
    required this.hint,
    this.enabled = true,
    this.onSubmitted,
    this.textInputAction,
  });

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      enabled: widget.enabled,
      obscureText: _obscure,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: widget.textInputAction ?? TextInputAction.done,
      onSubmitted: widget.onSubmitted,
      style: const TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w600,
        color: AppColors.ink,
      ),
      decoration: InputDecoration(
        hintText: widget.hint,
        suffixIcon: IconButton(
          onPressed: () => setState(() => _obscure = !_obscure),
          icon: Icon(
            _obscure
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
            color: AppColors.inkSub,
          ),
          tooltip: _obscure ? '显示密码' : '隐藏密码',
        ),
      ),
    );
  }
}

class FieldLabel extends StatelessWidget {
  final String text;
  final bool optional;

  const FieldLabel(this.text, {super.key, this.optional = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7, top: 14),
      child: Row(
        children: <Widget>[
          Text(
            text,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.inkSub,
            ),
          ),
          if (optional)
            const Padding(
              padding: EdgeInsets.only(left: 6),
              child: Text(
                '（可不填）',
                style: TextStyle(fontSize: 13, color: AppColors.inkMuted),
              ),
            ),
        ],
      ),
    );
  }
}

void showAppSnack(BuildContext context, String message, {bool error = false}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? const Color(0xFF8C1D18) : AppColors.ink,
        duration: const Duration(seconds: 5),
      ),
    );
}

Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmText = '确定',
  String cancelText = '取消',
  bool danger = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        title,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
      ),
      content: Text(message, style: const TextStyle(fontSize: 17, height: 1.5)),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(
            cancelText,
            style: const TextStyle(fontSize: 17, color: AppColors.inkSub),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(
            confirmText,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: danger ? AppColors.red : AppColors.green,
            ),
          ),
        ),
      ],
    ),
  );
  return result == true;
}

class EmptyHint extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const EmptyHint({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle = '',
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 64, color: AppColors.borderStrong),
            const SizedBox(height: 14),
            Text(
              title,
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w700,
                color: AppColors.inkSub,
              ),
            ),
            if (subtitle.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 15,
                    color: AppColors.inkMuted,
                    height: 1.5,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 公共的编辑密码确认弹窗：保存修改/回礼前校验。
Future<bool> askEditPasswordDialog(BuildContext context) async {
  final app = AppScope.of(context);
  // 本次打开软件期间已经验证过编辑密码，就不再重复弹窗。
  if (app.editUnlocked) return true;
  final ctrl = TextEditingController();
  String? err;
  var checking = false;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) {
        Future<void> confirm() async {
          if (checking) return;
          if (ctrl.text.isEmpty) {
            setD(() => err = '请输入编辑密码');
            return;
          }
          setD(() {
            checking = true;
            err = null;
          });
          final ok = await app.verifyPassword('edit', ctrl.text);
          if (!ctx.mounted) return;
          if (ok) {
            Navigator.of(ctx).pop(true);
          } else {
            setD(() {
              checking = false;
              err = '编辑密码不正确';
            });
          }
        }

        return AlertDialog(
          title: const Text(
            '验证编辑密码',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text(
                '本次打开第一次保存前请输入编辑密码；验证后到关掉软件前都不用再输。',
                style: TextStyle(fontSize: 16, color: AppColors.inkSub),
              ),
              const SizedBox(height: 14),
              PasswordField(
                controller: ctrl,
                hint: '编辑密码',
                enabled: !checking,
                onSubmitted: (_) => confirm(),
              ),
              if (err != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    err!,
                    style: const TextStyle(
                      fontSize: 15,
                      color: AppColors.red,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: checking ? null : () => Navigator.of(ctx).pop(false),
              child: const Text(
                '取消',
                style: TextStyle(fontSize: 17, color: AppColors.inkSub),
              ),
            ),
            TextButton(
              onPressed: checking ? null : confirm,
              child: checking
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: AppColors.red,
                      ),
                    )
                  : const Text(
                      '确认',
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
  ctrl.dispose();
  return ok == true;
}

/// 名单翻页条：大按钮“上一页 / 下一页”，老人也好点。
class ListPager extends StatelessWidget {
  final int page;
  final int pageCount;
  final int pageSize;
  final int total;
  final ValueChanged<int> onPage;

  const ListPager({
    super.key,
    required this.page,
    required this.pageCount,
    required this.pageSize,
    required this.total,
    required this.onPage,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 8, 2, 4),
      child: Column(
        children: <Widget>[
          Text(
            '第 $page / $pageCount 页 · 每页 $pageSize 人 · 共 $total 人',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.inkSub,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: _PagerButton(
                  label: '上一页',
                  icon: Icons.chevron_left_rounded,
                  iconFirst: true,
                  primary: false,
                  enabled: page > 1,
                  onTap: () => onPage(page - 1),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _PagerButton(
                  label: '下一页',
                  icon: Icons.chevron_right_rounded,
                  iconFirst: false,
                  primary: true,
                  enabled: page < pageCount,
                  onTap: () => onPage(page + 1),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PagerButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool iconFirst;
  final bool primary;
  final bool enabled;
  final VoidCallback onTap;

  const _PagerButton({
    required this.label,
    required this.icon,
    required this.iconFirst,
    required this.primary,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = !enabled
        ? AppColors.border
        : (primary ? AppColors.red : AppColors.card);
    final fg = !enabled
        ? AppColors.inkMuted
        : (primary ? Colors.white : AppColors.ink);
    final children = <Widget>[
      Text(
        label,
        style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: fg),
      ),
      const SizedBox(width: 4),
      Icon(icon, size: 26, color: fg),
    ];
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: enabled ? onTap : null,
        child: Container(
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: !enabled
                  ? AppColors.border
                  : (primary ? AppColors.red : AppColors.border),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: iconFirst
                ? <Widget>[children[2], const SizedBox(width: 4), children[0]]
                : children,
          ),
        ),
      ),
    );
  }
}
