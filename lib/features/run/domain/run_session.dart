import 'package:flutter/foundation.dart';

import '../../../core/geo/geo_utils.dart';

/// 跑步轨迹中的一个点（WGS-84）。
@immutable
class RunPoint {
  const RunPoint({
    required this.coordinate,
    required this.accuracyM,
    required this.tMs,
  });

  final Coordinate coordinate;
  final double accuracyM;

  /// 毫秒时间戳（UTC epoch ms）。
  final int tMs;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'lat': coordinate.lat,
    'lon': coordinate.lon,
    'accuracy_m': accuracyM,
    't_ms': tMs,
  };

  factory RunPoint.fromJson(Map<String, dynamic> json) {
    final lat = json['lat'];
    final lon = json['lon'];
    final accuracy = json['accuracy_m'];
    final tMs = json['t_ms'];
    if (lat is! num || lon is! num || accuracy is! num || tMs is! num) {
      throw const FormatException('run point 字段缺失或类型不对');
    }
    final coordinate = Coordinate(lat.toDouble(), lon.toDouble());
    if (!coordinate.isValid) {
      throw FormatException('run point 坐标非法: $coordinate');
    }
    if (!accuracy.isFinite || accuracy < 0) {
      throw const FormatException('run point accuracy_m 非法');
    }
    return RunPoint(
      coordinate: coordinate,
      accuracyM: accuracy.toDouble(),
      tMs: tMs.toInt(),
    );
  }
}

/// 完成的一公里分段（第 [index] 公里用时 [durationS] 秒）。
@immutable
class RunSplit {
  const RunSplit({required this.index, required this.durationS});

  final int index;
  final int durationS;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'index': index,
    'duration_s': durationS,
  };

  factory RunSplit.fromJson(Map<String, dynamic> json) {
    final index = json['index'];
    final duration = json['duration_s'];
    if (index is! int || index < 1 || duration is! int || duration < 0) {
      throw const FormatException('run split 字段缺失或类型不对');
    }
    return RunSplit(index: index, durationS: duration);
  }
}

/// 一次跑步记录（仅本地，存 `<app documents>/runs/<id>.json`）。
@immutable
class RunSession {
  const RunSession({
    required this.id,
    required this.startedAt,
    required this.endedAt,
    required this.distanceM,
    required this.durationS,
    required this.avgPaceSPerKm,
    required this.points,
    this.splits = const [],
  });

  static const int schemaVersion = 1;

  final String id;
  final DateTime startedAt;
  final DateTime endedAt;
  final double distanceM;
  final int durationS;

  /// 平均配速（秒 / 公里）；距离为 0 时记 0，不编造配速。
  final double avgPaceSPerKm;
  final List<RunPoint> points;

  /// 完整 1 公里分段；旧记录没有该字段时为空列表。
  final List<RunSplit> splits;

  double get distanceKm => distanceM / 1000;

  String get formattedDistance => '${distanceKm.toStringAsFixed(2)} km';

  String get formattedDuration => formatRunDuration(durationS);

  String get formattedPace =>
      formatRunPace(avgPaceSPerKm, distanceM: distanceM);

  /// 平均配速 = 时长（秒）÷ 距离（公里）；距离为 0 时返回 0。
  static double paceSPerKm({
    required double distanceM,
    required int durationS,
  }) => distanceM > 0 ? durationS * 1000 / distanceM : 0;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'schema_version': schemaVersion,
    'id': id,
    'started_at': startedAt.toUtc().toIso8601String(),
    'ended_at': endedAt.toUtc().toIso8601String(),
    'distance_m': distanceM,
    'duration_s': durationS,
    'avg_pace_s_per_km': avgPaceSPerKm,
    'points': [for (final point in points) point.toJson()],
    'splits': [for (final split in splits) split.toJson()],
  };

  factory RunSession.fromJson(Map<String, dynamic> json) {
    final version = json['schema_version'];
    if (version is! int || version != schemaVersion) {
      throw FormatException('不支持的 schema_version: $version');
    }
    final id = json['id'];
    final startedRaw = json['started_at'];
    final endedRaw = json['ended_at'];
    final distance = json['distance_m'];
    final duration = json['duration_s'];
    final pace = json['avg_pace_s_per_km'];
    final rawPoints = json['points'];
    if (id is! String ||
        id.isEmpty ||
        startedRaw is! String ||
        endedRaw is! String ||
        distance is! num ||
        duration is! num ||
        pace is! num ||
        rawPoints is! List) {
      throw const FormatException('run session 字段缺失或类型不对');
    }
    if (!distance.isFinite || distance < 0) {
      throw const FormatException('distance_m 非法');
    }
    if (!pace.isFinite || pace < 0) {
      throw const FormatException('avg_pace_s_per_km 非法');
    }
    final DateTime startedAt;
    final DateTime endedAt;
    try {
      startedAt = DateTime.parse(startedRaw);
      endedAt = DateTime.parse(endedRaw);
    } on FormatException {
      throw const FormatException('started_at / ended_at 不是合法时间');
    }
    final points = <RunPoint>[];
    for (final raw in rawPoints) {
      if (raw is! Map<String, dynamic>) {
        throw const FormatException('run point 不是对象');
      }
      points.add(RunPoint.fromJson(raw));
    }
    final rawSplits = json['splits'];
    if (rawSplits != null && rawSplits is! List) {
      throw const FormatException('run session splits 不是列表');
    }
    final splits = <RunSplit>[];
    if (rawSplits is List) {
      for (final raw in rawSplits) {
        if (raw is! Map<String, dynamic>) {
          throw const FormatException('run split 不是对象');
        }
        splits.add(RunSplit.fromJson(raw));
      }
    }
    return RunSession(
      id: id,
      startedAt: startedAt,
      endedAt: endedAt,
      distanceM: distance.toDouble(),
      durationS: duration.toInt(),
      avgPaceSPerKm: pace.toDouble(),
      points: List.unmodifiable(points),
      splits: List.unmodifiable(splits),
    );
  }
}

/// 00:00（不足 1 小时）或 1:02:03。
String formatRunDuration(int totalSeconds) {
  final s = totalSeconds < 0 ? 0 : totalSeconds;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  if (h > 0) return '$h:${two(m)}:${two(sec)}';
  return '${two(m)}:${two(sec)}';
}

/// 配速 5'00"；没有距离或时间时为 --'--"，不编造数字。
String formatRunPace(double secondsPerKm, {double? distanceM}) {
  if (distanceM != null && distanceM <= 0) return "--'--\"";
  if (!secondsPerKm.isFinite || secondsPerKm <= 0) return "--'--\"";
  final total = secondsPerKm.round();
  final minutes = total ~/ 60;
  final seconds = total % 60;
  return "$minutes'${seconds.toString().padLeft(2, '0')}\"";
}
