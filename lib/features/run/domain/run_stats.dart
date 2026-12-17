import 'run_session.dart';

/// 一个时间段内的跑步汇总（只统计落在 [start, end) 内的记录）。
class RunPeriodStats {
  const RunPeriodStats({
    required this.count,
    required this.distanceM,
    required this.durationS,
  });

  static const RunPeriodStats empty = RunPeriodStats(
    count: 0,
    distanceM: 0,
    durationS: 0,
  );

  final int count;
  final double distanceM;
  final int durationS;

  String get formattedDistance => '${(distanceM / 1000).toStringAsFixed(2)} km';

  String get formattedDuration => formatRunDuration(durationS);

  String get formattedMeta => '$count 次 · $formattedDuration';
}

/// 某一天（本地时区 0 点起）的跑步距离。
class RunDayDistance {
  const RunDayDistance({required this.day, required this.distanceM});

  /// 本地时区当天 0 点。
  final DateTime day;
  final double distanceM;
}

/// 本地时区周一 0 点（周一为一周的开始）。
DateTime startOfWeek(DateTime time) {
  final local = time.toLocal();
  return DateTime(local.year, local.month, local.day - (local.weekday - 1));
}

/// 本地时区当月 1 日 0 点。
DateTime startOfMonth(DateTime time) {
  final local = time.toLocal();
  return DateTime(local.year, local.month, 1);
}

/// 统计开始时间落在 [start, end) 内的记录；按时间点比较，不受时区写法影响。
RunPeriodStats summarizeRuns(
  Iterable<RunSession> sessions, {
  required DateTime start,
  required DateTime end,
}) {
  final startUtc = start.toUtc();
  final endUtc = end.toUtc();
  var count = 0;
  var distanceM = 0.0;
  var durationS = 0;
  for (final session in sessions) {
    final startedUtc = session.startedAt.toUtc();
    if (startedUtc.isBefore(startUtc) || !startedUtc.isBefore(endUtc)) {
      continue;
    }
    count++;
    distanceM += session.distanceM;
    durationS += session.durationS;
  }
  if (count == 0) return RunPeriodStats.empty;
  return RunPeriodStats(
    count: count,
    distanceM: distanceM,
    durationS: durationS,
  );
}

/// 全部记录的累计汇总（不限时间）。
RunPeriodStats totalStats(Iterable<RunSession> sessions) {
  var count = 0;
  var distanceM = 0.0;
  var durationS = 0;
  for (final session in sessions) {
    count++;
    distanceM += session.distanceM;
    durationS += session.durationS;
  }
  if (count == 0) return RunPeriodStats.empty;
  return RunPeriodStats(
    count: count,
    distanceM: distanceM,
    durationS: durationS,
  );
}

/// 本周（周一 00:00 至下周一 00:00，本地时区）。
RunPeriodStats weekStats(
  Iterable<RunSession> sessions, {
  required DateTime now,
}) {
  final start = startOfWeek(now);
  final end = DateTime(start.year, start.month, start.day + 7);
  return summarizeRuns(sessions, start: start, end: end);
}

/// 本月（1 日 00:00 至下月 1 日 00:00，本地时区）。
RunPeriodStats monthStats(
  Iterable<RunSession> sessions, {
  required DateTime now,
}) {
  final start = startOfMonth(now);
  final end = DateTime(start.year, start.month + 1, 1);
  return summarizeRuns(sessions, start: start, end: end);
}

/// 近 7 天（含今天），从 6 天前到今天，按本地自然日汇总距离。
List<RunDayDistance> lastSevenDays(
  Iterable<RunSession> sessions, {
  required DateTime now,
}) {
  final local = now.toLocal();
  final today = DateTime(local.year, local.month, local.day);
  final days = <DateTime>[
    for (var i = 6; i >= 0; i--)
      DateTime(today.year, today.month, today.day - i),
  ];
  final totals = List<double>.filled(days.length, 0);
  for (final session in sessions) {
    final started = session.startedAt.toLocal();
    final sessionDay = DateTime(started.year, started.month, started.day);
    for (var i = 0; i < days.length; i++) {
      if (sessionDay == days[i]) {
        totals[i] += session.distanceM;
        break;
      }
    }
  }
  return <RunDayDistance>[
    for (var i = 0; i < days.length; i++)
      RunDayDistance(day: days[i], distanceM: totals[i]),
  ];
}
