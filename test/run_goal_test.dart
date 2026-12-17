import 'dart:async';

import 'package:campus_run_match/core/geo/geo_utils.dart';
import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/domain/location_fix.dart';
import 'package:campus_run_match/features/location/data/location_service.dart';
import 'package:campus_run_match/features/run/application/run_list_controller.dart';
import 'package:campus_run_match/features/run/data/run_goal_store.dart';
import 'package:campus_run_match/features/run/data/run_repository.dart';
import 'package:campus_run_match/features/run/domain/run_goal.dart';
import 'package:campus_run_match/features/run/domain/run_session.dart';
import 'package:campus_run_match/features/run/presentation/run_tracking_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class _FakeRunLocationService implements LocationService {
  final StreamController<LocationFix> controller =
      StreamController<LocationFix>.broadcast();

  @override
  Future<LocationFix> getCurrentFix() async => _fixAt(
    const Coordinate(23.041452, 113.377235),
    at: DateTime.utc(2026, 12, 17, 8, 30),
  );

  @override
  Stream<LocationFix> watchForeground() => controller.stream;

  void emit(LocationFix fix) => controller.add(fix);

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> openLocationSettings() async => true;

  Future<void> close() => controller.close();
}

class _MemoryRunRepository implements RunRepository {
  @override
  Future<void> save(RunSession session) async {}

  @override
  Future<List<RunSession>> list() async => const <RunSession>[];

  @override
  Future<void> delete(String id) async {}

  @override
  Future<void> clear() async {}
}

LocationFix _fixAt(Coordinate coordinate, {required DateTime at}) =>
    LocationFix(
      coordinate: coordinate,
      accuracyM: 8,
      source: LocationSource.gps,
      at: at,
    );

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data!;

Future<void> _openTrackingPage(
  WidgetTester tester, {
  required _FakeRunLocationService service,
  required RunListController runController,
}) async {
  await tester.pumpWidget(
    CupertinoApp(
      theme: AppTheme.light(),
      home: RunTrackingPage(
        runController: runController,
        locationService: service,
        tileProvider: _FakeTileProvider(),
        initialCenter: const Coordinate(23.041452, 113.377235),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('跑步距离目标进度', () {
    test('进度、百分比、剩余距离与按当前配速估算剩余时间', () {
      final progress = runGoalProgress(
        goalKm: 5,
        distanceM: 2500,
        durationS: 750,
        avgPaceSPerKm: 300,
      );
      expect(progress.goalLabel, '5 km');
      expect(progress.reached, isFalse);
      expect(progress.fraction, closeTo(0.5, 1e-9));
      expect(progress.percent, 50);
      expect(progress.remainingKm, closeTo(2.5, 1e-9));
      expect(progress.estimatedRemainingS, 750);
      expect(progress.statusText, '还差 2.50 km · 按当前配速约 12:30');
    });

    test('没有配速不估算剩余时间，达成后封顶 100% 且不编造预计', () {
      final noPace = runGoalProgress(
        goalKm: 3,
        distanceM: 1000,
        durationS: 0,
        avgPaceSPerKm: 0,
      );
      expect(noPace.percent, 33, reason: '百分比向下取整');
      expect(noPace.estimatedRemainingS, isNull);
      expect(noPace.statusText, '还差 2.00 km');

      final reached = runGoalProgress(
        goalKm: 2,
        distanceM: 2100,
        durationS: 600,
        avgPaceSPerKm: 285.7,
      );
      expect(reached.reached, isTrue);
      expect(reached.fraction, 1);
      expect(reached.percent, 100);
      expect(reached.remainingKm, 0);
      expect(reached.estimatedRemainingS, isNull);
      expect(reached.statusText, '目标已达成');

      final clamped = runGoalProgress(
        goalKm: 3,
        distanceM: double.nan,
        durationS: -5,
        avgPaceSPerKm: double.infinity,
      );
      expect(clamped.distanceM, 0);
      expect(clamped.durationS, 0);
      expect(clamped.estimatedRemainingS, isNull);
      expect(formatRunGoalLabel(2.5), '2.5 km');
    });

    test('目标存储：读取 / 保存 / 取消 / 非法值 / 异常安全', () async {
      final store = RunGoalStore();
      expect(await store.load(), isNull);
      expect(await store.save(5), isTrue);
      expect(await store.load(), 5);
      expect(await store.save(null), isTrue);
      expect(await store.load(), isNull);
      expect(await store.save(0), isFalse);
      expect(await store.save(101), isFalse);
      expect(await store.save(double.nan), isFalse);

      final broken = RunGoalStore(
        prefsFactory: () async => throw Exception('prefs unavailable'),
      );
      expect(await broken.load(), isNull);
      expect(await broken.save(3), isFalse);
    });
  });

  group('跑步页距离目标', () {
    testWidgets('预置目标显示进度，可改目标并保存，也可取消目标', (tester) async {
      SharedPreferences.setMockInitialValues({'run_goal_km_v1': 3.0});
      final runController = RunListController(
        repository: _MemoryRunRepository(),
      );
      addTearDown(runController.dispose);
      final service = _FakeRunLocationService();
      addTearDown(service.close);

      await _openTrackingPage(
        tester,
        service: service,
        runController: runController,
      );
      expect(find.text('目标 3 km'), findsOneWidget);
      expect(_textOf(tester, 'run-goal-progress-text'), '已跑 0.00 / 3 km');
      expect(_textOf(tester, 'run-goal-percent'), '0%');
      expect(_textOf(tester, 'run-goal-status'), '还差 3.00 km');
      expect(find.byKey(const ValueKey('run-goal-bar')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('run-goal-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('跑步距离目标'), findsOneWidget);
      expect(find.text('3 km（当前）'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('run-goal-5')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('目标 5 km'), findsOneWidget);
      expect(_textOf(tester, 'run-goal-progress-text'), '已跑 0.00 / 5 km');
      expect(_textOf(tester, 'run-goal-status'), '还差 5.00 km');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble(runGoalCacheKey), 5);

      await tester.tap(find.byKey(const ValueKey('run-goal-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('run-goal-clear')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('设目标'), findsOneWidget);
      expect(find.byKey(const ValueKey('run-goal-bar')), findsNothing);
      expect(prefs.containsKey(runGoalCacheKey), isFalse);
    });

    testWidgets('跑步中实时更新进度、预计剩余时间与「目标已达成」', (tester) async {
      SharedPreferences.setMockInitialValues({'run_goal_km_v1': 2.0});
      final runController = RunListController(
        repository: _MemoryRunRepository(),
      );
      addTearDown(runController.dispose);
      final service = _FakeRunLocationService();
      addTearDown(service.close);

      await _openTrackingPage(
        tester,
        service: service,
        runController: runController,
      );
      final start = DateTime.utc(2026, 12, 17, 8, 30);
      service.emit(_fixAt(const Coordinate(23.041452, 113.377235), at: start));
      await tester.pump();
      // 往北约 1 km（纬度 +0.009°）。
      service.emit(
        _fixAt(
          const Coordinate(23.050452, 113.377235),
          at: start.add(const Duration(seconds: 120)),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 120));

      expect(_textOf(tester, 'run-goal-progress-text'), '已跑 1.00 / 2 km');
      expect(_textOf(tester, 'run-goal-percent'), '50%');
      expect(_textOf(tester, 'run-goal-status'), '还差 1.00 km · 按当前配速约 02:00');

      // 再往北约 1 km，累计达到 2 km 目标。
      service.emit(
        _fixAt(
          const Coordinate(23.059452, 113.377235),
          at: start.add(const Duration(seconds: 240)),
        ),
      );
      // 广播流事件走微任务，多 pump 一帧再断言，避免 CI 上间歇性读旧帧。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(_textOf(tester, 'run-goal-percent'), '100%');
      expect(_textOf(tester, 'run-goal-status'), '目标已达成');
    });

    testWidgets('小屏 320×568 显示目标进度时不溢出，结束按钮仍可点', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({'run_goal_km_v1': 10.0});
      final runController = RunListController(
        repository: _MemoryRunRepository(),
      );
      addTearDown(runController.dispose);
      final service = _FakeRunLocationService();
      addTearDown(service.close);

      await _openTrackingPage(
        tester,
        service: service,
        runController: runController,
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('run-goal-bar')), findsOneWidget);
      expect(find.byKey(const ValueKey('run-finish-button')), findsOneWidget);
    });
  });
}
