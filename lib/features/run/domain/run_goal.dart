import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'run_session.dart';

/// 单次跑步距离目标可选项（公里）。
const List<double> runGoalPresetsKm = <double>[2, 3, 5, 10];

/// 目标配速可选项（秒 / 公里）：5'00" / 5'30" / 6'00" / 6'30" / 7'00"。
const List<int> runPaceGoalPresetsS = <int>[300, 330, 360, 390, 420];

/// 目标标签：整数显示「5 km」，非整数保留 1 位小数。
String formatRunGoalLabel(double goalKm) {
  final rounded = goalKm.roundToDouble();
  if ((goalKm - rounded).abs() < 0.05) return '${rounded.toInt()} km';
  return '${goalKm.toStringAsFixed(1)} km';
}

/// 跑步中的距离目标进度：只根据当前这次跑步的实时数据计算，不上传。
@immutable
class RunGoalProgress {
  const RunGoalProgress({
    required this.goalKm,
    required this.distanceM,
    required this.durationS,
    required this.avgPaceSPerKm,
  }) : assert(goalKm > 0, 'goalKm 必须大于 0');

  final double goalKm;
  final double distanceM;
  final int durationS;

  /// 当前平均配速（秒 / 公里）；没有距离时为 0，不估算剩余时间。
  final double avgPaceSPerKm;

  double get distanceKm => distanceM / 1000;

  bool get reached => distanceM >= goalKm * 1000 - 1e-6;

  double get fraction =>
      (distanceM / (goalKm * 1000)).clamp(0.0, 1.0).toDouble();

  double get remainingKm => math.max(0.0, goalKm - distanceKm);

  int get percent => reached ? 100 : (fraction * 100).floor();

  String get goalLabel => formatRunGoalLabel(goalKm);

  /// 按当前平均配速估算剩余时间（秒）；没有配速或已达成目标时为 null。
  int? get estimatedRemainingS {
    if (reached || remainingKm <= 0) return null;
    if (!avgPaceSPerKm.isFinite || avgPaceSPerKm <= 0) return null;
    final estimate = (remainingKm * avgPaceSPerKm).round();
    return estimate < 1 ? 1 : estimate;
  }

  /// 进度条下方状态：目标已达成 / 还差 X km（有配速时附预计时间）。
  String get statusText {
    if (reached) return '目标已达成';
    final remaining = '还差 ${remainingKm.toStringAsFixed(2)} km';
    final estimate = estimatedRemainingS;
    if (estimate == null) return remaining;
    return '$remaining · 按当前配速约 ${formatRunDuration(estimate)}';
  }
}

/// 安全构造进度：负距离 / 非有限值按 0 处理，避免进度条越界。
RunGoalProgress runGoalProgress({
  required double goalKm,
  required double distanceM,
  required int durationS,
  required double avgPaceSPerKm,
}) => RunGoalProgress(
  goalKm: goalKm,
  distanceM: distanceM.isFinite && distanceM > 0 ? distanceM : 0,
  durationS: durationS < 0 ? 0 : durationS,
  avgPaceSPerKm: avgPaceSPerKm.isFinite && avgPaceSPerKm > 0
      ? avgPaceSPerKm
      : 0,
);

/// 目标配速提示：当前平均配速与目标相差不超过 5 秒算「配速稳定」。
@immutable
class PaceGuidance {
  const PaceGuidance({
    required this.targetSPerKm,
    required this.avgPaceSPerKm,
    required this.distanceM,
  }) : assert(targetSPerKm > 0, 'targetSPerKm 必须大于 0');

  final int targetSPerKm;

  /// 当前平均配速（秒 / 公里）；没有距离时为 0。
  final double avgPaceSPerKm;
  final double distanceM;

  bool get hasPace =>
      distanceM.isFinite &&
      distanceM > 0 &&
      avgPaceSPerKm.isFinite &&
      avgPaceSPerKm > 0;

  /// 当前平均配速 − 目标配速（秒，四舍五入）；正数表示比目标慢。
  int? get deltaS => hasPace ? (avgPaceSPerKm - targetSPerKm).round() : null;

  bool get isOnTarget => deltaS != null && deltaS!.abs() <= 5;

  bool get isFaster => deltaS != null && deltaS! < -5;

  bool get isSlower => deltaS != null && deltaS! > 5;

  String get targetLabel => formatRunPace(targetSPerKm.toDouble());

  /// 一行提示：等待配速 / 配速稳定 / 比目标快或慢多少秒每公里。
  String get message {
    final delta = deltaS;
    if (delta == null) return '目标配速 $targetLabel · 等待配速';
    if (delta.abs() <= 5) return '目标配速 $targetLabel · 配速稳定';
    if (delta < 0) return '比目标快 ${delta.abs()} 秒/km · 目标 $targetLabel';
    return '比目标慢 $delta 秒/km · 目标 $targetLabel';
  }
}

/// 安全构造配速提示：没有距离或配速时只显示目标并等待配速。
PaceGuidance runPaceGuidance({
  required int targetSPerKm,
  required double avgPaceSPerKm,
  required double distanceM,
}) => PaceGuidance(
  targetSPerKm: targetSPerKm,
  avgPaceSPerKm: avgPaceSPerKm.isFinite && avgPaceSPerKm > 0
      ? avgPaceSPerKm
      : 0,
  distanceM: distanceM.isFinite && distanceM > 0 ? distanceM : 0,
);
