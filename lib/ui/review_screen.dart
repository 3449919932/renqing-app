import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../data/models.dart';
import '../domain/ledger.dart';
import 'theme.dart';
import 'widgets.dart';

class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key});

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  String? _actingFile;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
  }

  Future<void> _refresh() async {
    final app = AppScope.of(context);
    final ok = await app.refresh();
    if (!mounted) return;
    if (!ok && app.lastSyncError != null) {
      showAppSnack(context, app.lastSyncError!, error: true);
    } else if (app.role == AppRole.admin && app.skippedPending > 0) {
      showAppSnack(
        context,
        '有 ${app.skippedPending} 个待审文件无法解密，已跳过（可能不属于这本账）',
        error: true,
      );
    }
  }

  String _typeLabel(String t) {
    switch (t) {
      case 'create':
        return '新增';
      case 'update':
        return '修改';
      case 'delete':
        return '删除（进回收站）';
      case 'restore':
        return '从回收站恢复';
    }
    return t;
  }

  Future<void> _approve(PendingRemote p) async {
    if (_actingFile != null) return;
    final app = AppScope.of(context);
    final nextVersion = app.main.version + 1;
    final ok = await showConfirmDialog(
      context,
      title: '通过这条申请？',
      message: '将合并到正式账本（版本 ${app.main.version} → $nextVersion），并同步推送到 Gitee。',
      confirmText: '通过并合并',
    );
    if (ok != true || !mounted) return;
    setState(() => _actingFile = p.fileName);
    try {
      final warn = await app.approvePending(p);
      if (!mounted) return;
      if (warn == null) {
        showAppSnack(context, '已通过并合并');
      } else {
        showAppSnack(context, warn, error: true);
      }
    } catch (e) {
      if (mounted) showAppSnack(context, '审核失败：$e', error: true);
    } finally {
      if (mounted) setState(() => _actingFile = null);
    }
  }

  Future<void> _reject(PendingRemote p) async {
    if (_actingFile != null) return;
    final app = AppScope.of(context);
    final ok = await showConfirmDialog(
      context,
      title: '驳回这条申请？',
      message: '驳回后申请文件会被删除，成员需要重新修改并提交。',
      confirmText: '驳回',
      danger: true,
    );
    if (ok != true || !mounted) return;
    setState(() => _actingFile = p.fileName);
    try {
      final err = await app.rejectPending(p);
      if (!mounted) return;
      showAppSnack(context, err ?? '已驳回并清理', error: err != null);
    } catch (e) {
      if (mounted) showAppSnack(context, '驳回失败：$e', error: true);
    } finally {
      if (mounted) setState(() => _actingFile = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final isAdmin = app.role == AppRole.admin;
    final title = isAdmin ? '待审核' : '待审核（删除/恢复）';

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: title,
              leading: BackTextButton(onTap: () => Navigator.of(context).pop()),
              trailing: TopTextButton(
                label: app.syncing ? '…' : '刷新',
                onTap: () async {
                  await _refresh();
                },
              ),
            ),
            if (app.syncing)
              const LinearProgressIndicator(
                minHeight: 2,
                color: AppColors.red,
                backgroundColor: AppColors.border,
              ),
            Expanded(
              child: isAdmin
                  ? _buildAdminList(context, app)
                  : app.role == AppRole.member
                  ? _buildOutboxList(context, app)
                  : const EmptyHint(
                      icon: Icons.lock_outline,
                      title: '只读访客没有待办审核',
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdminList(BuildContext context, AppState app) {
    final list = app.pendingList;
    return RefreshIndicator(
      color: AppColors.red,
      onRefresh: _refresh,
      child: list.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: <Widget>[
                const SizedBox(height: 70),
                EmptyHint(
                  icon: Icons.fact_check_outlined,
                  title: '没有待审核的删除/恢复',
                  subtitle: app.syncing
                      ? '正在拉取…'
                      : '编辑成员删除或恢复回收站记录时会出现在这里，下拉可刷新。\n正式库版本 v${app.main.version}',
                ),
              ],
            )
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 36),
              itemCount: list.length + 1,
              separatorBuilder: (_, __) => const SizedBox(height: 14),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 2),
                    child: Text(
                      '共 ${list.length} 条待审核 · 正式库 v${app.main.version}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.inkSub,
                      ),
                    ),
                  );
                }
                final p = list[index - 1];
                return _PendingCard(
                  pending: p,
                  main: app.main,
                  typeLabel: _typeLabel(p.apply.changeType),
                  busy: _actingFile != null,
                  acting: _actingFile == p.fileName,
                  onApprove: () => _approve(p),
                  onReject: () => _reject(p),
                );
              },
            ),
    );
  }

  Widget _buildOutboxList(BuildContext context, AppState app) {
    final list = app.outbox;
    return RefreshIndicator(
      color: AppColors.red,
      onRefresh: _refresh,
      child: list.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: <Widget>[
                const SizedBox(height: 70),
                EmptyHint(
                  icon: Icons.outbox_outlined,
                  title: '没有待上传的删除/恢复',
                  subtitle: '你保存的修改如果没能立刻上传，会先存在这里；\n联网后下拉或点“刷新”会自动重试提交。',
                ),
              ],
            )
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 36),
              itemCount: list.length + 1,
              separatorBuilder: (_, __) => const SizedBox(height: 14),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 2),
                    child: Text(
                      '共 ${list.length} 条待上传（删除/恢复需管理员审核）',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.inkSub,
                      ),
                    ),
                  );
                }
                final item = list[index - 1];
                final d = item.apply.data;
                return AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          StatusChip(
                            label: _typeLabel(item.apply.changeType),
                            color: AppColors.amber,
                            bg: AppColors.amberSoft,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${d.name}${d.event.isEmpty ? '' : ' · ${d.event}'}',
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '他给我 ${fmtYuan(d.moneyIn)} · 我给他 ${fmtYuan(d.moneyBack)}',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.inkSub,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        item.lastError.isEmpty
                            ? '等待提交'
                            : '上次失败原因：${item.lastError}',
                        style: const TextStyle(
                          fontSize: 14,
                          color: AppColors.red,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: app.syncing ? null : _refresh,
                          icon: const Icon(
                            Icons.cloud_upload_outlined,
                            size: 20,
                          ),
                          label: Text(
                            app.syncing ? '提交中…' : '立即重试提交',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.red,
                            side: const BorderSide(color: AppColors.red),
                            minimumSize: const Size.fromHeight(46),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class _PendingCard extends StatelessWidget {
  final PendingRemote pending;
  final MainData main;
  final String typeLabel;
  final bool busy;
  final bool acting;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  const _PendingCard({
    required this.pending,
    required this.main,
    required this.typeLabel,
    required this.busy,
    required this.acting,
    required this.onApprove,
    required this.onReject,
  });

  Color get _typeColor {
    switch (pending.apply.changeType) {
      case 'create':
        return AppColors.green;
      case 'delete':
        return AppColors.red;
      default:
        return AppColors.amber;
    }
  }

  Color get _typeBg {
    switch (pending.apply.changeType) {
      case 'create':
        return AppColors.greenSoft;
      case 'delete':
        return AppColors.redSoft;
      default:
        return AppColors.amberSoft;
    }
  }

  String _fmtTime(String iso) {
    if (iso.length >= 16)
      return '${iso.substring(5, 10)} ${iso.substring(11, 16)}';
    return dateOnly(iso);
  }

  @override
  Widget build(BuildContext context) {
    final a = pending.apply;
    final rows = diffPending(main, a);
    final stale = a.baseVersion < main.version;
    final missingTarget =
        (a.changeType == 'update' || a.changeType == 'delete') &&
        !main.list.any((r) => r.id == a.data.id && !r.isDeleted);

    return AppCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              StatusChip(label: typeLabel, color: _typeColor, bg: _typeBg),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${a.submitUser.isEmpty ? '成员' : a.submitUser} 提交',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                _fmtTime(a.submitTime),
                style: const TextStyle(
                  fontSize: 14,
                  color: AppColors.inkSub,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${pending.fileName} · 基于 v${a.baseVersion}',
            style: const TextStyle(fontSize: 12, color: AppColors.inkMuted),
          ),
          if (stale || missingTarget)
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: AppColors.amberSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: AppColors.amber,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      missingTarget
                          ? '要修改/删除的原记录已不存在（可能已被删除），通过会失败，建议驳回。'
                          : '这条申请基于旧版本 v${a.baseVersion} 提交，当前正式库已是 v${main.version}，请核对下面差异后再决定。',
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppColors.amber,
                        fontWeight: FontWeight.w700,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          ...rows.map(_buildDiffRow),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: busy ? null : onReject,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.red,
                    side: const BorderSide(color: Color(0xFFE7BDB8)),
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    '驳回',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: GradientButton(
                  label: acting ? '处理中…' : '通过并合并',
                  busy: acting,
                  height: 48,
                  fontSize: 18,
                  colors: const <Color>[
                    AppColors.greenLight,
                    AppColors.greenDark,
                  ],
                  onPressed: busy ? null : onApprove,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDiffRow(DiffRow row) {
    final isOperation = row.field == '操作';
    final isHint = row.field == '提示';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 72,
            child: Text(
              row.field,
              style: const TextStyle(
                fontSize: 15,
                color: AppColors.inkSub,
                fontWeight: FontWeight.w700,
                height: 1.45,
              ),
            ),
          ),
          Expanded(
            child: isHint
                ? Text(
                    row.oldValue,
                    style: const TextStyle(
                      fontSize: 16,
                      color: AppColors.amber,
                      fontWeight: FontWeight.w800,
                      height: 1.45,
                    ),
                  )
                : isOperation
                ? Text(
                    row.newValue,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      color: _typeColor,
                      height: 1.45,
                    ),
                  )
                : _diffValue(row),
          ),
        ],
      ),
    );
  }

  Widget _diffValue(DiffRow row) {
    // 新增：只显示新值；删除：新值红色
    if (pending.apply.changeType == 'create') {
      return Text(
        row.newValue,
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: AppColors.ink,
          height: 1.45,
        ),
      );
    }
    if (pending.apply.changeType == 'delete') {
      if (row.oldValue == '—') {
        return Text(
          row.newValue,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: AppColors.red,
            height: 1.45,
          ),
        );
      }
      return Text(
        row.oldValue,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: AppColors.inkSub,
          height: 1.45,
        ),
      );
    }
    // 修改：旧值 → 新值
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          row.oldValue.isEmpty ? '（空）' : row.oldValue,
          style: const TextStyle(
            fontSize: 15,
            color: AppColors.inkMuted,
            fontWeight: FontWeight.w600,
            height: 1.4,
            decoration: TextDecoration.lineThrough,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          row.newValue.isEmpty ? '（空）' : row.newValue,
          style: const TextStyle(
            fontSize: 17,
            color: AppColors.ink,
            fontWeight: FontWeight.w800,
            height: 1.45,
          ),
        ),
      ],
    );
  }
}
