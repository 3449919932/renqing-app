import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../data/models.dart';
import 'album_screen.dart';
import 'done_list_screen.dart';
import 'due_list_screen.dart';
import 'edit_screen.dart';
import 'gift_list_screen.dart';
import 'import_export_screen.dart';
import 'reminders_screen.dart';
import 'people_screen.dart';
import 'recycle_screen.dart';
import 'review_screen.dart';
import 'settings_screen.dart';
import 'stats_screen.dart';
import 'update_dialog.dart';
import 'theme.dart';
import 'widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _rolePromptOpen = false;
  bool _startupRolePrompted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final app = AppScope.of(context);
      // 启动时静默检查一次更新，有新版本就在首页显示提示条。
      app.checkForUpdate(silent: true);
      // 启动时也自动同步一次，顺便核对管理员是否改了本机权限。
      _startupSync();
    });
  }

  Future<void> _startupSync() async {
    final app = AppScope.of(context);
    final ok = await app.refresh(silent: true);
    if (!mounted) return;
    _showRoleNotice(app);
    if (ok && app.editorUpgradeReady) {
      await _maybeOfferEditorUpgrade(app, startup: true);
    }
  }

  void _showRoleNotice(AppState app) {
    final notice = app.takeRoleChangeNotice();
    if (notice != null && mounted) {
      showAppSnack(context, notice);
    }
  }

  Future<void> _maybeOfferEditorUpgrade(
    AppState app, {
    bool startup = false,
  }) async {
    if (!app.editorUpgradeReady || _rolePromptOpen) return;
    if (startup && _startupRolePrompted) return;
    if (startup) _startupRolePrompted = true;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _rolePromptOpen = true;
    try {
      final applied = await showRoleUpgradeDialog(context, app);
      if (!mounted || applied != true) return;
      final ok = await app.refresh(silent: true);
      if (!mounted) return;
      showAppSnack(
        context,
        ok ? '已切换为编辑者，现在可以直接新增和修改记录了' : '已切换为编辑者；联网后再点同步',
      );
    } finally {
      _rolePromptOpen = false;
    }
  }

  String _dateLine() {
    final n = DateTime.now();
    const week = <String>['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
    return '${n.year}年${n.month}月${n.day}日 · ${week[n.weekday - 1]}';
  }

  Future<void> _doRefresh() async {
    final app = AppScope.of(context);
    if (app.syncing) return;
    final ok = await app.refresh();
    if (!mounted) return;
    _showRoleNotice(app);
    if (ok) {
      app.checkForUpdate(silent: true);
      final wasViewer = app.role == AppRole.viewer;
      await _maybeOfferEditorUpgrade(app);
      if (!mounted) return;
      if (wasViewer && app.role == AppRole.member) return;
      if (app.skippedPending > 0) {
        showAppSnack(
          context,
          '同步完成，但有 ${app.skippedPending} 个待审文件无法解密，已跳过（可能来自其他密钥的设备）',
        );
      } else {
        showAppSnack(context, '同步完成');
      }
    } else {
      if (app.hasConflict) {
        await showConflictDialog(context, app);
        return;
      }
      showAppSnack(context, '同步没成功，请检查网络后再点重试（详细原因在“设置 → 同步诊断”）', error: true);
    }
  }

  void _closeDrawerAndPush(Widget page) {
    Navigator.of(context).pop();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final dueCount = app.dueRecords.length;
    final doneCount = app.doneRecords.length;
    final giftCount = app.giftRecords.length;
    final dueTotal = app.stats.totalDue;
    final isAdmin = app.role == AppRole.admin;
    final canEdit = app.role == AppRole.admin || app.role == AppRole.member;
    final pendingUpload = app.pendingUploadCount;

    return Scaffold(
      key: _scaffoldKey,
      endDrawer: _buildDrawer(context, app),
      endDrawerEnableOpenDragGesture: false,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: '人情簿',
              leading: TopTextButton(
                label: '设置',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SettingsScreen(),
                  ),
                ),
              ),
              trailing: TopTextButton(
                label: '功能',
                onTap: () => _scaffoldKey.currentState?.openEndDrawer(),
              ),
            ),
            if (app.syncing)
              const LinearProgressIndicator(
                minHeight: 2,
                color: AppColors.red,
                backgroundColor: AppColors.border,
              ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.red,
                onRefresh: _doRefresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 34),
                  children: <Widget>[
                    Text(
                      _dateLine(),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.inkSub,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      '礼尚往来，记在心上',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        color: AppColors.ink,
                        letterSpacing: 1.0,
                      ),
                    ),
                    const SizedBox(height: 22),

                    if (app.hasConflict)
                      _NoticeBanner(
                        icon: Icons.warning_amber_rounded,
                        color: AppColors.red,
                        bg: AppColors.redSoft,
                        text: '云端账本被别的手机改过了，点这里选择保留本机还是使用云端',
                        actionLabel: '处理',
                        onTap: () => showConflictDialog(context, app),
                      ),
                    if (pendingUpload > 0)
                      _NoticeBanner(
                        icon: Icons.cloud_upload_outlined,
                        color: AppColors.amber,
                        bg: AppColors.amberSoft,
                        text: '待上传 $pendingUpload 条（已保存本机，没网也能看），点这里上传',
                        actionLabel: '上传',
                        onTap: _doRefresh,
                      ),
                    if (app.lastSyncError != null)
                      _NoticeBanner(
                        icon: Icons.cloud_off_outlined,
                        color: AppColors.red,
                        bg: AppColors.redSoft,
                        text: '上次同步没成功，点这里重试（详细原因在“设置 → 同步诊断”）',
                        actionLabel: '重试',
                        onTap: _doRefresh,
                      ),
                    if (isAdmin && app.pendingCount > 0)
                      _NoticeBanner(
                        icon: Icons.fact_check_outlined,
                        color: AppColors.amber,
                        bg: AppColors.amberSoft,
                        text: '有 ${app.pendingCount} 条修改等您审核，点这里去审核',
                        actionLabel: '去审核',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const ReviewScreen(),
                          ),
                        ),
                      ),

                    if (app.availableUpdate != null)
                      _NoticeBanner(
                        icon: Icons.system_update_alt_rounded,
                        color: AppColors.green,
                        bg: AppColors.greenSoft,
                        text:
                            '发现新版本 v${app.availableUpdate!.version}，点这里更新（数据不会丢）',
                        actionLabel: '去更新',
                        onTap: () =>
                            showUpdateDialog(context, app.availableUpdate!),
                      ),

                    if (app.editorUpgradeReady)
                      _NoticeBanner(
                        icon: Icons.person_add_alt_1_rounded,
                        color: AppColors.green,
                        bg: AppColors.greenSoft,
                        text: '管理员已将你设为编辑者，点这里启用编辑',
                        actionLabel: '去启用',
                        onTap: () => _maybeOfferEditorUpgrade(app),
                      ),

                    if (canEdit) ...<Widget>[
                      SizedBox(
                        width: double.infinity,
                        height: 64,
                        child: FilledButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const EditScreen(isNew: true),
                            ),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 30),
                          label: const Text(
                            '＋ 记一笔',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1,
                            ),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.red,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(64),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(22),
                            ),
                            elevation: 0,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                    ],

                    _HomeBigButton(
                      label: '待回礼',
                      sub: dueCount == 0
                          ? '没有待回礼的账'
                          : '还有 $dueCount 笔 · 共 ${fmtYuan(dueTotal)}',
                      icon: Icons.redeem_outlined,
                      colors: const <Color>[
                        AppColors.redLight,
                        AppColors.redDark,
                      ],
                      shadow: const Color(0x40A91F17),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const DueListScreen(),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 18),
                    _HomeBigButton(
                      label: '已回礼',
                      sub: doneCount == 0 ? '还没有结清的账' : '全部结清 $doneCount 笔',
                      icon: Icons.check_circle_outline,
                      colors: const <Color>[
                        AppColors.greenLight,
                        AppColors.greenDark,
                      ],
                      shadow: const Color(0x4020684B),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const DoneListScreen(),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 18),
                    _HomeBigButton(
                      label: '已送礼',
                      sub: giftCount == 0
                          ? '还没有多送或纯送礼'
                          : '多送 / 纯送礼 $giftCount 笔',
                      icon: Icons.card_giftcard_rounded,
                      colors: const <Color>[
                        Color(0xFFE9A23B),
                        Color(0xFFB36A12),
                      ],
                      shadow: const Color(0x40B36A12),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const GiftListScreen(),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 26),

                    Center(
                      child: Column(
                        children: <Widget>[
                          Text(
                            '本机身份：${app.config?.nickname ?? ''} · ${app.role.label}',
                            style: const TextStyle(
                              fontSize: 14,
                              color: AppColors.inkSub,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            app.lastSyncAt == null || app.lastSyncAt!.isEmpty
                                ? '尚未同步 · 下拉可刷新'
                                : '上次同步：${app.lastSyncAt!.substring(0, 16).replaceAll('T', ' ')} · 下拉可刷新',
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.inkMuted,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                Icons.lock_outline,
                                size: 13,
                                color: AppColors.inkMuted,
                              ),
                              SizedBox(width: 4),
                              Text(
                                '数据加密存放在自己的 Gitee 私有仓库',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (!canEdit) ...<Widget>[
                      const SizedBox(height: 12),
                      const Center(
                        child: Text(
                          '只读模式：可查看全部记录，不能新增或修改',
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.inkSub,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDrawer(BuildContext context, AppState app) {
    final isAdmin = app.role == AppRole.admin;
    final canEdit = app.role == AppRole.admin || app.role == AppRole.member;

    return Drawer(
      backgroundColor: AppColors.card,
      width: 306,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    '功能',
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.redSoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          app.role.label,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: AppColors.red,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          app.config?.nickname ?? '',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    app.config?.repoFull ?? '',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppColors.border),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 10,
                ),
                children: <Widget>[
                  if (canEdit)
                    _DrawerItem(
                      icon: Icons.add_circle_outline,
                      label: '新增记录',
                      onTap: () =>
                          _closeDrawerAndPush(const EditScreen(isNew: true)),
                    ),
                  _DrawerItem(
                    icon: Icons.photo_library_outlined,
                    label: '家庭相册',
                    onTap: () => _closeDrawerAndPush(const AlbumScreen()),
                  ),
                  _DrawerItem(
                    icon: Icons.people_alt_outlined,
                    label: '按人查看往来',
                    onTap: () => _closeDrawerAndPush(const PeopleScreen()),
                  ),
                  _DrawerItem(
                    icon: Icons.notifications_none_rounded,
                    label: canEdit ? '提醒（添加/查看）' : '提醒',
                    badge: app.reminders.length,
                    badgeMuted: true,
                    onTap: () => _closeDrawerAndPush(const RemindersScreen()),
                  ),
                  if (isAdmin)
                    _DrawerItem(
                      icon: Icons.fact_check_outlined,
                      label: '待审核',
                      badge: app.pendingCount,
                      onTap: () => _closeDrawerAndPush(const ReviewScreen()),
                    ),
                  if (app.role == AppRole.member)
                    _DrawerItem(
                      icon: Icons.outbox_outlined,
                      label: '待审核（删除/恢复）',
                      badge: app.outbox.length,
                      onTap: () => _closeDrawerAndPush(const ReviewScreen()),
                    ),
                  if (isAdmin)
                    _DrawerItem(
                      icon: Icons.delete_outline,
                      label: '回收站',
                      badge: app.deletedRecords.length,
                      badgeMuted: true,
                      onTap: () => _closeDrawerAndPush(const RecycleScreen()),
                    ),
                  _DrawerItem(
                    icon: Icons.bar_chart,
                    label: '统计',
                    onTap: () => _closeDrawerAndPush(const StatsScreen()),
                  ),
                  if (isAdmin)
                    _DrawerItem(
                      icon: Icons.import_export,
                      label: '导入导出',
                      onTap: () =>
                          _closeDrawerAndPush(const ImportExportScreen()),
                    ),
                  _DrawerItem(
                    icon: Icons.sync,
                    label: app.syncing ? '正在同步…' : '同步刷新',
                    onTap: () {
                      Navigator.of(context).pop();
                      _doRefresh();
                    },
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
              child: Text(
                isAdmin
                    ? '管理员可新增/编辑/审核/回收站/导入导出'
                    : app.role == AppRole.member
                    ? '编辑成员：可直接新增/修改；删除或恢复回收站记录需管理员审核'
                    : '只读访客：只能查看、听语音和同步刷新',
                style: const TextStyle(
                  fontSize: 13,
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

class _HomeBigButton extends StatelessWidget {
  final String label;
  final String sub;
  final IconData icon;
  final List<Color> colors;
  final Color shadow;
  final VoidCallback onTap;

  const _HomeBigButton({
    required this.label,
    required this.sub,
    required this.icon,
    required this.colors,
    required this.shadow,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 176,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(30),
        boxShadow: <BoxShadow>[
          BoxShadow(color: shadow, blurRadius: 26, offset: const Offset(0, 12)),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(30),
        child: InkWell(
          borderRadius: BorderRadius.circular(30),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              children: <Widget>[
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: Colors.white, size: 40),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        label,
                        style: const TextStyle(
                          fontSize: 48,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          letterSpacing: 4,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        sub,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: Colors.white.withValues(alpha: 0.9),
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  color: Colors.white.withValues(alpha: 0.85),
                  size: 24,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DrawerItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final int? badge;
  final bool badgeMuted;
  final VoidCallback onTap;

  const _DrawerItem({
    required this.icon,
    required this.label,
    this.badge,
    this.badgeMuted = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final showBadge = badge != null && badge! > 0;
    final isRed = !badgeMuted;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: <Widget>[
                Icon(icon, size: 26, color: AppColors.ink),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                ),
                if (showBadge)
                  Container(
                    constraints: const BoxConstraints(minWidth: 26),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: isRed ? AppColors.red : AppColors.inkSub,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      badge! > 99 ? '99+' : '$badge',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.chevron_right,
                  color: AppColors.inkMuted,
                  size: 22,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color bg;
  final String text;
  final String? actionLabel;
  final VoidCallback? onTap;

  const _NoticeBanner({
    required this.icon,
    required this.color,
    required this.bg,
    required this.text,
    this.actionLabel,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(icon, size: 19, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(
                      fontSize: 14,
                      color: color,
                      fontWeight: FontWeight.w700,
                      height: 1.4,
                    ),
                  ),
                ),
                if (actionLabel != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      actionLabel!,
                      style: TextStyle(
                        fontSize: 14,
                        color: color,
                        fontWeight: FontWeight.w900,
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


Future<void> showConflictDialog(BuildContext context, AppState app) async {
  final conf = app.conflict;
  if (conf == null) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      var busy = false;
      return StatefulBuilder(
        builder: (ctx, setState) {
          return AlertDialog(
            title: const Text('云端有新改动', style: TextStyle(fontWeight: FontWeight.w900)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '本机有 ${app.pendingUploadCount} 条修改还没上传；另一台手机已经更新了云端账本'
                    '（云端共 ${conf.remote.list.where((e) => !e.isDeleted).length} 条有效记录）。',
                    style: const TextStyle(fontSize: 16, height: 1.5),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    '请选择怎么处理（不会自动覆盖）：',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: busy
                        ? null
                        : () async {
                            setState(() => busy = true);
                            final err = await app.resolveConflictKeepLocal();
                            if (!ctx.mounted) return;
                            Navigator.of(ctx).pop();
                            if (err != null) {
                              showAppSnack(context, '上传失败：$err', error: true);
                            } else {
                              showAppSnack(context, '已保留本机修改并上传');
                            }
                          },
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.red,
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: const Text('保留本机修改（用本机覆盖云端）', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: busy
                        ? null
                        : () async {
                            setState(() => busy = true);
                            final err = await app.resolveConflictUseRemote();
                            if (!ctx.mounted) return;
                            Navigator.of(ctx).pop();
                            if (err != null) {
                              showAppSnack(context, '使用云端失败：$err', error: true);
                            } else {
                              showAppSnack(context, '已改用云端最新账本');
                            }
                          },
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: const Text('使用云端版本（放弃本机待上传修改）', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  ),
                  if (busy) ...<Widget>[
                    const SizedBox(height: 12),
                    const Center(child: CircularProgressIndicator()),
                  ],
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: busy ? null : () {
                  Navigator.of(ctx).pop();
                },
                child: const Text('先不处理'),
              ),
            ],
          );
        },
      );
    },
  );
}

Future<bool?> showRoleUpgradeDialog(BuildContext context, AppState app) async {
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
          if (pwdC.text.length < 4) {
            setD(() => err = '请输入至少 4 位的编辑密码');
            return;
          }
          setD(() {
            busy = true;
            err = null;
          });
          final e = await app.promoteToEditor(pwdC.text);
          if (!ctx.mounted) return;
          if (e != null) {
            setD(() {
              busy = false;
              err = e;
            });
            return;
          }
          Navigator.of(ctx).pop(true);
        }

        return AlertDialog(
          title: const Text(
            '管理员已把你设为编辑者',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text(
                  '你的 Gitee 账号现在已经可以编辑了。输入一次编辑密码就能直接新增、修改账本，不用退出账号，也不用重新填仓库地址、令牌和同步密钥。',
                  style: TextStyle(fontSize: 16, height: 1.5),
                ),
                const SizedBox(height: 12),
                PasswordField(
                  controller: pwdC,
                  hint: '编辑密码（管理员给的，至少 4 位）',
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
                '稍后再说',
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
                        color: AppColors.green,
                      ),
                    )
                  : const Text(
                      '启用编辑',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: AppColors.green,
                      ),
                    ),
            ),
          ],
        );
      },
    ),
  );
  pwdC.dispose();
  return done;
}
