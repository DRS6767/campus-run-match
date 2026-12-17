import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/run/application/run_list_controller.dart';
import 'package:campus_run_match/features/run/data/run_repository.dart';
import 'package:campus_run_match/features/run/data/weekly_goal_store.dart';
import 'package:campus_run_match/features/run/domain/run_insights.dart';
import 'package:campus_run_match/features/run/domain/run_session.dart';
import 'package:campus_run_match/features/run/domain/run_stats.dart';
import 'package:campus_run_match/features/run/presentation/run_detail_page.dart';
import 'package:campus_run_match/features/run/presentation/run_list_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

RunSession _session({
  required String id,
  required DateTime startedAt,
  required double distanceM,
  required int durationS,
  double? avgPace,
  List<RunSplit> splits = const [],
}) => RunSession(
  id: id,
  startedAt: startedAt,
  endedAt: startedAt.add(Duration(seconds: durationS)),
  distanceM: distanceM,
  durationS: durationS,
  avgPaceSPerKm: avgPace ?? (distanceM > 0 ? durationS * 1000 / distanceM : 0),
  points: const [],
  splits: splits,
);

class _MemoryRunRepository implements RunRepository {
  _MemoryRunRepository(this._sessions);

  final List<RunSession> _sessions;

  @override
  Future<List<RunSession>> list() async {
    final copy = [..._sessions];
    copy.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return copy;
  }

  @override
  Future<void> save(RunSession session) async => _sessions.add(session);

  @override
  Future<void> delete(String id) async =>
      _sessions.removeWhere((s) => s.id == id);

  @override
  Future<void> clear() async => _sessions.clear();
}

String _textOf(WidgetTester tester, Key key) =>
    tester.widget<Text>(find.byKey(key)).data!;

void main() {
  group('个人纪录', () {
    test('最远距离、跑满 1 km 的最快均速、最快 1 公里分段', () {
      final a = _session(
        id: 'a',
        startedAt: DateTime(2026, 12, 1, 8),
        distanceM: 5000,
        durationS: 1500,
        splits: const [
          RunSplit(index: 1, durationS: 310),
          RunSplit(index: 2, durationS: 290),
        ],
      );
      final b = _session(
        id: 'b',
        startedAt: DateTime(2026, 12, 10, 8),
        distanceM: 3000,
        durationS: 840,
        splits: const [
          RunSplit(index: 1, durationS: 280),
          RunSplit(index: 2, durationS: 270),
        ],
      );
      final short = _session(
        id: 'c',
        startedAt: DateTime(2026, 12, 12, 8),
        distanceM: 800,
        durationS: 160,
      );

      final records = personalRecords([a, short, b]);
      expect(records.longestRun?.id, 'a');
      expect(records.fastestPaceRun?.id, 'b');
      expect(records.fastestSplit?.session.id, 'b');
      expect(records.fastestSplit?.split.index, 2);
      expect(records.fastestSplit?.split.durationS, 270);

      final shortOnly = personalRecords([short]);
      expect(shortOnly.longestRun?.id, 'c');
      expect(shortOnly.fastestPaceRun, isNull, reason: '不足 1 km 不参与最快均速');
      expect(shortOnly.fastestSplit, isNull);

      expect(personalRecords(const []), same(PersonalRecords.empty));
    });

    test('成绩相同时取更早的一次，与输入顺序无关', () {
      final later = _session(
        id: 'later',
        startedAt: DateTime(2026, 12, 10, 8),
        distanceM: 3000,
        durationS: 900,
      );
      final earlier = _session(
        id: 'earlier',
        startedAt: DateTime(2026, 12, 1, 8),
        distanceM: 3000,
        durationS: 900,
      );
      final records = personalRecords([later, earlier]);
      expect(records.longestRun?.id, 'earlier');
      expect(records.fastestPaceRun?.id, 'earlier');
    });
  });

  group('公里分段趋势', () {
    test('后半程更快 / 更慢 / 持平与奇数分段排除中间公里', () {
      final negative = analyzeSplits(const [
        RunSplit(index: 1, durationS: 300),
        RunSplit(index: 2, durationS: 280),
      ]);
      expect(negative.trend, SplitTrend.negative);
      expect(negative.firstHalfAvgS, 300);
      expect(negative.secondHalfAvgS, 280);
      expect(negative.hasTrend, isTrue);

      final positive = analyzeSplits(const [
        RunSplit(index: 1, durationS: 300),
        RunSplit(index: 2, durationS: 250),
        RunSplit(index: 3, durationS: 310),
      ]);
      expect(positive.trend, SplitTrend.positive);
      expect(positive.firstHalfAvgS, 300, reason: '奇数分段中间公里不参与比较');
      expect(positive.secondHalfAvgS, 310);
      expect(positive.fastestSplit?.index, 2);
      expect(positive.slowestSplit?.index, 3);

      final even = analyzeSplits(const [
        RunSplit(index: 1, durationS: 300),
        RunSplit(index: 2, durationS: 304),
      ]);
      expect(even.trend, SplitTrend.even);
    });

    test('不足两个有效分段不下趋势结论', () {
      final none = analyzeSplits(const []);
      expect(none.trend, SplitTrend.insufficient);
      expect(none.hasTrend, isFalse);

      final one = analyzeSplits(const [
        RunSplit(index: 1, durationS: 300),
        RunSplit(index: 2, durationS: 0),
      ]);
      expect(one.trend, SplitTrend.insufficient);
      expect(one.fastestSplit?.index, 1);
    });
  });

  group('每周目标进度', () {
    test('完成比例、百分比取整、剩余距离与达成状态', () {
      const week = RunPeriodStats(count: 2, distanceM: 12500, durationS: 3600);
      final progress = WeeklyGoalProgress(goalKm: 20, week: week);
      expect(progress.distanceKm, 12.5);
      expect(progress.fraction, closeTo(0.625, 1e-9));
      expect(progress.percent, 62);
      expect(progress.remainingKm, 7.5);
      expect(progress.reached, isFalse);
      expect(progress.goalLabel, '20 km');

      final done = WeeklyGoalProgress(goalKm: 10, week: week);
      expect(done.reached, isTrue);
      expect(done.percent, 100);
      expect(done.fraction, 1);
      expect(done.remainingKm, 0);

      final decimal = WeeklyGoalProgress(
        goalKm: 7.5,
        week: const RunPeriodStats(count: 1, distanceM: 3000, durationS: 900),
      );
      expect(decimal.goalLabel, '7.5 km');
      expect(decimal.percent, 40);
    });
  });

  group('每周目标存储', () {
    test('读取 / 保存 / 取消目标，非法值与异常安全回退', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = WeeklyGoalStore();
      expect(await store.load(), isNull);

      expect(await store.save(20), isTrue);
      expect(await store.load(), 20.0);

      expect(await store.save(null), isTrue);
      expect(await store.load(), isNull);

      expect(await store.save(0), isFalse);
      expect(await store.save(-5), isFalse);
      expect(await store.save(double.nan), isFalse);

      SharedPreferences.setMockInitialValues(<String, Object>{
        weeklyGoalCacheKey: '坏数据',
      });
      expect(await store.load(), isNull);

      SharedPreferences.setMockInitialValues(<String, Object>{
        weeklyGoalCacheKey: 5000.0,
      });
      expect(await store.load(), isNull, reason: '超过 1000 km 视为非法');

      final broken = WeeklyGoalStore(
        prefsFactory: () async => throw StateError('no prefs'),
      );
      expect(await broken.load(), isNull);
      expect(await broken.save(10), isFalse);
    });
  });

  testWidgets('记录页显示本周目标进度与个人纪录，可改目标与取消目标', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      weeklyGoalCacheKey: 10.0,
    });
    final controller = RunListController(
      repository: _MemoryRunRepository([
        _session(
          id: 'today',
          startedAt: DateTime(2026, 12, 17, 8),
          distanceM: 3000,
          durationS: 930,
          splits: const [
            RunSplit(index: 1, durationS: 300),
            RunSplit(index: 2, durationS: 310),
          ],
        ),
        _session(
          id: 'older',
          startedAt: DateTime(2026, 12, 1, 8),
          distanceM: 5000,
          durationS: 1600,
          splits: const [
            RunSplit(index: 1, durationS: 280),
            RunSplit(index: 2, durationS: 320),
          ],
        ),
      ]),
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

    expect(
      _textOf(tester, const ValueKey('weekly-goal-progress')),
      '已跑 3.00 / 10 km',
    );
    expect(_textOf(tester, const ValueKey('weekly-goal-percent')), '30%');
    expect(_textOf(tester, const ValueKey('weekly-goal-status')), '还差 7.00 km');
    expect(_textOf(tester, const ValueKey('run-pr-longest')), '5.00 km');
    expect(_textOf(tester, const ValueKey('run-pr-pace')), "5'10\"");
    expect(_textOf(tester, const ValueKey('run-pr-split')), "4'40\"");

    await tester.tap(find.byKey(const ValueKey('weekly-goal-edit')));
    await tester.pumpAndSettle();
    expect(find.text('每周跑量目标'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('weekly-goal-20')));
    await tester.pumpAndSettle();
    expect(
      _textOf(tester, const ValueKey('weekly-goal-progress')),
      '已跑 3.00 / 20 km',
    );
    expect(_textOf(tester, const ValueKey('weekly-goal-percent')), '15%');
    expect(
      _textOf(tester, const ValueKey('weekly-goal-status')),
      '还差 17.00 km',
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble(weeklyGoalCacheKey), 20.0);

    await tester.tap(find.byKey(const ValueKey('weekly-goal-edit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('weekly-goal-clear')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('weekly-goal-progress')), findsNothing);
    expect(find.text('设目标'), findsOneWidget);
    expect(prefs.get(weeklyGoalCacheKey), isNull);
  });

  testWidgets('详情页显示配速趋势与最快公里，单段不显示趋势', (tester) async {
    final session = _session(
      id: 'split-run',
      startedAt: DateTime(2026, 12, 17, 8),
      distanceM: 3100,
      durationS: 930,
      splits: const [
        RunSplit(index: 1, durationS: 300),
        RunSplit(index: 2, durationS: 280),
        RunSplit(index: 3, durationS: 310),
      ],
    );
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RunDetailPage(session: session),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -260));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('run-split-insight')), findsOneWidget);
    expect(_textOf(tester, const ValueKey('run-split-trend')), '后半程更慢');
    expect(
      _textOf(tester, const ValueKey('run-split-half-paces')),
      "前半程均速 5'00\" · 后半程均速 5'10\"",
    );
    expect(
      _textOf(tester, const ValueKey('run-split-fastest')),
      "最快第 2 公里 · 4'40\"",
    );

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RunDetailPage(
          session: _session(
            id: 'one-split',
            startedAt: DateTime(2026, 12, 17, 8),
            distanceM: 1000,
            durationS: 300,
            splits: const [RunSplit(index: 1, durationS: 300)],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -260));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('run-split-insight')), findsNothing);
  });
}
