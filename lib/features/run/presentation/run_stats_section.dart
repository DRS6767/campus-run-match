import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/glass.dart';
import '../domain/run_insights.dart';
import '../domain/run_session.dart';
import '../domain/run_stats.dart';

/// 记录 tab 顶部统计：本周 / 本月汇总 + 本周目标 + 近 7 天柱状图 + 个人纪录。
///
/// 统计与个人纪录按「记录列表身份 + 本地自然日」缓存：滚动重建、设目标或
/// 切换周目标时不再重新扫描全部记录；记录列表变化或跨天后自动重算。
class RunStatsSection extends StatefulWidget {
  const RunStatsSection({
    super.key,
    required this.sessions,
    required this.now,
    this.weeklyGoalKm,
    this.onEditGoal,
  });

  final List<RunSession> sessions;
  final DateTime now;

  /// 本机设置的每周跑量目标（公里）；null 表示未设置。
  final double? weeklyGoalKm;

  /// 点「设目标 / 改目标」；为 null 时不显示目标入口。
  final VoidCallback? onEditGoal;

  @override
  State<RunStatsSection> createState() => _RunStatsSectionState();
}

class _RunStatsSectionState extends State<RunStatsSection>
    with AutomaticKeepAliveClientMixin {
  List<RunSession>? _cachedSessions;
  DateTime? _cachedDay;
  RunPeriodStats _week = RunPeriodStats.empty;
  RunPeriodStats _month = RunPeriodStats.empty;
  RunPeriodStats _total = RunPeriodStats.empty;
  List<RunDayDistance> _days = const <RunDayDistance>[];
  PersonalRecords _records = PersonalRecords.empty;
  double _maxDistanceM = 0;

  @override
  bool get wantKeepAlive => true;

  void _ensureStats() {
    final local = widget.now.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    if (identical(widget.sessions, _cachedSessions) && day == _cachedDay) {
      return;
    }
    _cachedSessions = widget.sessions;
    _cachedDay = day;
    _week = weekStats(widget.sessions, now: widget.now);
    _month = monthStats(widget.sessions, now: widget.now);
    _total = totalStats(widget.sessions);
    _days = lastSevenDays(widget.sessions, now: widget.now);
    _records = personalRecords(widget.sessions);
    var maxDistanceM = 0.0;
    for (final day in _days) {
      maxDistanceM = math.max(maxDistanceM, day.distanceM);
    }
    _maxDistanceM = maxDistanceM;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    _ensureStats();
    final c = AppColors.of(context);
    final week = _week;
    final month = _month;
    final total = _total;
    final days = _days;
    final records = _records;
    final weeklyGoalKm = widget.weeklyGoalKm;
    final onEditGoal = widget.onEditGoal;
    final goalProgress = weeklyGoalKm == null
        ? null
        : WeeklyGoalProgress(goalKm: weeklyGoalKm, week: week);
    final maxDistanceM = _maxDistanceM;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.s2,
        AppSpacing.page,
        AppSpacing.s1,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GlassCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s2,
                    vertical: AppSpacing.s2,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _PeriodBlock(
                          label: '本周',
                          stats: week,
                          distanceKey: const ValueKey('run-week-distance'),
                          metaKey: const ValueKey('run-week-meta'),
                        ),
                      ),
                      Container(
                        width: 0.5,
                        height: 52,
                        color: c.separator,
                        margin: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s2,
                        ),
                      ),
                      Expanded(
                        child: _PeriodBlock(
                          label: '本月',
                          stats: month,
                          distanceKey: const ValueKey('run-month-distance'),
                          metaKey: const ValueKey('run-month-meta'),
                        ),
                      ),
                    ],
                  ),
                ),
                if (weeklyGoalKm != null || onEditGoal != null) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s2,
                    ),
                    child: SizedBox(
                      height: 0.5,
                      child: ColoredBox(color: c.separator),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(AppSpacing.s2),
                    child: _WeeklyGoalBlock(
                      progress: goalProgress,
                      onEditGoal: onEditGoal,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.s3),
          Text(
            '近 7 天',
            style: AppText.caption.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.s1),
          GlassCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.s2),
                  child: _SevenDayBars(days: days, maxDistanceM: maxDistanceM),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s2,
                  ),
                  child: SizedBox(
                    height: 0.5,
                    child: ColoredBox(color: c.separator),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.s2),
                  child: _PersonalRecordsBlock(records: records),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.s3),
          GlassCard(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s2,
              vertical: AppSpacing.s1,
            ),
            child: Row(
              children: [
                Text(
                  '累计',
                  style: AppText.caption.copyWith(color: c.textSecondary),
                ),
                const SizedBox(width: AppSpacing.s2),
                Expanded(
                  child: Text(
                    '${total.formattedDistance} · ${total.count} 次 · '
                    '${total.formattedDuration}',
                    key: const ValueKey('run-total-summary'),
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(color: c.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WeeklyGoalBlock extends StatelessWidget {
  const _WeeklyGoalBlock({required this.progress, this.onEditGoal});

  final WeeklyGoalProgress? progress;
  final VoidCallback? onEditGoal;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final current = progress;
    final hasGoal = current != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '本周目标',
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
            const Spacer(),
            if (onEditGoal != null)
              SizedBox(
                height: AppSpacing.minTouch,
                child: CupertinoButton(
                  key: const ValueKey('weekly-goal-edit'),
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, AppSpacing.minTouch),
                  onPressed: onEditGoal,
                  child: Text(
                    hasGoal ? '改目标' : '设目标',
                    style: AppText.body.copyWith(color: c.accent),
                  ),
                ),
              ),
          ],
        ),
        if (current != null) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  '已跑 ${current.distanceKm.toStringAsFixed(2)} / ${current.goalLabel}',
                  key: const ValueKey('weekly-goal-progress'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body.copyWith(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.s1),
              Text(
                '${current.percent}%',
                key: const ValueKey('weekly-goal-percent'),
                style: AppText.caption.copyWith(color: c.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s1),
          LayoutBuilder(
            builder: (context, constraints) => Container(
              height: AppSpacing.s1,
              decoration: BoxDecoration(
                color: c.separator.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(AppRadius.s),
              ),
              alignment: Alignment.centerLeft,
              child: Container(
                key: const ValueKey('weekly-goal-bar'),
                width: constraints.maxWidth * current.fraction,
                height: AppSpacing.s1,
                decoration: BoxDecoration(
                  color: c.accent,
                  borderRadius: BorderRadius.circular(AppRadius.s),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.s1),
          Text(
            current.reached
                ? '本周目标已达成'
                : '还差 ${current.remainingKm.toStringAsFixed(2)} km',
            key: const ValueKey('weekly-goal-status'),
            style: AppText.caption.copyWith(color: c.textSecondary),
          ),
        ],
      ],
    );
  }
}

class _PersonalRecordsBlock extends StatelessWidget {
  const _PersonalRecordsBlock({required this.records});

  final PersonalRecords records;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final longest = records.longestRun;
    final fastestPace = records.fastestPaceRun;
    final fastestSplit = records.fastestSplit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '个人纪录',
          style: AppText.caption.copyWith(
            color: c.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: AppSpacing.s1),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _RecordCell(
                label: '最远距离',
                valueKey: const ValueKey('run-pr-longest'),
                value: longest?.formattedDistance ?? '—',
                note: longest == null ? '' : _shortDate(longest.startedAt),
              ),
            ),
            const SizedBox(width: AppSpacing.s2),
            Expanded(
              child: _RecordCell(
                label: '最快均速',
                valueKey: const ValueKey('run-pr-pace'),
                value: fastestPace?.formattedPace ?? '—',
                note: fastestPace == null
                    ? '跑满 1 km 后生成'
                    : '${_shortDate(fastestPace.startedAt)} · '
                          '${fastestPace.distanceKm.toStringAsFixed(2)} km',
              ),
            ),
            const SizedBox(width: AppSpacing.s2),
            Expanded(
              child: _RecordCell(
                label: '最快 1 公里',
                valueKey: const ValueKey('run-pr-split'),
                value: fastestSplit == null
                    ? '—'
                    : formatRunPace(fastestSplit.split.durationS.toDouble()),
                note: fastestSplit == null
                    ? '跑满 1 km 后生成'
                    : '${_shortDate(fastestSplit.session.startedAt)} · '
                          '第 ${fastestSplit.split.index} 公里',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _RecordCell extends StatelessWidget {
  const _RecordCell({
    required this.label,
    required this.valueKey,
    required this.value,
    required this.note,
  });

  final String label;
  final Key valueKey;
  final String value;
  final String note;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppText.caption.copyWith(color: c.textSecondary)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            key: valueKey,
            maxLines: 1,
            style: AppText.body.copyWith(
              color: c.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          note,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppText.caption.copyWith(color: c.textSecondary),
        ),
      ],
    );
  }
}

String _shortDate(DateTime time) {
  final local = time.toLocal();
  return '${local.month}月${local.day}日';
}

class _PeriodBlock extends StatelessWidget {
  const _PeriodBlock({
    required this.label,
    required this.stats,
    required this.distanceKey,
    required this.metaKey,
  });

  final String label;
  final RunPeriodStats stats;
  final Key distanceKey;
  final Key metaKey;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppText.caption.copyWith(color: c.textSecondary)),
        Text(
          stats.formattedDistance,
          key: distanceKey,
          style: AppText.display.copyWith(color: c.textPrimary),
        ),
        Text(
          stats.formattedMeta,
          key: metaKey,
          style: AppText.caption.copyWith(color: c.textSecondary),
        ),
      ],
    );
  }
}

class _SevenDayBars extends StatelessWidget {
  const _SevenDayBars({required this.days, required this.maxDistanceM});

  final List<RunDayDistance> days;
  final double maxDistanceM;

  static const double _barAreaHeight = 96;
  static const double _minBarStep = AppSpacing.s1;
  static const double _barWidth = AppSpacing.s2;
  static const List<String> _weekdayLabels = [
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '日',
  ];

  double _barHeight(double distanceM) {
    if (distanceM <= 0 || maxDistanceM <= 0) return _minBarStep;
    final ratio = (distanceM / maxDistanceM).clamp(0.0, 1.0);
    if (ratio >= 1) return 88; // 8 + 10 * 8
    final steps = (ratio * 10).ceil();
    return _minBarStep + steps * AppSpacing.s1;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final today = days.isEmpty ? null : days.last.day;
    return Column(
      children: [
        SizedBox(
          height: _barAreaHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < days.length; i++)
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      key: ValueKey('run-day-bar-$i'),
                      width: _barWidth,
                      height: _barHeight(days[i].distanceM),
                      decoration: BoxDecoration(
                        color: days[i].distanceM > 0 ? c.accent : c.bgSecondary,
                        borderRadius: BorderRadius.circular(AppRadius.s),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.s1),
        Row(
          children: [
            for (var i = 0; i < days.length; i++)
              Expanded(
                child: Center(
                  child: Text(
                    _weekdayLabels[days[i].day.weekday - 1],
                    key: ValueKey('run-day-label-$i'),
                    style: AppText.caption.copyWith(
                      color: days[i].day == today
                          ? c.textPrimary
                          : c.textSecondary,
                      fontWeight: days[i].day == today
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
