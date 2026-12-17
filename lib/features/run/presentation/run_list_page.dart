import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/tab_page_scaffold.dart';
import '../../location/data/location_service.dart';
import '../application/run_list_controller.dart';
import '../data/run_gpx_exporter.dart';
import '../data/weekly_goal_store.dart';
import '../domain/run_month_groups.dart';
import '../domain/run_session.dart';
import 'pace_calculator_page.dart';
import 'run_detail_page.dart';
import 'run_stats_section.dart';
import 'run_tracking_page.dart';

/// 记录 tab：本周 / 本月汇总 + 近 7 天柱状图 + 跑步记录列表
/// （日期 + 距离 + 时长），左滑删除，底部开始一次跑步。
class RunListPage extends StatefulWidget {
  const RunListPage({
    super.key,
    this.controller,
    this.locationService,
    this.tileProvider,
    this.clock,
    this.gpxExporter,
    this.weeklyGoalStore,
  });

  /// 测试 / 共享注入；正常由 HomeShell 传入同一个 controller。
  final RunListController? controller;
  final LocationService? locationService;
  final TileProvider? tileProvider;

  /// 仅用于测试统计口径的当前时间；正常为 null（取系统时间）。
  final DateTime Function()? clock;

  /// 测试注入假导出；正常为 null（系统分享）。
  final GpxExporter? gpxExporter;

  /// 测试注入目标存储；正常为 null（本机 SharedPreferences）。
  final WeeklyGoalStore? weeklyGoalStore;

  @override
  State<RunListPage> createState() => _RunListPageState();
}

class _RunListPageState extends State<RunListPage> {
  late final RunListController _controller =
      widget.controller ?? RunListController();
  late final bool _ownsController = widget.controller == null;
  late final WeeklyGoalStore _goalStore =
      widget.weeklyGoalStore ?? WeeklyGoalStore();
  double? _weeklyGoalKm;

  @override
  void initState() {
    super.initState();
    _controller.load();
    _loadWeeklyGoal();
  }

  Future<void> _loadWeeklyGoal() async {
    final goal = await _goalStore.load();
    if (!mounted) return;
    setState(() => _weeklyGoalKm = goal);
  }

  Future<void> _editWeeklyGoal() async {
    final c = AppColors.of(context);
    final current = _weeklyGoalKm;
    // 0 表示取消目标（不能用 null，pop(null) 会和点遮罩关闭混淆）。
    final selected = await showCupertinoModalPopup<double>(
      context: context,
      barrierColor: c.scrim,
      builder: (sheetContext) => CupertinoActionSheet(
        title: const Text('每周跑量目标'),
        message: const Text('只保存在本机，完成后可在记录页看到进度。'),
        actions: [
          for (final km in weeklyGoalPresetsKm)
            CupertinoActionSheetAction(
              key: ValueKey('weekly-goal-${km.toInt()}'),
              onPressed: () => Navigator.of(sheetContext).pop(km),
              child: Text(
                current == km ? '${km.toInt()} km（当前）' : '${km.toInt()} km',
              ),
            ),
          if (current != null)
            CupertinoActionSheetAction(
              key: const ValueKey('weekly-goal-clear'),
              onPressed: () => Navigator.of(sheetContext).pop(0.0),
              child: const Text('不设目标'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(sheetContext).pop(),
          child: const Text('取消'),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    final goal = selected <= 0 ? null : selected;
    final saved = await _goalStore.save(goal);
    if (!mounted) return;
    if (!saved) {
      await showCupertinoDialog<void>(
        context: context,
        builder: (dialogContext) => CupertinoAlertDialog(
          title: const Text('保存失败'),
          content: const Text('没有保存本周目标，请再试一次。'),
          actions: [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
      return;
    }
    setState(() => _weeklyGoalKm = goal);
  }

  @override
  void dispose() {
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  void _startRun() {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => RunTrackingPage(
          runController: _controller,
          locationService: widget.locationService,
          tileProvider: widget.tileProvider,
        ),
      ),
    );
  }

  void _openPaceTool() {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(builder: (_) => const PaceCalculatorPage()),
    );
  }

  void _openRunDetail(RunSession session) {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => RunDetailPage(
          session: session,
          tileProvider: widget.tileProvider,
          exporter: widget.gpxExporter ?? const ShareGpxExporter(),
          onDelete: () => _controller.delete(session.id),
        ),
      ),
    );
  }

  Future<bool> _confirmDelete(BuildContext context, RunSession session) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('删除这条记录？'),
        content: Text(
          '${session.formattedDistance} · ${session.formattedDuration}，删除后不可恢复。',
        ),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            key: const ValueKey('confirm-delete-run'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return TabPageScaffold(
      title: '记录',
      trailing: SizedBox(
        height: AppSpacing.minTouch,
        child: CupertinoButton(
          key: const ValueKey('pace-tool-entry'),
          padding: EdgeInsets.zero,
          minimumSize: const Size(0, AppSpacing.minTouch),
          onPressed: _openPaceTool,
          child: Text('配速工具', style: AppText.body.copyWith(color: c.accent)),
        ),
      ),
      child: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          final sessions = _controller.sessions;
          if (sessions.isEmpty) {
            return EmptyState(
              icon: CupertinoIcons.chart_bar,
              title: '还没有跑步记录',
              primaryLabel: '开始一次跑步',
              onPrimary: _startRun,
            );
          }
          return ListView(
            padding: const EdgeInsets.only(bottom: AppSpacing.s3),
            children: [
              RunStatsSection(
                sessions: sessions,
                now: (widget.clock ?? DateTime.now)(),
                weeklyGoalKm: _weeklyGoalKm,
                onEditGoal: _editWeeklyGoal,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.page,
                  AppSpacing.s1,
                  AppSpacing.page,
                  AppSpacing.s1,
                ),
                child: Text(
                  '左滑记录可删除，点击查看详情',
                  style: AppText.caption.copyWith(color: c.textSecondary),
                ),
              ),
              for (final group in groupRunsByMonth(sessions)) ...[
                Padding(
                  key: ValueKey('run-month-${group.year}-${group.month}'),
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.page,
                    AppSpacing.s2,
                    AppSpacing.page,
                    AppSpacing.s1,
                  ),
                  child: Row(
                    children: [
                      Text(
                        group.label,
                        style: AppText.caption.copyWith(
                          color: c.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        group.summary,
                        key: ValueKey(
                          'run-month-summary-${group.year}-${group.month}',
                        ),
                        style: AppText.caption.copyWith(color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                for (final session in group.sessions) ...[
                  _RunRow(
                    session: session,
                    confirmDismiss: () => _confirmDelete(context, session),
                    onDismissed: () => _controller.delete(session.id),
                    onTap: () => _openRunDetail(session),
                  ),
                  Container(
                    height: 0.5,
                    margin: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.page,
                    ),
                    color: c.separator,
                  ),
                ],
              ],
              Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.page,
                  AppSpacing.s3,
                  AppSpacing.page,
                  AppSpacing.s3 + MediaQuery.paddingOf(context).bottom,
                ),
                child: PrimaryButton(label: '开始一次跑步', onPressed: _startRun),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _RunRow extends StatelessWidget {
  const _RunRow({
    required this.session,
    required this.confirmDismiss,
    required this.onDismissed,
    required this.onTap,
  });

  final RunSession session;
  final Future<bool> Function() confirmDismiss;
  final VoidCallback onDismissed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Dismissible(
      key: ValueKey('run-row-${session.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: c.bgSecondary,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s3),
        child: Text(
          '删除',
          style: AppText.body.copyWith(
            color: c.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      confirmDismiss: (_) => confirmDismiss(),
      onDismissed: (_) => onDismissed(),
      child: GestureDetector(
        key: ValueKey('run-detail-open-${session.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.page,
            vertical: AppSpacing.s1,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _formatRunDate(session.startedAt),
                      style: AppText.body.copyWith(color: c.textPrimary),
                    ),
                    Text(
                      "配速 ${session.formattedPace}/km",
                      style: AppText.caption.copyWith(color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.s2),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    session.formattedDistance,
                    style: AppText.body.copyWith(
                      color: c.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    session.formattedDuration,
                    style: AppText.caption.copyWith(color: c.textSecondary),
                  ),
                ],
              ),
              const SizedBox(width: AppSpacing.s1),
              Icon(
                CupertinoIcons.chevron_right,
                size: 20,
                color: c.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 列表日期：本地时区「12月17日 08:30」。
String _formatRunDate(DateTime time) {
  final local = time.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.month}月${local.day}日 ${two(local.hour)}:${two(local.minute)}';
}
