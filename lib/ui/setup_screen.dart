import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/crypto.dart';
import '../data/models.dart';
import 'theme.dart';
import 'widgets.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _nickname = TextEditingController();
  final _repo = TextEditingController();
  final _token = TextEditingController();
  final _syncKey = TextEditingController();
  final _viewPwd = TextEditingController();
  final _editPwd = TextEditingController();
  final _recyclePwd = TextEditingController();
  AppRole _role = AppRole.admin;
  bool _busy = false;
  bool _showToken = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ensureGeneratedKey();
  }

  @override
  void dispose() {
    _nickname.dispose();
    _repo.dispose();
    _token.dispose();
    _syncKey.dispose();
    _viewPwd.dispose();
    _editPwd.dispose();
    _recyclePwd.dispose();
    super.dispose();
  }

  void _ensureGeneratedKey() {
    if (_syncKey.text.trim().isEmpty) {
      _syncKey.text = CryptoService.generateSyncKey();
    }
  }

  List<String>? _parseRepo() {
    var s = _repo.text.trim();
    s = s.replaceAll('https://', '').replaceAll('http://', '');
    if (s.startsWith('gitee.com/')) s = s.substring('gitee.com/'.length);
    s = s.replaceAll(RegExp(r'\.git$'), '');
    s = s.replaceAll(RegExp(r'/+$'), '');
    final parts = s.split('/').where((e) => e.isNotEmpty).toList();
    if (parts.length < 2) return null;
    return <String>[parts[0], parts[1]];
  }

  Future<void> _pasteKey() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      showAppSnack(context, '剪贴板里没有内容', error: true);
      return;
    }
    _syncKey.text = text;
    setState(() {});
  }

  Future<void> _submit() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _error = null);

    final app = AppScope.of(context);
    final parts = _parseRepo();
    if (parts == null) {
      setState(() => _error = '仓库地址填成 “用户名/仓库名”，例如 zhangsan/renqing-data（不用带 https://）');
      return;
    }
    if (_token.text.trim().isEmpty) {
      setState(() => _error = '请填写 Gitee 私人令牌');
      return;
    }
    if (_syncKey.text.trim().isEmpty) {
      setState(() => _error = '请填写同步密钥；管理员可点“生成”');
      return;
    }
    if (_viewPwd.text.length < 4) {
      setState(() => _error = '查看密码至少 4 位');
      return;
    }
    if (_role != AppRole.viewer && _editPwd.text.length < 4) {
      setState(() => _error = '编辑密码至少 4 位');
      return;
    }
    if (_role == AppRole.admin && _recyclePwd.text.length < 4) {
      setState(() => _error = '回收站密码至少 4 位');
      return;
    }

    setState(() => _busy = true);
    try {
      final err = await app.completeSetup(
        role: _role,
        nickname: _nickname.text,
        owner: parts[0],
        repo: parts[1],
        giteeToken: _token.text,
        syncKeyRaw: _syncKey.text,
        viewPassword: _viewPwd.text,
        editPassword: _role == AppRole.viewer ? '' : _editPwd.text,
        recyclePassword: _role == AppRole.admin ? _recyclePwd.text : '',
      );
      if (!mounted) return;
      if (err != null) {
        setState(() => _error = err);
      }
      // 成功时根组件会依据 AppState.phase 自动切到首页
    } catch (e) {
      if (mounted) setState(() => _error = '配置失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _roleDesc(AppRole r) {
    switch (r) {
      case AppRole.admin:
        return '本机所有者：可新增、编辑、审核、回收站、导入导出';
      case AppRole.member:
        return '可新增、编辑、申请删除，改动先提交给管理员审核';
      case AppRole.viewer:
        return '只能查看和同步刷新，不能做任何修改';
    }
  }

  @override
  Widget build(BuildContext context) {
    final kb = CryptoService.parseSyncKey(_syncKey.text);
    final fp = kb == null ? null : CryptoService.keyFingerprint(kb);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: <Widget>[
            const AppTopBar(title: '人情簿'),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const Text(
                      '首次使用 · 本机配置',
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: AppColors.ink),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      '所有配置只保存在这台手机上；仓库里只放加密后的数据。',
                      style: TextStyle(fontSize: 15, color: AppColors.inkSub, height: 1.5),
                    ),
                    const SizedBox(height: 18),

                    const FieldLabel('这台手机的身份'),
                    Column(
                      children: AppRole.values.map((r) {
                        final selected = _role == r;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: _busy
                                ? null
                                : () {
                                    setState(() {
                                      _role = r;
                                      if (r == AppRole.admin && _syncKey.text.trim().isEmpty) {
                                        _ensureGeneratedKey();
                                      }
                                    });
                                  },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                              decoration: BoxDecoration(
                                color: selected ? AppColors.redSoft : AppColors.card,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: selected ? AppColors.red : AppColors.border,
                                  width: selected ? 1.8 : 1,
                                ),
                              ),
                              child: Row(
                                children: <Widget>[
                                  Icon(
                                    selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                                    color: selected ? AppColors.red : AppColors.inkMuted,
                                    size: 24,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(r.label, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                                        const SizedBox(height: 3),
                                        Text(_roleDesc(r), style: const TextStyle(fontSize: 14, color: AppColors.inkSub, height: 1.4)),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),

                    const FieldLabel('本机称呼'),
                    TextField(
                      controller: _nickname,
                      enabled: !_busy,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                      decoration: const InputDecoration(hintText: '例如：爸爸 / 小明（审核时会显示提交人）'),
                    ),

                    const FieldLabel('Gitee 仓库地址'),
                    TextField(
                      controller: _repo,
                      enabled: !_busy,
                      autocorrect: false,
                      keyboardType: TextInputType.url,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                      decoration: const InputDecoration(hintText: '用户名/仓库名，例如 zhangsan/renqing-data'),
                    ),

                    const FieldLabel('Gitee 私人令牌'),
                    TextField(
                      controller: _token,
                      enabled: !_busy,
                      obscureText: !_showToken,
                      autocorrect: false,
                      enableSuggestions: false,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                      decoration: InputDecoration(
                        hintText: '只读/私有令牌（projects 权限即可）',
                        suffixIcon: IconButton(
                          onPressed: () => setState(() => _showToken = !_showToken),
                          icon: Icon(_showToken ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: AppColors.inkSub),
                        ),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.only(top: 6, left: 2),
                      child: Text(
                        '只读设备请填观察者账号的令牌；令牌只存本机，不会上传到任何地方。',
                        style: TextStyle(fontSize: 13, color: AppColors.inkMuted, height: 1.4),
                      ),
                    ),

                    const FieldLabel('同步密钥（多台手机要完全一致）'),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: TextField(
                            controller: _syncKey,
                            enabled: !_busy,
                            autocorrect: false,
                            enableSuggestions: false,
                            maxLines: 2,
                            minLines: 1,
                            onChanged: (_) => setState(() {}),
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 0.3),
                            decoration: const InputDecoration(hintText: '把管理员生成的同步密钥粘贴到这里'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          children: <Widget>[
                            OutlinedButton(
                              onPressed: _busy
                                  ? null
                                  : () {
                                      setState(() => _syncKey.text = CryptoService.generateSyncKey());
                                    },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.ink,
                                side: const BorderSide(color: AppColors.border),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              child: const Text('生成', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton(
                              onPressed: _busy ? null : _pasteKey,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.ink,
                                side: const BorderSide(color: AppColors.border),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              child: const Text('粘贴', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 8, left: 2),
                      child: Row(
                        children: <Widget>[
                          if (fp != null) ...<Widget>[
                            const Icon(Icons.check_circle, color: AppColors.green, size: 17),
                            const SizedBox(width: 5),
                            Text('密钥指纹 $fp', style: const TextStyle(fontSize: 14, color: AppColors.green, fontWeight: FontWeight.w700)),
                          ] else
                            const Text('密钥格式不正确（需要 32 字节 base64 文本）', style: TextStyle(fontSize: 14, color: AppColors.red, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.only(top: 4, left: 2),
                      child: Text(
                        '· 管理员：点“生成”后，把整串密钥通过微信/当面发给其他手机粘贴。\n· 编辑成员/只读访客：直接粘贴管理员给的同一串密钥。每台设备核对指纹一致再保存。',
                        style: TextStyle(fontSize: 13, color: AppColors.inkMuted, height: 1.5),
                      ),
                    ),

                    const FieldLabel('查看密码（打开软件用）'),
                    PasswordField(controller: _viewPwd, hint: '至少 4 位，例如 2002', enabled: !_busy),

                    if (_role != AppRole.viewer) ...<Widget>[
                      const FieldLabel('编辑密码（保存修改时用）'),
                      PasswordField(controller: _editPwd, hint: '至少 4 位，例如 1234', enabled: !_busy),
                    ],
                    if (_role == AppRole.admin) ...<Widget>[
                      const FieldLabel('回收站密码（恢复/彻底删除时用）'),
                      PasswordField(controller: _recyclePwd, hint: '至少 4 位', enabled: !_busy),
                    ],

                    if (_error != null)
                      Container(
                        margin: const EdgeInsets.only(top: 16),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(color: AppColors.redSoft, borderRadius: BorderRadius.circular(14)),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Icon(Icons.error_outline, color: AppColors.red, size: 20),
                            const SizedBox(width: 8),
                            Expanded(child: Text(_error!, style: const TextStyle(fontSize: 15, color: AppColors.red, height: 1.45, fontWeight: FontWeight.w600))),
                          ],
                        ),
                      ),

                    const SizedBox(height: 22),
                    GradientButton(
                      label: '完成配置并连接',
                      icon: Icons.link,
                      busy: _busy,
                      colors: const <Color>[AppColors.redLight, AppColors.redDark],
                      onPressed: _busy ? null : _submit,
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      '提示：管理员第一次完成配置时，会自动在仓库创建加密的 data/main.json 和 pending 分支；其他手机用同一个仓库和同步密钥即可看到同一本账。',
                      style: TextStyle(fontSize: 13, color: AppColors.inkMuted, height: 1.5),
                    ),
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