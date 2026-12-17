import 'run_session.dart';

/// 按月分组的跑步记录（本地时区自然月），组内保持传入顺序（按开始时间倒序）。
class RunMonthGroup {
  const RunMonthGroup({
    required this.year,
    required this.month,
    required this.sessions,
    required this.distanceM,
  });

  final int year;
  final int month;
  final List<RunSession> sessions;
  final double distanceM;

  String get label => '$year年$month月';

  int get count => sessions.length;

  String get summary =>
      '$count 次 · ${(distanceM / 1000).toStringAsFixed(2)} km';
}

class _MonthBucket {
  _MonthBucket({required this.year, required this.month});

  final int year;
  final int month;
  final List<RunSession> sessions = <RunSession>[];
  double distanceM = 0;
}

/// 把跑步记录按本地时区自然月分组：月份从新到旧，组内按 `startedAt` 倒序。
List<RunMonthGroup> groupRunsByMonth(Iterable<RunSession> sessions) {
  final sorted = [...sessions]
    ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  final buckets = <String, _MonthBucket>{};
  for (final session in sorted) {
    final local = session.startedAt.toLocal();
    final key = '${local.year}-${local.month}';
    final bucket = buckets.putIfAbsent(
      key,
      () => _MonthBucket(year: local.year, month: local.month),
    );
    bucket.sessions.add(session);
    bucket.distanceM += session.distanceM;
  }
  return [
    for (final bucket in buckets.values)
      RunMonthGroup(
        year: bucket.year,
        month: bucket.month,
        sessions: List.unmodifiable(bucket.sessions),
        distanceM: bucket.distanceM,
      ),
  ];
}
