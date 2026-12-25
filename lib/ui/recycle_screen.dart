import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../data/models.dart';
import 'theme.dart';
import 'widgets.dart';

class RecycleScreen extends StatefulWidget {
  const RecycleScreen({super.key});

  @override
  State<RecycleScreen> createState() => _RecycleScreenState();
}

class _RecycleScreenState extends State<RecycleScreen> {
  final _pwd = TextEditingController();
  bool _unlocked = false;
  bool _checking = false;
  String? _error;
  String? _actingId;

  @override
  void dispose() {
    _pwd.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_checking) return;
    FocusScope.of(context).unfocus();
    final app = AppScope.of(context);
    if (_pwd.text.isEmpty) {
      setState(() => _error = '请输入回收站密码');
      return;
    }
    setState(() {
      _checking = true;
      _error = null;
    });
    final ok = await app.verifyPassword('recycle', _pwd.text);
    if (!mounted) return;
    if (ok) {
      _pwd.clear();
      setState(() {
        _unlocked = true;
        _checking = false;
      });
    } else {
      setState(() {
        _checking = false;
        _error = '回收站密码不正确';
      });
    }
  }

  Future<void> _restore(RecordModel r) async {
    if (_actingId != null) return;
    setState(() => _actingId = r.id);
    final app = AppScope.of(context);
    try {
      final res = await app.restoreRecord(r.id);
      if (!mounted) return;
      showAppSnack(context, res.message, error: !res.ok || !res.synced);
    } catch (e) {
      if (mounted) showAppSnack(context, '恢复失败：$e', error: true);
    } finally {
      if (mounted) setState(() => _actingId = null);
    }
  }

  Future<void> _purge(RecordModel r) async {
    if (_actingId != null) return;
    final app = AppScope.of(context);
    final ok = await showConfirmDialog(
      context,
      title: '彻底删除？',
      message:
          '“${r.name}${r.event.isEmpty ? '' : ' · ${r.event}'}” 将从账本中彻底移除，App 内无法恢复。',
      confirmText: '彻底删除',
      danger: true,
    );
    if (ok != true || !mounted) return;
    setState(() => _actingId = r.id);
    try {
      final res = await app.purgeRecord(r.id);
      if (!mounted) return;
      showAppSnack(context, res.message, error: !res.ok || !res.synced);
    } catch (e) {
      if (mounted) showAppSnack(context, '删除失败：$e', error: true);
    } finally {
      if (mounted) setState(() => _actingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final isAdmin = app.role == AppRole.admin;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: '回收站',
              leading: BackTextButton(onTap: () => Navigator.of(context).pop()),
            ),
            Expanded(
              child: !isAdmin
                  ? const EmptyHint(
                      icon: Icons.lock_outline,
                      title: '只有管理员可以进入回收站',
                    )
                  : !_unlocked
                  ? _buildGate(context)
                  : _buildList(context, app),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGate(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 40),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: AppCard(
            padding: const EdgeInsets.all(24),
            radius: 26,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Container(
                  width: 64,
                  height: 64,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.redSoft,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Icon(
                    Icons.delete_outline,
                    size: 34,
                    color: AppColors.red,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  '回收站受保护',
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w900,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  '恢复或彻底删除记录前，请输入管理员设置的回收站密码。',
                  style: TextStyle(
                    fontSize: 16,
                    color: AppColors.inkSub,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 18),
                PasswordField(
                  controller: _pwd,
                  hint: '回收站密码',
                  enabled: !_checking,
                  onSubmitted: (_) => _unlock(),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        fontSize: 15,
                        color: AppColors.red,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                GradientButton(
                  label: '进入回收站',
                  busy: _checking,
                  colors: const <Color>[AppColors.redLight, AppColors.redDark],
                  onPressed: _checking ? null : _unlock,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildList(BuildContext context, AppState app) {
    final list = app.deletedRecords;
    if (list.isEmpty) {
      return const EmptyHint(
        icon: Icons.delete_sweep_outlined,
        title: '回收站是空的',
        subtitle: '管理员删除的记录会先放在这里，可以恢复或彻底删除',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 36),
      itemCount: list.length + 1,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 2),
            child: Text(
              '共 ${list.length} 条已删除记录（仅管理员可见）',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.inkSub,
              ),
            ),
          );
        }
        final r = list[index - 1];
        final acting = _actingId == r.id;
        final anyBusy = _actingId != null;
        return AppCard(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  Expanded(
                    child: Text(
                      r.name,
                      style: const TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w900,
                        color: AppColors.ink,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    '删除于 ${dateOnly(r.updateTime)}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.inkMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                '${r.event.isEmpty ? '礼金' : r.event}${r.eventDate.isEmpty ? '' : ' · ${r.eventDate}'}${r.remark.isEmpty ? '' : ' · ${r.remark}'}',
                style: const TextStyle(
                  fontSize: 15,
                  color: AppColors.inkSub,
                  height: 1.4,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 8),
              Text(
                '他给我 ${fmtYuan(r.moneyIn)}    我给他 ${fmtYuan(r.moneyBack)}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: anyBusy ? null : () => _restore(r),
                      icon: const Icon(Icons.restore, size: 20),
                      label: const Text(
                        '恢复',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.green,
                        side: const BorderSide(color: AppColors.green),
                        minimumSize: const Size.fromHeight(46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: anyBusy ? null : () => _purge(r),
                      icon: acting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.red,
                              ),
                            )
                          : const Icon(Icons.delete_forever_outlined, size: 20),
                      label: const Text(
                        '彻底删除',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.red,
                        side: const BorderSide(color: Color(0xFFE7BDB8)),
                        minimumSize: const Size.fromHeight(46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
