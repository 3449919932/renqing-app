import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../sync/gitee_client.dart';
import 'theme.dart';
import 'widgets.dart';

/// 管理员在 App 内修改仓库成员权限（编辑者 / 只读）。
class MembersScreen extends StatefulWidget {
  const MembersScreen({super.key});

  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  bool _working = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.of(context).loadMembers();
    });
  }

  Future<void> _toggle(GiteeMember m, bool editor) async {
    final app = AppScope.of(context);
    if (_working) return;
    final target = editor ? '编辑者' : '只读';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          '把 ${m.login} 改为$target？',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        content: Text(
          editor
              ? '修改后，对方重新打开或刷新 App 会自动识别为编辑者；第一次需要输入一次编辑密码即可直接新增和修改。'
              : '修改后，对方重新打开或刷新 App 会自动变成只读，只能查看和听语音。',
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
              '确认修改',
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
    setState(() => _working = true);
    final err = await app.setMemberPermission(m, editor: editor);
    if (!mounted) return;
    setState(() => _working = false);
    if (err != null) {
      showAppSnack(context, err, error: true);
    } else {
      showAppSnack(
        context,
        '已将 ${m.login} 改为$target，请让对方重新打开或刷新 App',
      );
    }
  }

  Future<void> _addMember() async {
    final c = TextEditingController();
    var editor = true;
    final username = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text(
            '添加成员',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text(
                '填写对方的 Gitee 用户名（登录名，不是昵称）',
                style: TextStyle(fontSize: 14.5, color: AppColors.inkSub),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: c,
                autofocus: true,
                decoration: const InputDecoration(hintText: '例如 dafeiyu_x'),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: ChoiceChip(
                      label: const Text('编辑者', style: TextStyle(fontSize: 15)),
                      selected: editor,
                      onSelected: (_) => setD(() => editor = true),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ChoiceChip(
                      label: const Text('只读', style: TextStyle(fontSize: 15)),
                      selected: !editor,
                      onSelected: (_) => setD(() => editor = false),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                '添加后对方可能需要在自己的 Gitee 里确认邀请，然后重进 App。',
                style: TextStyle(fontSize: 13, color: AppColors.inkMuted),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消', style: TextStyle(fontSize: 17)),
            ),
            TextButton(
              onPressed: () {
                final v = c.text.trim();
                if (v.isNotEmpty) Navigator.of(ctx).pop(v);
              },
              child: const Text(
                '添加',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppColors.red,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    c.dispose();
    if (username == null || !mounted) return;
    final app = AppScope.of(context);
    setState(() => _working = true);
    final err = await app.setMemberPermission(
      GiteeMember(login: username),
      editor: editor,
    );
    if (!mounted) return;
    setState(() => _working = false);
    if (err != null) {
      showAppSnack(context, err, error: true);
    } else {
      showAppSnack(
        context,
        '已提交 $username 为${editor ? '编辑者' : '只读'}；如果对方还没加入仓库，需先在 Gitee 确认邀请',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (app.role != AppRole.admin) {
      return Scaffold(
        body: SafeArea(
          child: Column(
            children: <Widget>[
              AppTopBar(
                title: '成员管理',
                leading: BackTextButton(
                  onTap: () => Navigator.of(context).pop(),
                ),
              ),
              const Expanded(
                child: Center(
                  child: Text(
                    '只有管理员可以管理成员',
                    style: TextStyle(fontSize: 18, color: AppColors.inkSub),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: '成员管理',
              leading: BackTextButton(onTap: () => Navigator.of(context).pop()),
              trailing: TopTextButton(
                label: app.membersLoading ? '加载中' : '刷新',
                onTap: app.membersLoading ? null : () => app.loadMembers(),
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.red,
                onRefresh: () => app.loadMembers(),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 36),
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.amberSoft,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Text(
                        '点开关直接修改对方的 Gitee 仓库权限，不用再去 Gitee 网页。改完让对方重新打开或刷新 App 就会自动生效；仓库管理员不能在 App 里降级。',
                        style: TextStyle(
                          fontSize: 14.5,
                          color: AppColors.amber,
                          height: 1.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (app.membersError != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.redSoft,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          '成员列表加载失败：${app.membersError}',
                          style: const TextStyle(
                            fontSize: 15,
                            color: AppColors.red,
                            fontWeight: FontWeight.w700,
                            height: 1.45,
                          ),
                        ),
                      ),
                    if (app.membersLoading && app.members.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 40),
                        child: Center(
                          child: CircularProgressIndicator(color: AppColors.red),
                        ),
                      ),
                    ...app.members.map((m) {
                      final isAdmin = m.canAdmin;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: AppCard(
                          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                          child: Row(
                            children: <Widget>[
                              CircleAvatar(
                                radius: 23,
                                backgroundColor: isAdmin
                                    ? AppColors.redSoft
                                    : (m.canPush
                                          ? AppColors.greenSoft
                                          : AppColors.amberSoft),
                                child: Text(
                                  m.login.isEmpty
                                      ? '?'
                                      : m.login
                                            .substring(0, 1)
                                            .toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w900,
                                    color: isAdmin
                                        ? AppColors.red
                                        : (m.canPush
                                              ? AppColors.green
                                              : AppColors.amber),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      m.name.isNotEmpty
                                          ? '${m.name}（${m.login}）'
                                          : m.login,
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      isAdmin ? '仓库管理员' : m.permissionLabel,
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                        color: isAdmin
                                            ? AppColors.red
                                            : (m.canPush
                                                  ? AppColors.green
                                                  : AppColors.inkSub),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (isAdmin)
                                const Padding(
                                  padding: EdgeInsets.only(right: 10),
                                  child: Text(
                                    '不可修改',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: AppColors.inkMuted,
                                    ),
                                  ),
                                )
                              else
                                Switch(
                                  value: m.canPush,
                                  onChanged: _working || app.membersLoading
                                      ? null
                                      : (v) => _toggle(m, v),
                                  activeThumbColor: AppColors.red,
                                ),
                            ],
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _working ? null : _addMember,
                      icon: const Icon(Icons.person_add_alt_1_rounded),
                      label: const Text(
                        '添加新成员',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        foregroundColor: AppColors.red,
                      ),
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