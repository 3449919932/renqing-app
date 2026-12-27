import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/crypto.dart';
import '../core/native_bridge.dart';
import '../core/update_service.dart';
import '../data/models.dart';
import 'album_screen.dart';
import 'members_screen.dart';
import 'theme.dart';
import 'update_dialog.dart';
import 'widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  double? _rate;
  double? _pitch;

  Future<void> _previewSpeech() async {
    try {
      await NativeBridge.speak('你好，我是人情簿，这是现在的朗读声音');
    } catch (e) {
      if (mounted) {
        showAppSnack(context, '试听失败：${NativeBridge.friendlyError(e)}', error: true);
      }
    }
  }

  Future<void> _refresh() async {
    final app = AppScope.of(context);
    if (app.syncing) return;
    final ok = await app.refresh();
    if (!mounted) return;
    if (ok) {
      showAppSnack(context, '同步完成');
    } else {
      showAppSnack(context, app.lastSyncError ?? '同步失败', error: true);
    }
  }

  Future<void> _changePassword(AppState app, String kind, String title) async {
    final oldC = TextEditingController();
    final newC = TextEditingController();
    final confirmC = TextEditingController();
    String? err;
    var busy = false;
    final done = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          Future<void> submit() async {
            if (busy) return;
            if (newC.text.length < 4) {
              setD(() => err = '新密码至少 4 位');
              return;
            }
            if (newC.text != confirmC.text) {
              setD(() => err = '两次输入的新密码不一致');
              return;
            }
            setD(() {
              busy = true;
              err = null;
            });
            final msg = await app.changePassword(kind, oldC.text, newC.text);
            if (!ctx.mounted) return;
            if (msg == null) {
              Navigator.of(ctx).pop(true);
            } else {
              setD(() {
                busy = false;
                err = msg;
              });
            }
          }

          return AlertDialog(
            title: Text(
              title,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  PasswordField(controller: oldC, hint: '原密码', enabled: !busy),
                  const SizedBox(height: 10),
                  PasswordField(
                    controller: newC,
                    hint: '新密码（至少 4 位）',
                    enabled: !busy,
                  ),
                  const SizedBox(height: 10),
                  PasswordField(
                    controller: confirmC,
                    hint: '再输一次新密码',
                    enabled: !busy,
                    onSubmitted: (_) => submit(),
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
            ),
            actions: <Widget>[
              TextButton(
                onPressed: busy ? null : () => Navigator.of(ctx).pop(false),
                child: const Text(
                  '取消',
                  style: TextStyle(fontSize: 17, color: AppColors.inkSub),
                ),
              ),
              TextButton(
                onPressed: busy ? null : submit,
                child: busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: AppColors.red,
                        ),
                      )
                    : const Text(
                        '确认修改',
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
    oldC.dispose();
    newC.dispose();
    confirmC.dispose();
    if (done == true && mounted) {
      showAppSnack(context, '密码已更新，下次使用新密码');
    }
  }

  Future<void> _pickPageSize(AppState app) async {
    const options = <int>[10, 20, 30, 50, 100];
    final picked = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          '每页显示人数',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: options.map((n) {
            final selected = n == app.listPageSize;
            return ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '每页 $n 人',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: selected ? FontWeight.w900 : FontWeight.w600,
                  color: AppColors.ink,
                ),
              ),
              trailing: selected
                  ? const Icon(Icons.check_circle_rounded, color: AppColors.red)
                  : null,
              onTap: () => Navigator.of(ctx).pop(n),
            );
          }).toList(),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(
              '取消',
              style: TextStyle(fontSize: 17, color: AppColors.inkSub),
            ),
          ),
        ],
      ),
    );
    if (picked != null && mounted) {
      await app.setListPageSize(picked);
    }
  }

  Future<void> _exitApp() async {
    final ok = await showConfirmDialog(
      context,
      title: '退出人情簿？',
      message: '只是关闭软件，不会删除任何账目；下次打开直接进入首页。',
      confirmText: '退出',
    );
    if (ok != true || !mounted) return;
    await NativeBridge.exitApp();
  }

  Future<void> _logoutAccount() async {
    final app = AppScope.of(context);
    if (!app.hasLogoutPassword) {
      showAppSnack(context, '这台手机是旧版配置，还没有设置退出密码；请先“重置本机配置”再重新配置', error: true);
      return;
    }
    final pwdC = TextEditingController();
    String? err;
    var busy = false;
    final done = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          Future<void> submit() async {
            if (busy) return;
            if (pwdC.text.isEmpty) {
              setD(() => err = '请输入回收站密码');
              return;
            }
            setD(() {
              busy = true;
              err = null;
            });
            final ok = await app.verifyLogoutPassword(pwdC.text);
            if (!ctx.mounted) return;
            if (!ok) {
              setD(() {
                busy = false;
                err = '回收站密码不正确';
              });
              return;
            }
            Navigator.of(ctx).pop(true);
          }

          final dirty = app.cache?.dirty ?? false;
          return AlertDialog(
            title: const Text(
              '退出账号？',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    dirty
                        ? '注意：本机还有没同步的修改，退出后会丢失。\n\n退出后回到首次配置页，清除本机令牌、同步密钥和缓存；Gitee 仓库里的账本不会被删除。\n\n请输入回收站密码确认：'
                        : '退出后回到首次配置页，清除本机令牌、同步密钥和缓存；Gitee 仓库里的账本不会被删除。\n\n请输入回收站密码确认：',
                    style: const TextStyle(fontSize: 16, height: 1.5),
                  ),
                  const SizedBox(height: 12),
                  PasswordField(
                    controller: pwdC,
                    hint: '回收站密码',
                    enabled: !busy,
                    onSubmitted: (_) => submit(),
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
            ),
            actions: <Widget>[
              TextButton(
                onPressed: busy ? null : () => Navigator.of(ctx).pop(false),
                child: const Text(
                  '取消',
                  style: TextStyle(fontSize: 17, color: AppColors.inkSub),
                ),
              ),
              TextButton(
                onPressed: busy ? null : submit,
                child: busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: AppColors.red,
                        ),
                      )
                    : const Text(
                        '确认退出',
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
    pwdC.dispose();
    if (done == true && mounted) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      await app.resetLocal();
    }
  }

  Future<void> _reset() async {
    final app = AppScope.of(context);
    final ok = await showConfirmDialog(
      context,
      title: '重置本机配置？',
      message: '将清除这台手机的密码、Gitee 令牌、同步密钥和本地缓存，需要重新走首次配置。\n\n仓库里的加密数据不会被删除；用同一个同步密钥重新连接后，数据会重新拉回来。如果本机有还没同步的修改，会丢失。',
      confirmText: '重置本机',
      danger: true,
    );
    if (ok != true || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    await app.resetLocal();
  }

  Future<void> _editUpdateUrl(AppState app) async {
    final ctrl = TextEditingController(text: app.config?.updateUrl ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          '自定义更新源（可选）',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text(
              '留空就用 GitHub 官方发布页检查更新。\n如果家人手机打不开 GitHub，可以在这里填 Gitee 上的 latest.json 地址。',
              style: TextStyle(
                fontSize: 14.5,
                color: AppColors.inkSub,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.url,
              style: const TextStyle(fontSize: 15),
              decoration: const InputDecoration(
                hintText: 'https://gitee.com/…/raw/master/latest.json',
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消', style: TextStyle(fontSize: 17)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              '保存',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
    final text = ctrl.text.trim();
    ctrl.dispose();
    if (ok == true) {
      await app.setUpdateUrl(text);
      if (mounted) {
        showAppSnack(context, text.isEmpty ? '已恢复默认更新源' : '已保存自定义更新源');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final cfg = app.config;
    final role = app.role;
    final fp = app.keyBytes == null
        ? '—'
        : CryptoService.keyFingerprint(app.keyBytes!);
    final dirty = app.cache?.dirty ?? false;
    final branch = (cfg?.mainBranch ?? '').isEmpty
        ? '未探测（同步后自动识别）'
        : cfg!.mainBranch;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: '设置',
              leading: BackTextButton(onTap: () => Navigator.of(context).pop()),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 40),
                children: <Widget>[
                  const _SectionLabel('本机身份'),
                  AppCard(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                    child: Column(
                      children: <Widget>[
                        _InfoRow(
                          label: '身份',
                          value: '${cfg?.nickname ?? ''} · ${role.label}',
                        ),
                        _InfoRow(label: '仓库', value: cfg?.repoFull ?? ''),
                        _InfoRow(label: '正式分支', value: branch),
                        _InfoRow(label: '同步密钥指纹', value: fp),
                        _InfoRow(label: '软件版本', value: kAppVersion, last: true),
                      ],
                    ),
                  ),

                  const _SectionLabel('家庭共享'),
                  AppCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Column(
                      children: <Widget>[
                        _Tile(
                          icon: Icons.photo_library_outlined,
                          title: '家庭相册',
                          subtitle: role == AppRole.viewer
                              ? '查看全家共享的照片和短视频（只读）'
                              : '上传照片/短视频，设置容量上限和自动清理',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const AlbumScreen(),
                            ),
                          ),
                        ),
                        if (role == AppRole.admin)
                          _Tile(
                            icon: Icons.manage_accounts_outlined,
                            title: '成员管理',
                            subtitle: '直接切换编辑者 / 只读，不用去 Gitee 网页',
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const MembersScreen(),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),

                  if (role == AppRole.admin) ...<Widget>[
                    const _SectionLabel('密码（由管理员统一设置）'),
                    AppCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Column(
                        children: <Widget>[
                          _Tile(
                            icon: Icons.edit_outlined,
                            title: '修改编辑密码',
                            subtitle: '本次打开验证一次即可；编辑成员用你告诉的密码',
                            onTap: () => _changePassword(app, 'edit', '修改编辑密码'),
                          ),
                          _Tile(
                            icon: Icons.delete_outline,
                            title: '修改回收站密码',
                            subtitle: '恢复/彻底删除时验证，只有管理员有',
                            onTap: () =>
                                _changePassword(app, 'recycle', '修改回收站密码'),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const _SectionLabel('名单显示'),
                  AppCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Column(
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            children: <Widget>[
                              const Icon(
                                Icons.view_list_rounded,
                                size: 24,
                                color: AppColors.ink,
                              ),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      '名单分页',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.ink,
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      '人多时每页显示固定人数，点“下一页”翻页；关闭后一直往下滑',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: AppColors.inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: app.listPaging,
                                onChanged: (v) => app.setListPaging(v),
                                activeThumbColor: AppColors.red,
                              ),
                            ],
                          ),
                        ),
                        if (app.listPaging)
                          _Tile(
                            icon: Icons.format_list_numbered_rounded,
                            title: '每页显示人数',
                            subtitle: '当前每页 ${app.listPageSize} 人，点这里修改',
                            onTap: () => _pickPageSize(app),
                          ),
                      ],
                    ),
                  ),

                  const _SectionLabel('语音朗读'),
                  AppCard(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
                    child: Builder(
                      builder: (context) {
                        final app = AppScope.of(context);
                        final cfg = app.config;
                        final rate = _rate ?? cfg?.speechRate ?? 1.0;
                        final pitch = _pitch ?? cfg?.speechPitch ?? 1.0;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Text('语速：${rate.toStringAsFixed(2)}（慢 0.6 — 快 1.4）',
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                            Slider(
                              value: rate.clamp(0.6, 1.4),
                              min: 0.6,
                              max: 1.4,
                              divisions: 16,
                              activeColor: AppColors.red,
                              label: rate.toStringAsFixed(2),
                              onChanged: (v) {
                                setState(() => _rate = v);
                              },
                              onChangeEnd: (v) async {
                                await app.setSpeechStyle(rate: v);
                                await _previewSpeech();
                              },
                            ),
                            Text('音高：${pitch.toStringAsFixed(2)}（低沉 0.8 — 清亮 1.2）',
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                            Slider(
                              value: pitch.clamp(0.8, 1.2),
                              min: 0.8,
                              max: 1.2,
                              divisions: 8,
                              activeColor: AppColors.red,
                              label: pitch.toStringAsFixed(2),
                              onChanged: (v) {
                                setState(() => _pitch = v);
                              },
                              onChangeEnd: (v) async {
                                await app.setSpeechStyle(pitch: v);
                                await _previewSpeech();
                              },
                            ),
                            OutlinedButton.icon(
                              onPressed: _previewSpeech,
                              icon: const Icon(Icons.volume_up_rounded),
                              label: const Text('试听现在的朗读声音', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                            ),
                            const SizedBox(height: 6),
                            const Text('只保存在这台手机，所有朗读（点头像、听名字找人、当前语音）统一生效。',
                                style: TextStyle(fontSize: 13, color: AppColors.inkSub)),
                          ],
                        );
                      },
                    ),
                  ),

                  const _SectionLabel('软件更新'),
                  AppCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Column(
                      children: <Widget>[
                        _Tile(
                          icon: Icons.system_update_alt_rounded,
                          title: app.checkingUpdate ? '正在检查更新…' : '检查更新',
                          subtitle: app.updateError != null
                              ? '上次检查失败：${app.updateError}'
                              : '当前版本 v$kAppVersion，点这里看看有没有新版本',
                          onTap: app.checkingUpdate
                              ? null
                              : () =>
                                    checkUpdateAndPrompt(context, manual: true),
                        ),
                        if (role == AppRole.admin)
                          _Tile(
                            icon: Icons.link_rounded,
                            title: '自定义更新源',
                            subtitle: (cfg?.updateUrl ?? '').isEmpty
                                ? '当前：Gitee/官方默认更新源（带发布签名校验）'
                                : cfg!.updateUrl,
                            onTap: () => _editUpdateUrl(app),
                          ),
                      ],
                    ),
                  ),

                  const _SectionLabel('同步'),
                  AppCard(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _InfoRow(label: '正式库版本', value: 'v${app.main.version}'),
                        _InfoRow(
                          label: '记录数',
                          value:
                              '${app.main.list.where((r) => !r.isDeleted).length} 条有效 / ${app.deletedRecords.length} 条回收站',
                        ),
                        _InfoRow(
                          label: '上次同步',
                          value:
                              app.lastSyncAt == null || app.lastSyncAt!.isEmpty
                              ? '尚未同步'
                              : app.lastSyncAt!
                                    .substring(0, 16)
                                    .replaceAll('T', ' '),
                        ),
                        _InfoRow(
                          label: '本机状态',
                          value: dirty ? '有修改未推送' : '已同步',
                          last: app.lastSyncError == null,
                        ),
                        if (app.lastSyncError != null)
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.redSoft,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '同步诊断：${app.lastSyncError}',
                              style: const TextStyle(
                                fontSize: 14,
                                color: AppColors.red,
                                fontWeight: FontWeight.w700,
                                height: 1.4,
                              ),
                            ),
                          ),
                        if (app.localDataWarning != null)
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.amberSoft,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              app.localDataWarning!,
                              style: const TextStyle(
                                fontSize: 14,
                                color: AppColors.amber,
                                fontWeight: FontWeight.w700,
                                height: 1.4,
                              ),
                            ),
                          ),
                        const SizedBox(height: 6),
                        GradientButton(
                          label: app.syncing ? '正在同步…' : '立即同步刷新',
                          icon: Icons.sync,
                          busy: app.syncing,
                          height: 52,
                          fontSize: 19,
                          colors: const <Color>[
                            AppColors.redLight,
                            AppColors.redDark,
                          ],
                          onPressed: app.syncing ? null : _refresh,
                        ),
                      ],
                    ),
                  ),

                  const _SectionLabel('本机操作'),
                  AppCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Column(
                      children: <Widget>[
                        _Tile(
                          icon: Icons.exit_to_app_rounded,
                          title: '退出人情簿',
                          subtitle: '关闭软件，不删除任何账目',
                          onTap: _exitApp,
                        ),
                        _Tile(
                          icon: Icons.logout_rounded,
                          title: '退出账号',
                          subtitle: '回到首次配置页，需要输入回收站密码',
                          titleColor: AppColors.red,
                          onTap: _logoutAccount,
                        ),
                        _Tile(
                          icon: Icons.restart_alt,
                          title: '重置本机配置',
                          subtitle: '清除本机令牌与缓存，重新配置',
                          titleColor: AppColors.red,
                          onTap: _reset,
                        ),
                      ],
                    ),
                  ),

                  const Padding(
                    padding: EdgeInsets.fromLTRB(6, 18, 6, 0),
                    child: Text(
                      '说明：\n'
                      '· 账本数据用同步密钥做 AES-256-GCM 加密后再存进 Gitee 私有仓库；仓库里只有密文，别人（包括 Git 历史）看不到明文。\n'
                      '· 本机密码只保存 Argon2id 哈希，不保存明文。\n'
                      '· 正式分支（main.json）管理员和编辑成员都能直接编辑；只有删除记录、从回收站恢复需要管理员审核。\n'
                      '· 只读设备的观察者令牌只能读，不能写。\n'
                      '· 本机缓存、自动备份、待提交队列和导出的备份文件都用同步密钥再次做了 AES-256-GCM 加密；令牌只存系统安全存储，不再降级存明文文件。\n'
                      '· 查看密码已取消，打开 App 直接进入；编辑密码和回收站密码由管理员统一设置。\n'
                      '· 家庭相册的删除/清理限制只在 App 内防误删，编辑者在 Gitee 仓库仍有写权限，不能当成服务端安全隔离。\n'
                      '· 编辑密码每次打开软件只需验证一次，关掉软件重新打开后才需要再输。\n'
                      '· 遇到同步失败时，上面“本机状态”下方会显示具体原因，截图发给管理员即可。',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.inkSub,
                        height: 1.6,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;

  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 18, 6, 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w800,
          color: AppColors.inkSub,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final bool last;

  const _InfoRow({required this.label, required this.value, this.last = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 15,
                color: AppColors.inkSub,
                fontWeight: FontWeight.w700,
                height: 1.45,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 16,
                color: AppColors.ink,
                fontWeight: FontWeight.w700,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color? titleColor;
  final VoidCallback? onTap;

  const _Tile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.titleColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 24, color: titleColor ?? AppColors.ink),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: titleColor ?? AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right,
                color: AppColors.inkMuted,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
