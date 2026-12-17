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
}) {
  return RunSession(
    id: id,
    startedAt: startedAt,
    endedAt: startedAt.add(Duration(seconds: durationS)),
    distanceM: distanceM,
    durationS: durationS,
    avgPaceSPerKm: 360,
    points: const [],
  );
}

class _MemoryRunRepository extends RunRepository {
  _MemoryRunRepository(List<RunSession> initial) : _sessions = [...initial];

  final List<RunSession> _sessions;

  @override
  Future<void> save(RunSession session) async {
    _sessions.removeWhere((s) => s.id == session.id);
    _sessions.add(session);
  }

  @override
  Future<List<RunSession>> list() async {
    final copy = [..._sessions];
    copy.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return copy;
  }

  @override
  Future<void> delete(String id) async =>
      _sessions.removeWhere((s) => s.id == id);

  @override
  Future<void> clear() async => _sessions.clear();
}

String _totalText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('run-total-summary'))).data!;

void main() {
  test('累计汇总统计全部记录，空列表返回零', () {
    final total = totalStats([
      _session(
        id: 'a',
        startedAt: DateTime(2025, 1, 1),
        distanceM: 3000,
        durationS: 900,
      ),
      _session(
        id: 'b',
        startedAt: DateTime(2026, 12, 17),
        distanceM: 1500,
        durationS: 450,
      ),
    ]);
    expect(total.count, 2);
    expect(total.distanceM, 4500);
    expect(total.durationS, 1350);
    expect(total.formattedDistance, '4.50 km');

    final empty = totalStats(const []);
    expect(empty.count, 0);
    expect(empty.distanceM, 0);
    expect(empty.durationS, 0);
  });

  testWidgets('记录页显示全部记录的累计里程、次数与时长', (tester) async {
    final repository = _MemoryRunRepository([
      _session(
        id: 'today',
        startedAt: DateTime(2026, 12, 17, 8),
        distanceM: 1000,
        durationS: 300,
      ),
      _session(
        id: 'last-month',
        startedAt: DateTime(2026, 11, 30, 8),
        distanceM: 4000,
        durationS: 900,
      ),
      _session(
        id: 'old',
        startedAt: DateTime(2025, 3, 1, 8),
        distanceM: 2500,
        durationS: 600,
      ),
    ]);
    final controller = RunListController(repository: repository);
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

    expect(find.text('累计'), findsOneWidget);
    expect(_totalText(tester), '7.50 km · 3 次 · 30:00');
  });

  testWidgets('删除记录后累计汇总同步更新', (tester) async {
    final repository = _MemoryRunRepository([
      _session(
        id: 'today',
        startedAt: DateTime(2026, 12, 17, 8),
        distanceM: 1000,
        durationS: 300,
      ),
      _session(
        id: 'old',
        startedAt: DateTime(2025, 3, 1, 8),
        distanceM: 2500,
        durationS: 600,
      ),
    ]);
    final controller = RunListController(repository: repository);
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
    expect(_totalText(tester), '3.50 km · 2 次 · 15:00');

    await controller.delete('old');
    await tester.pumpAndSettle();
    expect(_totalText(tester), '1.00 km · 1 次 · 05:00');
  });
}
