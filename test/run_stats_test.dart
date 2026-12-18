import 'dart:io';

import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/run/application/run_list_controller.dart';
import 'package:campus_run_match/features/run/data/run_repository.dart';
import 'package:campus_run_match/features/run/domain/run_session.dart';
import 'package:campus_run_match/features/run/domain/run_stats.dart';
import 'package:campus_run_match/features/run/presentation/run_list_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

RunSession _session({
  required String id,
  required DateTime startedAt,
  required double distanceM,
  required int durationS,
}) => RunSession(
  id: id,
  startedAt: startedAt,
  endedAt: startedAt.add(Duration(seconds: durationS)),
  distanceM: distanceM,
  durationS: durationS,
  avgPaceSPerKm: RunSession.paceSPerKm(
    distanceM: distanceM,
    durationS: durationS,
  ),
  points: const [],
);

class _SeededRunRepository extends RunRepository {
  _SeededRunRepository(this.sessions)
    : super(directoryProvider: () async => Directory.systemTemp);

  final List<RunSession> sessions;

  @override
  Future<List<RunSession>> list() async {
    return [...sessions]..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  }
}

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data!;

void main() {
  group('RunStats 时间口径', () {
    test('startOfWeek 以周一为起点（含跨月 / 跨年 / 周日）', () {
      expect(startOfWeek(DateTime(2026, 12, 17, 18)), DateTime(2026, 12, 14));
      expect(startOfWeek(DateTime(2026, 12, 14, 0)), DateTime(2026, 12, 14));
      expect(startOfWeek(DateTime(2026, 12, 20, 23)), DateTime(2026, 12, 14));
      // 2027-01-01 是周五，所在周从 2026-12-28 开始。
      expect(startOfWeek(DateTime(2027, 1, 1, 9)), DateTime(2026, 12, 28));
      expect(startOfMonth(DateTime(2027, 1, 1, 9)), DateTime(2027, 1, 1));
    });

    test('weekStats 只统计本周一 00:00 到下周一 00:00（左闭右开）', () {
      final now = DateTime(2026, 12, 17, 18); // 周四
      final sessions = [
        _session(
          id: 'sun_before',
          startedAt: DateTime(2026, 12, 13, 23, 59),
          distanceM: 999,
          durationS: 99,
        ),
        _session(
          id: 'mon_start',
          startedAt: DateTime(2026, 12, 14),
          distanceM: 1000,
          durationS: 360,
        ),
        _session(
          id: 'thu',
          startedAt: DateTime(2026, 12, 17, 9),
          distanceM: 2000,
          durationS: 600,
        ),
        _session(
          id: 'sun_end',
          startedAt: DateTime(2026, 12, 20, 23, 59),
          distanceM: 500,
          durationS: 120,
        ),
        _session(
          id: 'next_mon',
          startedAt: DateTime(2026, 12, 21),
          distanceM: 777,
          durationS: 77,
        ),
      ];

      final week = weekStats(sessions, now: now);
      expect(week.count, 3);
      expect(week.distanceM, 3500);
      expect(week.durationS, 1080);
      expect(week.formattedDistance, '3.50 km');
      expect(week.formattedDuration, '18:00');
      expect(week.formattedMeta, '3 次 · 18:00');
    });

    test('monthStats 只统计本月 1 日到下月 1 日，跨年也正确', () {
      final sessions = [
        _session(
          id: 'nov',
          startedAt: DateTime(2026, 11, 30, 23, 59),
          distanceM: 4000,
          durationS: 1200,
        ),
        _session(
          id: 'dec_start',
          startedAt: DateTime(2026, 12, 1),
          distanceM: 1000,
          durationS: 300,
        ),
        _session(
          id: 'dec_mid',
          startedAt: DateTime(2026, 12, 17, 9),
          distanceM: 2000,
          durationS: 500,
        ),
        _session(
          id: 'jan_next',
          startedAt: DateTime(2027, 1, 1),
          distanceM: 999,
          durationS: 99,
        ),
      ];

      final dec = monthStats(sessions, now: DateTime(2026, 12, 17, 18));
      expect(dec.count, 2);
      expect(dec.distanceM, 3000);
      expect(dec.durationS, 800);
      expect(dec.formattedDistance, '3.00 km');
      expect(dec.formattedDuration, '13:20');

      final decFromJan = monthStats(sessions, now: DateTime(2027, 1, 1, 9));
      expect(decFromJan.count, 1);
      expect(decFromJan.distanceM, 999);
      expect(decFromJan.durationS, 99);
    });

    test('lastSevenDays 返回含今天的 7 个本地自然日并合并同日记录', () {
      final now = DateTime(2026, 12, 17, 18); // 周四
      final sessions = [
        _session(
          id: 'too_old',
          startedAt: DateTime(2026, 12, 10, 23, 59),
          distanceM: 999,
          durationS: 60,
        ),
        _session(
          id: 'day0',
          startedAt: DateTime(2026, 12, 11),
          distanceM: 100,
          durationS: 30,
        ),
        _session(
          id: 'day4_morning',
          startedAt: DateTime(2026, 12, 15, 8),
          distanceM: 200,
          durationS: 60,
        ),
        _session(
          id: 'day4_evening',
          startedAt: DateTime(2026, 12, 15, 21),
          distanceM: 300,
          durationS: 90,
        ),
        _session(
          id: 'today_late',
          startedAt: DateTime(2026, 12, 17, 23, 59),
          distanceM: 400,
          durationS: 100,
        ),
      ];

      final days = lastSevenDays(sessions, now: now);
      expect(days, hasLength(7));
      expect(days.map((d) => d.day).toList(), [
        DateTime(2026, 12, 11),
        DateTime(2026, 12, 12),
        DateTime(2026, 12, 13),
        DateTime(2026, 12, 14),
        DateTime(2026, 12, 15),
        DateTime(2026, 12, 16),
        DateTime(2026, 12, 17),
      ]);
      expect(days.map((d) => d.distanceM).toList(), [
        100.0,
        0.0,
        0.0,
        0.0,
        500.0,
        0.0,
        400.0,
      ]);
    });

    test('空时段返回零汇总，不编造数字', () {
      final empty = weekStats(const [], now: DateTime(2026, 12, 17));
      expect(empty.count, 0);
      expect(empty.distanceM, 0);
      expect(empty.durationS, 0);
      expect(empty.formattedDistance, '0.00 km');
      expect(empty.formattedDuration, '00:00');
      expect(empty.formattedMeta, '0 次 · 00:00');
    });
  });

  testWidgets('记录页显示本周 / 本月汇总、近 7 天柱状图和记录列表', (tester) async {
    final sessions = [
      _session(
        id: 'r1',
        startedAt: DateTime(2026, 12, 14, 8),
        distanceM: 1000,
        durationS: 360,
      ),
      _session(
        id: 'r2',
        startedAt: DateTime(2026, 12, 15, 7),
        distanceM: 2000,
        durationS: 720,
      ),
      _session(
        id: 'r3',
        startedAt: DateTime(2026, 12, 17, 9),
        distanceM: 500,
        durationS: 180,
      ),
      _session(
        id: 'r4',
        startedAt: DateTime(2026, 12, 1, 9),
        distanceM: 3000,
        durationS: 900,
      ),
      _session(
        id: 'r5',
        startedAt: DateTime(2026, 11, 30, 9),
        distanceM: 4000,
        durationS: 1200,
      ),
    ];
    final controller = RunListController(
      repository: _SeededRunRepository(sessions),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RunListPage(
          controller: controller,
          clock: () => DateTime(2026, 12, 17, 18),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(_textOf(tester, 'run-week-distance'), '3.50 km');
    expect(_textOf(tester, 'run-week-meta'), '3 次 · 21:00');
    expect(_textOf(tester, 'run-month-distance'), '6.50 km');
    expect(_textOf(tester, 'run-month-meta'), '4 次 · 36:00');

    // 近 7 天：12/11（五）到 12/17（四）；12/14 占最大值的 1/2，12/17 占 1/4。
    expect(_textOf(tester, 'run-day-label-0'), '五');
    expect(_textOf(tester, 'run-day-label-3'), '一');
    expect(_textOf(tester, 'run-day-label-6'), '四');
    double barHeight(int index) =>
        tester.getSize(find.byKey(ValueKey('run-day-bar-$index'))).height;
    expect(barHeight(0), 8); // 无记录：基线
    expect(barHeight(3), 48); // 1000 / 2000
    expect(barHeight(4), 88); // 最大值 2000
    expect(barHeight(5), 8);
    expect(barHeight(6), 32); // 500 / 2000

    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('run-row-r1')), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('run-row-r5')), findsOneWidget);
  });

  testWidgets('没有记录时不显示统计，保持空状态', (tester) async {
    final controller = RunListController(
      repository: _SeededRunRepository(const []),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RunListPage(
          controller: controller,
          clock: () => DateTime(2026, 12, 17, 18),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('还没有跑步记录'), findsOneWidget);
    expect(find.byKey(const ValueKey('run-week-distance')), findsNothing);
    expect(find.byKey(const ValueKey('run-day-bar-0')), findsNothing);
  });

  testWidgets('统计缓存按自然日失效：跨到下周一后本周统计归零', (tester) async {
    final sessions = [
      _session(
        id: 'r1',
        startedAt: DateTime(2026, 12, 14, 8),
        distanceM: 1000,
        durationS: 360,
      ),
    ];
    final controller = RunListController(
      repository: _SeededRunRepository(sessions),
    );
    addTearDown(controller.dispose);
    var now = DateTime(2026, 12, 17, 18);
    Widget buildPage() => CupertinoApp(
      theme: AppTheme.light(),
      home: RunListPage(controller: controller, clock: () => now),
    );

    await tester.pumpWidget(buildPage());
    await tester.pumpAndSettle();
    expect(_textOf(tester, 'run-week-distance'), '1.00 km');

    // 同一记录列表跨到下周二：缓存按本地自然日失效并重算本周 / 本月统计。
    now = DateTime(2026, 12, 22, 9);
    await tester.pumpWidget(buildPage());
    await tester.pumpAndSettle();
    expect(_textOf(tester, 'run-week-distance'), '0.00 km');
    expect(_textOf(tester, 'run-month-distance'), '1.00 km');
  });
}
