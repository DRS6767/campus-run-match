import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/glass_dialogs.dart';
import '../../../core/widgets/glass_option_sheet.dart';
import '../../../core/widgets/ios_list.dart';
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
  List<RunSession>? _groupsSessions;
  List<RunMonthGroup> _groups = const <RunMonthGroup>[];

  List<RunMonthGroup> _groupsOf(List<RunSession> sessions) {
    if (identical(sessions, _groupsSessions)) return _groups;
    _groupsSessions = sessions;
    _groups = groupRunsByMonth(sessions);
    return _groups;
  }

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
    final current = _weeklyGoalKm;
    // 0 表示取消目标（不能用 null，pop(null) 会和点遮罩关闭混淆）。
    final selected = await showGlassOptionSheet<double>(
      context,
      title: '每周跑量目标',
      message: '只保存在本机，完成后可在记录页看到进度。',
      options: [
        for (final km in weeklyGoalPresetsKm)
          GlassSheetOption(
            label: current == km ? '${km.toInt()} km（当前）' : '${km.toInt()} km',
            value: km,
            optionKey: ValueKey('weekly-goal-${km.toInt()}'),
            selected: current == km,
          ),
        if (current != null)
          const GlassSheetOption(
            label: '不设目标',
            value: 0.0,
            optionKey: ValueKey('weekly-goal-clear'),
          ),
      ],
    );
    if (!mounted || selected == null) return;
    final goal = selected <= 0 ? null : selected;
    final saved = await _goalStore.save(goal);
    if (!mounted) return;
    if (!saved) {
      await showGlassAlert(
        context,
        title: '保存失败',
        message: '没有保存本周目标，请再试一次。',
        actionLabel: '知道了',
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
    final confirmed = await showGlassConfirm(
      context,
      title: '删除这条记录？',
      message:
          '${session.formattedDistance} · ${session.formattedDuration}，删除后不可恢复。',
      confirmLabel: '删除',
      destructive: true,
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
          final groups = _groupsOf(sessions);
          final now = (widget.clock ?? DateTime.now)();
          // 列表改为按需构建：记录很多时只构建当前视口附近的月份卡片与行，
          // 统计区、提示、月份头与底部按钮按索引映射，保留原有 key / 间距。
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: AppSpacing.s3),
            itemCount: groups.length * 2 + 3,
            itemBuilder: (context, index) {
              if (index == 0) {
                return RunStatsSection(
                  sessions: sessions,
                  now: now,
                  weeklyGoalKm: _weeklyGoalKm,
                  onEditGoal: _editWeeklyGoal,
                );
              }
              if (index == 1) {
                return Padding(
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
                );
              }
              if (index == groups.length * 2 + 2) {
                return Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppSpacing.page,
                    AppSpacing.s3,
                    AppSpacing.page,
                    AppSpacing.s3 + MediaQuery.paddingOf(context).bottom + 104,
                  ),
                  child: PrimaryButton(label: '开始一次跑步', onPressed: _startRun),
                );
              }
              final groupIndex = (index - 2) ~/ 2;
              final group = groups[groupIndex];
              if (index.isEven) {
                return Padding(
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
                );
              }
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.page,
                ),
                child: GlassCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (var i = 0; i < group.sessions.length; i++) ...[
                        if (i > 0) const IosInsetSeparator(),
                        _RunRow(
                          session: group.sessions[i],
                          confirmDismiss: () =>
                              _confirmDelete(context, group.sessions[i]),
                          onDismissed: () =>
                              _controller.delete(group.sessions[i].id),
                          onTap: () => _openRunDetail(group.sessions[i]),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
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
      background: DecoratedBox(
        decoration: BoxDecoration(color: c.danger),
        child: Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  CupertinoIcons.trash_fill,
                  size: 18,
                  color: Color(0xFFFFFFFF),
                ),
                const SizedBox(width: 6),
                Text(
                  '删除',
                  style: AppText.body.copyWith(
                    color: const Color(0xFFFFFFFF),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      confirmDismiss: (_) => confirmDismiss(),
      onDismissed: (_) => onDismissed(),
      child: CupertinoButton(
        key: ValueKey('run-detail-open-${session.id}'),
        padding: EdgeInsets.zero,
        minimumSize: const Size(0, 56),
        pressedOpacity: 0.55,
        onPressed: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.page,
              vertical: AppSpacing.s1,
            ),
            child: Row(
              children: [
                const IosIconTile(CupertinoIcons.location_fill),
                const SizedBox(width: 12),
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
                  CupertinoIcons.chevron_forward,
                  size: 18,
                  color: c.textTertiary,
                ),
              ],
            ),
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
