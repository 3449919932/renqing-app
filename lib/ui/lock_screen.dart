import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'widgets.dart';

class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _pwd = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _pwd.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final pwd = _pwd.text;
    if (pwd.isEmpty) {
      setState(() => _error = '请输入查看密码');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final app = AppScope.of(context);
    try {
      final ok = await app.unlock(pwd);
      if (!mounted) return;
      if (!ok) {
        setState(() {
          _error = '密码不对，请再试一次';
          _busy = false;
        });
      } else {
        _pwd.clear();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '解锁失败：$e';
          _busy = false;
        });
      }
    }
  }

  Future<void> _reset() async {
    final ok = await showConfirmDialog(
      context,
      title: '重新配置本机？',
      message:
          '只会清除这台手机上的密码、令牌和本地缓存，需要重新填写配置。\n\n仓库里的加密数据不会被删除，用正确的同步密钥重新连接后就能看到。',
      confirmText: '重新配置',
      danger: true,
    );
    if (ok == true && mounted) {
      await AppScope.of(context).resetLocal();
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final cfg = app.config;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 104,
                  height: 104,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: <Color>[AppColors.redLight, AppColors.redDark],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(30),
                    boxShadow: const <BoxShadow>[
                      BoxShadow(
                        color: Color(0x33A91F17),
                        blurRadius: 24,
                        offset: Offset(0, 10),
                      ),
                    ],
                  ),
                  child: const Center(
                    child: Text(
                      '情',
                      style: TextStyle(
                        fontSize: 54,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                const Text(
                  '人情簿',
                  style: TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w900,
                    color: AppColors.ink,
                    letterSpacing: 4,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  '家里的礼尚往来，都记在这里',
                  style: TextStyle(fontSize: 17, color: AppColors.inkSub),
                ),
                const SizedBox(height: 38),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    children: <Widget>[
                      const Text(
                        '请输入查看密码',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 14),
                      PasswordField(
                        controller: _pwd,
                        hint: '查看密码',
                        enabled: !_busy,
                        onSubmitted: (_) => _unlock(),
                      ),
                      const SizedBox(height: 14),
                      GradientButton(
                        label: '进入',
                        busy: _busy,
                        colors: const <Color>[
                          AppColors.redLight,
                          AppColors.redDark,
                        ],
                        onPressed: _busy ? null : _unlock,
                      ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            _error!,
                            style: const TextStyle(
                              fontSize: 16,
                              color: AppColors.red,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 26),
                if (cfg != null)
                  Text(
                    '本机：${cfg.nickname} · ${cfg.role.label}\n仓库：${cfg.owner}/${cfg.repo}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.inkMuted,
                      height: 1.6,
                    ),
                  ),
                const SizedBox(height: 18),
                TextButton(
                  onPressed: _busy ? null : _reset,
                  child: const Text(
                    '重新配置本机',
                    style: TextStyle(
                      fontSize: 15,
                      color: AppColors.inkSub,
                      decoration: TextDecoration.underline,
                    ),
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
