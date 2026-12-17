import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/run/application/run_list_controller.dart';
import 'package:campus_run_match/features/run/data/run_repository.dart';
import 'package:campus_run_match/features/run/domain/run_month_groups.dart';
import 'package:campus_run_match/features/run/domain/run_session.dart';
import 'package:campus_run_match/features/run/presentation/run_list_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

RunSession _session({
  required String id,
  required DateTime startedAt,
  double distanceM = 2500,
}) {
  return RunSession(
    id: id,
    startedAt: startedAt,
    endedAt: startedAt.add(const Duration(seconds: 900)),
    distanceM: distanceM,
    durationS: 900,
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

void main() {
  test('按月分组：月份从新到旧，组内按开始时间倒序并汇总次数与距离', () {
    final groups = groupRunsByMonth([
      _session(
        id: 'dec5',
        startedAt: DateTime(2026, 12, 5, 7),
        distanceM: 3000,
      ),
      _session(
        id: 'nov20',
        startedAt: DateTime(2026, 11, 20, 7),
        distanceM: 2000,
      ),
      _session(
        id: 'dec1',
        startedAt: DateTime(2026, 12, 1, 7),
        distanceM: 1500,
      ),
      _session(
        id: 'last-year',
        startedAt: DateTime(2025, 12, 31, 7),
        distanceM: 1000,
      ),
    ]);

    expect(groups.map((g) => '${g.year}-${g.month}'), [
      '2026-12',
      '2026-11',
      '2025-12',
    ]);
    expect(groups.first.sessions.map((s) => s.id), ['dec5', 'dec1']);
    expect(groups.first.label, '2026年12月');
    expect(groups.first.count, 2);
    expect(groups.first.distanceM, 4500);
    expect(groups.first.summary, '2 次 · 4.50 km');
    expect(groups[1].summary, '1 次 · 2.00 km');
    expect(groups[2].label, '2025年12月');
  });

  test('按月分组：空列表返回空', () {
    expect(groupRunsByMonth(const []), isEmpty);
  });

  testWidgets('记录页按月显示分组标题与小计', (tester) async {
    final repository = _MemoryRunRepository([
      _session(
        id: 'dec1',
        startedAt: DateTime(2026, 12, 1, 7),
        distanceM: 1500,
      ),
      _session(
        id: 'dec5',
        startedAt: DateTime(2026, 12, 5, 7),
        distanceM: 2500,
      ),
      _session(
        id: 'nov3',
        startedAt: DateTime(2026, 11, 3, 7),
        distanceM: 5000,
      ),
    ]);
    final controller = RunListController(repository: repository);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RunListPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();

    expect(find.text('2026年12月'), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('run-month-summary-2026-12')))
          .data,
      '2 次 · 4.00 km',
    );
    expect(find.text('2026年11月'), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('run-month-summary-2026-11')))
          .data,
      '1 次 · 5.00 km',
    );
    final decTop = tester
        .getTopLeft(find.byKey(const ValueKey('run-month-2026-12')))
        .dy;
    final novTop = tester
        .getTopLeft(find.byKey(const ValueKey('run-month-2026-11')))
        .dy;
    expect(decTop, lessThan(novTop));
  });

  testWidgets('删除记录后当月小计同步更新', (tester) async {
    final repository = _MemoryRunRepository([
      _session(
        id: 'run_1',
        startedAt: DateTime(2026, 12, 5, 7),
        distanceM: 2500,
      ),
      _session(
        id: 'run_2',
        startedAt: DateTime(2026, 12, 1, 7),
        distanceM: 1500,
      ),
    ]);
    final controller = RunListController(repository: repository);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RunListPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('run-month-summary-2026-12')))
          .data,
      '2 次 · 4.00 km',
    );

    await controller.delete('run_1');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('run-detail-open-run_1')), findsNothing);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('run-month-summary-2026-12')))
          .data,
      '1 次 · 1.50 km',
    );
  });
}
