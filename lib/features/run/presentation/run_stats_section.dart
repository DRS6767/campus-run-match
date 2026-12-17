import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import '../../../core/theme/app_tokens.dart';
import '../domain/run_session.dart';
import '../domain/run_stats.dart';

/// 记录 tab 顶部统计：本周 / 本月汇总 + 近 7 天距离柱状图。
class RunStatsSection extends StatelessWidget {
  const RunStatsSection({super.key, required this.sessions, required this.now});

  final List<RunSession> sessions;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final week = weekStats(sessions, now: now);
    final month = monthStats(sessions, now: now);
    final total = totalStats(sessions);
    final days = lastSevenDays(sessions, now: now);
    var maxDistanceM = 0.0;
    for (final day in days) {
      maxDistanceM = math.max(maxDistanceM, day.distanceM);
    }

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
          Row(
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
              const SizedBox(width: AppSpacing.s2),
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
          const SizedBox(height: AppSpacing.s3),
          Text(
            '近 7 天',
            style: AppText.caption.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.s1),
          _SevenDayBars(days: days, maxDistanceM: maxDistanceM),
          const SizedBox(height: AppSpacing.s2),
          Container(
            padding: const EdgeInsets.only(top: AppSpacing.s2),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.separator, width: 0.5)),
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
