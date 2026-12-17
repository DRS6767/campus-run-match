import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'run_session.dart';

/// 单次跑步距离目标可选项（公里）。
const List<double> runGoalPresetsKm = <double>[2, 3, 5, 10];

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
