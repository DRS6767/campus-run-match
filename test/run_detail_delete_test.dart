import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/core/widgets/secondary_button.dart';
import 'package:campus_run_match/features/run/application/run_list_controller.dart';
import 'package:campus_run_match/features/run/data/run_repository.dart';
import 'package:campus_run_match/features/run/domain/run_session.dart';
import 'package:campus_run_match/features/run/presentation/run_detail_page.dart';
import 'package:campus_run_match/features/run/presentation/run_list_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

RunSession _session({
  required String id,
  int hour = 8,
  double distanceM = 2500,
}) {
  final start = DateTime(2026, 12, 17, hour, 30);
  return RunSession(
    id: id,
    startedAt: start,
    endedAt: start.add(const Duration(seconds: 900)),
    distanceM: distanceM,
    durationS: 900,
    avgPaceSPerKm: 360,
    points: const [],
  );
}

class _MemoryRunRepository extends RunRepository {
  _MemoryRunRepository(List<RunSession> initial, {this.throwOnDelete = false})
    : _sessions = [...initial];

  final List<RunSession> _sessions;
  final bool throwOnDelete;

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
  Future<void> delete(String id) async {
    if (throwOnDelete) throw StateError('delete failed');
    _sessions.removeWhere((s) => s.id == id);
  }

  @override
  Future<void> clear() async => _sessions.clear();
}

Future<void> _pumpDetail(
  WidgetTester tester, {
  required RunSession session,
  required Future<bool> Function() onDelete,
}) async {
  await tester.pumpWidget(
    CupertinoApp(
      theme: AppTheme.light(),
      home: RunDetailPage(session: session, onDelete: onDelete),
    ),
  );
  await tester.pumpAndSettle();
  await tester.drag(find.byType(ListView), const Offset(0, -800));
  await tester.pumpAndSettle();
}

void main() {
  test('RunListController.delete 成功返回 true，失败回滚并返回 false', () async {
    final okRepo = _MemoryRunRepository([_session(id: 'run_1')]);
    final okController = RunListController(repository: okRepo);
    addTearDown(okController.dispose);
    await okController.load();
    expect(okController.sessions, hasLength(1));
    expect(await okController.delete('run_1'), isTrue);
    expect(okController.sessions, isEmpty);

    final badRepo = _MemoryRunRepository([
      _session(id: 'run_1'),
    ], throwOnDelete: true);
    final badController = RunListController(repository: badRepo);
    addTearDown(badController.dispose);
    await badController.load();
    expect(await badController.delete('run_1'), isFalse);
    expect(badController.sessions, hasLength(1));
  });

  testWidgets('详情页删除入口需二次确认，取消不删除', (tester) async {
    var calls = 0;
    await _pumpDetail(
      tester,
      session: _session(id: 'run_1'),
      onDelete: () async {
        calls++;
        return true;
      },
    );
    final button = find.byKey(const ValueKey('delete-run-button'));
    expect(button, findsOneWidget);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.text('删除这条记录？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.byType(RunDetailPage), findsOneWidget);
  });

  testWidgets('确认删除成功后关闭详情页', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => CupertinoPageScaffold(
            child: Center(
              child: CupertinoButton(
                key: const ValueKey('open-detail'),
                onPressed: () => Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                    builder: (_) => RunDetailPage(
                      session: _session(id: 'run_1'),
                      onDelete: () async {
                        calls++;
                        return true;
                      },
                    ),
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-detail')));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -800));
    await tester.pumpAndSettle();

    final button = find.byKey(const ValueKey('delete-run-button'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-delete-run-detail')));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(find.byType(RunDetailPage), findsNothing);
    expect(find.byKey(const ValueKey('open-detail')), findsOneWidget);
  });

  testWidgets('删除失败提示可重试且停留在详情页', (tester) async {
    var calls = 0;
    await _pumpDetail(
      tester,
      session: _session(id: 'run_1'),
      onDelete: () async {
        calls++;
        return false;
      },
    );
    final button = find.byKey(const ValueKey('delete-run-button'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-delete-run-detail')));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(find.text('删除失败'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.byType(RunDetailPage), findsOneWidget);
    expect(tester.widget<SecondaryButton>(button).onPressed, isNotNull);
  });

  testWidgets('记录页进入详情删除后返回列表，记录与仓库同步移除', (tester) async {
    final repository = _MemoryRunRepository([
      _session(id: 'run_1', hour: 8),
      _session(id: 'run_2', hour: 7, distanceM: 1000),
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
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('run-detail-open-run_1')), findsOneWidget);
    expect(find.byKey(const ValueKey('run-detail-open-run_2')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('run-detail-open-run_1')));
    await tester.pumpAndSettle();
    expect(find.byType(RunDetailPage), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -800));
    await tester.pumpAndSettle();
    final button = find.byKey(const ValueKey('delete-run-button'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-delete-run-detail')));
    await tester.pumpAndSettle();

    expect(find.byType(RunDetailPage), findsNothing);
    expect(find.byKey(const ValueKey('run-detail-open-run_1')), findsNothing);
    expect(find.byKey(const ValueKey('run-detail-open-run_2')), findsOneWidget);
    expect(controller.sessions.map((s) => s.id), ['run_2']);
    expect((await repository.list()).map((s) => s.id), ['run_2']);
  });
}
