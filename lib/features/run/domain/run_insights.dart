import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'run_session.dart';
import 'run_stats.dart';

/// 历史最佳中的「最快 1 公里」：来自某次记录的某个完整公里分段。
@immutable
class FastestSplitRecord {
  const FastestSplitRecord({required this.session, required this.split});

  final RunSession session;
  final RunSplit split;
}

/// 个人纪录（本地记录里算出来的历史最佳，不编造、不上传）。
@immutable
class PersonalRecords {
  const PersonalRecords({
    this.longestRun,
    this.fastestPaceRun,
    this.fastestSplit,
  });

  static const PersonalRecords empty = PersonalRecords();

  /// 单次最远距离；距离相同取更早的一次。
  final RunSession? longestRun;

  /// 跑满 1 km 的记录里平均配速最快的一次；不足 1 km 不参与，避免短距离刷数据。
  final RunSession? fastestPaceRun;

  /// 所有完整 1 公里分段里用时最短的一公里。
  final FastestSplitRecord? fastestSplit;
}

/// 从全部本地记录里挑出个人纪录；空列表返回全空，不显示 0 值占位。
PersonalRecords personalRecords(Iterable<RunSession> sessions) {
  RunSession? longest;
  RunSession? fastestPace;
  FastestSplitRecord? fastestSplit;

  bool better({
    required double candidateValue,
    required DateTime candidateTime,
    required String candidateId,
    required double bestValue,
    required DateTime bestTime,
    required String bestId,
    required bool lowerIsBetter,
  }) {
    final diff = lowerIsBetter
        ? candidateValue - bestValue
        : bestValue - candidateValue;
    if (diff < -1e-9) return true;
    if (diff > 1e-9) return false;
    final timeCompare = candidateTime.compareTo(bestTime);
    if (timeCompare != 0) return timeCompare < 0;
    return candidateId.compareTo(bestId) < 0;
  }

  for (final session in sessions) {
    if (longest == null ||
        better(
          candidateValue: session.distanceM,
          candidateTime: session.startedAt,
          candidateId: session.id,
          bestValue: longest.distanceM,
          bestTime: longest.startedAt,
          bestId: longest.id,
          lowerIsBetter: false,
        )) {
      longest = session;
    }

    if (session.distanceM >= 1000 &&
        session.durationS > 0 &&
        session.avgPaceSPerKm.isFinite &&
        session.avgPaceSPerKm > 0) {
      if (fastestPace == null ||
          better(
            candidateValue: session.avgPaceSPerKm,
            candidateTime: session.startedAt,
            candidateId: session.id,
            bestValue: fastestPace.avgPaceSPerKm,
            bestTime: fastestPace.startedAt,
            bestId: fastestPace.id,
            lowerIsBetter: true,
          )) {
        fastestPace = session;
      }
    }

    for (final split in session.splits) {
      if (split.durationS <= 0) continue;
      final current = fastestSplit;
      if (current == null) {
        fastestSplit = FastestSplitRecord(session: session, split: split);
        continue;
      }
      final durationCompare = split.durationS.compareTo(
        current.split.durationS,
      );
      final timeCompare = session.startedAt.compareTo(
        current.session.startedAt,
      );
      final replace =
          durationCompare < 0 ||
          (durationCompare == 0 &&
              (timeCompare < 0 ||
                  (timeCompare == 0 &&
                      (split.index < current.split.index ||
                          (split.index == current.split.index &&
                              session.id.compareTo(current.session.id) < 0)))));
      if (replace) {
        fastestSplit = FastestSplitRecord(session: session, split: split);
      }
    }
  }

  if (longest == null) return PersonalRecords.empty;
  return PersonalRecords(
    longestRun: longest,
    fastestPaceRun: fastestPace,
    fastestSplit: fastestSplit,
  );
}

/// 单个公里分段相对上一有效分段的变化（秒）：正数比上一公里慢，负数更快。
@immutable
class SplitComparison {
  const SplitComparison({required this.split, this.deltaFromPreviousS});

  final RunSplit split;

  /// 与上一个有效分段相比的秒数差；首个有效分段或前一段无效时为 null。
  final int? deltaFromPreviousS;

  bool get isFaster => deltaFromPreviousS != null && deltaFromPreviousS! < 0;

  bool get isSlower => deltaFromPreviousS != null && deltaFromPreviousS! > 0;

  /// 详情页文案：比上一公里快 / 慢 X 秒，或与上一公里持平。
  String? get deltaLabel {
    final delta = deltaFromPreviousS;
    if (delta == null) return null;
    if (delta == 0) return '与上一公里持平';
    if (delta < 0) return '比上一公里快 ${-delta} 秒';
    return '比上一公里慢 $delta 秒';
  }

  /// 跑步页一行提示用的短文案：快 X 秒 / 慢 X 秒 / 与上公里持平。
  String? get shortDeltaLabel {
    final delta = deltaFromPreviousS;
    if (delta == null) return null;
    if (delta == 0) return '与上公里持平';
    if (delta < 0) return '快 ${-delta} 秒';
    return '慢 $delta 秒';
  }
}

/// 按分段序号排序并计算每段相对上一有效分段的变化；无效分段不参与比较。
List<SplitComparison> compareSplits(Iterable<RunSplit> splits) {
  final sorted = <RunSplit>[...splits]
    ..sort((a, b) => a.index.compareTo(b.index));
  final result = <SplitComparison>[];
  RunSplit? previous;
  for (final split in sorted) {
    int? delta;
    if (split.durationS > 0 && previous != null) {
      delta = split.durationS - previous.durationS;
    }
    result.add(SplitComparison(split: split, deltaFromPreviousS: delta));
    if (split.durationS > 0) previous = split;
  }
  return result;
}

/// 公里分段趋势：后半程比前半程快（negative split）/ 慢 / 基本持平。
enum SplitTrend { insufficient, negative, even, positive }

/// 一次跑步的公里分段分析（至少 2 个有效分段才有趋势结论）。
@immutable
class SplitAnalysis {
  const SplitAnalysis({
    required this.trend,
    this.firstHalfAvgS,
    this.secondHalfAvgS,
    this.fastestSplit,
    this.slowestSplit,
  });

  static const SplitAnalysis insufficient = SplitAnalysis(
    trend: SplitTrend.insufficient,
  );

  final SplitTrend trend;

  /// 前半程 / 后半程的平均每公里用时（秒）；分段为奇数时中间那一公里不参与比较。
  final double? firstHalfAvgS;
  final double? secondHalfAvgS;
  final RunSplit? fastestSplit;
  final RunSplit? slowestSplit;

  bool get hasTrend => trend != SplitTrend.insufficient;
}

/// 比较前一半与后一半公里分段；相差在 2% 以内视为基本持平。
SplitAnalysis analyzeSplits(Iterable<RunSplit> splits) {
  final valid = <RunSplit>[
    for (final split in splits)
      if (split.durationS > 0) split,
  ]..sort((a, b) => a.index.compareTo(b.index));
  if (valid.isEmpty) return SplitAnalysis.insufficient;

  RunSplit? fastest;
  RunSplit? slowest;
  for (final split in valid) {
    if (fastest == null || split.durationS < fastest.durationS) fastest = split;
    if (slowest == null || split.durationS > slowest.durationS) slowest = split;
  }
  if (valid.length < 2) {
    return SplitAnalysis(
      trend: SplitTrend.insufficient,
      fastestSplit: fastest,
      slowestSplit: slowest,
    );
  }

  final half = valid.length ~/ 2;
  final first = valid.take(half);
  final second = valid.skip(valid.length - half);
  final firstAvg = first.fold<int>(0, (sum, s) => sum + s.durationS) / half;
  final secondAvg = second.fold<int>(0, (sum, s) => sum + s.durationS) / half;
  final ratio = (secondAvg - firstAvg) / firstAvg;
  final SplitTrend trend;
  if (ratio <= -0.02) {
    trend = SplitTrend.negative;
  } else if (ratio >= 0.02) {
    trend = SplitTrend.positive;
  } else {
    trend = SplitTrend.even;
  }
  return SplitAnalysis(
    trend: trend,
    firstHalfAvgS: firstAvg,
    secondHalfAvgS: secondAvg,
    fastestSplit: fastest,
    slowestSplit: slowest,
  );
}

/// 本周跑量目标完成进度（只读本周已保存记录，不补造）。
@immutable
class WeeklyGoalProgress {
  const WeeklyGoalProgress({required this.goalKm, required this.week})
    : assert(goalKm > 0, 'goalKm 必须大于 0');

  final double goalKm;
  final RunPeriodStats week;

  double get distanceKm => week.distanceM / 1000;

  bool get reached => week.distanceM >= goalKm * 1000 - 1e-6;

  double get fraction =>
      (week.distanceM / (goalKm * 1000)).clamp(0.0, 1.0).toDouble();

  double get remainingKm => math.max(0.0, goalKm - distanceKm);

  int get percent => reached ? 100 : (fraction * 100).floor();

  String get goalLabel {
    final rounded = goalKm.roundToDouble();
    if ((goalKm - rounded).abs() < 0.05) return '${rounded.toInt()} km';
    return '${goalKm.toStringAsFixed(1)} km';
  }
}
