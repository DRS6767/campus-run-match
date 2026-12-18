import 'dart:async';

import 'package:campus_run_match/core/geo/geo_utils.dart';
import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/domain/location_fix.dart';
import 'package:campus_run_match/features/location/data/location_service.dart';
import 'package:campus_run_match/features/run/application/run_list_controller.dart';
import 'package:campus_run_match/features/run/data/run_repository.dart';
import 'package:campus_run_match/features/run/domain/run_insights.dart';
import 'package:campus_run_match/features/run/domain/run_session.dart';
import 'package:campus_run_match/features/run/presentation/run_detail_page.dart';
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

class _FakeLocationService implements LocationService {
  final StreamController<LocationFix> controller =
      StreamController<LocationFix>.broadcast();

  @override
  Future<LocationFix> getCurrentFix() async =>
      _fixAt(const Coordinate(23.041452, 113.377235));

  @override
  Stream<LocationFix> watchForeground() => controller.stream;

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

LocationFix _fixAt(Coordinate coordinate) => LocationFix(
  coordinate: coordinate,
  accuracyM: 8,
  source: LocationSource.gps,
  at: DateTime.utc(2026, 12, 17, 8, 30),
);

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data!;

RunSession _detailSession(List<RunSplit> splits) {
  final start = DateTime.utc(2026, 12, 17, 8, 30);
  return RunSession(
    id: 'run_split_delta',
    startedAt: start,
    endedAt: start.add(const Duration(seconds: 1400)),
    distanceM: 4000,
    durationS: 1400,
    avgPaceSPerKm: 350,
    points: const [],
    splits: splits,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('分段配速差', () {
    test('按序号排序，计算快 / 慢 / 持平，并忽略无效分段', () {
      final comparisons = compareSplits(const [
        RunSplit(index: 3, durationS: 280),
        RunSplit(index: 1, durationS: 310),
        RunSplit(index: 2, durationS: 0),
        RunSplit(index: 4, durationS: 280),
      ]);
      expect(comparisons.map((c) => c.split.index).toList(), [1, 2, 3, 4]);

      expect(comparisons[0].deltaFromPreviousS, isNull);
      expect(comparisons[0].deltaLabel, isNull);
      expect(comparisons[0].shortDeltaLabel, isNull);

      expect(comparisons[1].split.durationS, 0);
      expect(comparisons[1].deltaFromPreviousS, isNull, reason: '无效分段不参与比较');

      expect(comparisons[2].deltaFromPreviousS, -30);
      expect(comparisons[2].isFaster, isTrue);
      expect(comparisons[2].isSlower, isFalse);
      expect(comparisons[2].deltaLabel, '比上一公里快 30 秒');
      expect(comparisons[2].shortDeltaLabel, '快 30 秒');

      expect(comparisons[3].deltaFromPreviousS, 0);
      expect(comparisons[3].deltaLabel, '与上一公里持平');
      expect(comparisons[3].shortDeltaLabel, '与上公里持平');

      final slower = compareSplits(const [
        RunSplit(index: 1, durationS: 300),
        RunSplit(index: 2, durationS: 360),
      ])[1];
      expect(slower.isSlower, isTrue);
      expect(slower.isFaster, isFalse);
      expect(slower.deltaLabel, '比上一公里慢 60 秒');
      expect(slower.shortDeltaLabel, '慢 60 秒');

      expect(compareSplits(const []), isEmpty);
    });

    testWidgets('详情页每个分段显示与上一公里的快慢，首段不显示', (tester) async {
      await tester.pumpWidget(
        CupertinoApp(
          theme: AppTheme.light(),
          home: RunDetailPage(
            session: _detailSession(const [
              RunSplit(index: 1, durationS: 300),
              RunSplit(index: 2, durationS: 360),
              RunSplit(index: 3, durationS: 350),
              RunSplit(index: 4, durationS: 350),
            ]),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('run-split-delta-1')), findsNothing);
      expect(_textOf(tester, 'run-split-delta-2'), '比上一公里慢 60 秒');
      expect(_textOf(tester, 'run-split-delta-3'), '比上一公里快 10 秒');
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(_textOf(tester, 'run-split-delta-4'), '与上一公里持平');
    });

    testWidgets('跑步页完成第 2 公里后显示比上一公里慢 60 秒', (tester) async {
      final runController = RunListController(
        repository: _MemoryRunRepository(),
      );
      addTearDown(runController.dispose);
      final service = _FakeLocationService();
      addTearDown(service.close);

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
      service.controller.add(_fixAt(const Coordinate(23.041452, 113.377235)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // 第一公里：10 段 × 约 100 m，每段 30 秒 → 5'00"。
      for (var i = 1; i <= 10; i++) {
        await tester.pump(const Duration(seconds: 30));
        service.controller.add(
          _fixAt(Coordinate(23.041452 + 0.0009 * i, 113.377235)),
        );
        await tester.pump();
      }
      expect(_textOf(tester, 'run-latest-split'), "第 1 公里 · 5'00\"");

      // 第二公里：每段 36 秒 → 6'00"，比上一公里慢 60 秒。
      for (var i = 11; i <= 20; i++) {
        await tester.pump(const Duration(seconds: 36));
        service.controller.add(
          _fixAt(Coordinate(23.041452 + 0.0009 * i, 113.377235)),
        );
        await tester.pump();
      }
      expect(_textOf(tester, 'run-latest-split'), "第 2 公里 · 6'00\" · 慢 60 秒");
    });

    testWidgets('跑步页新增轨迹点重建地图时复用瓦片层实例', (tester) async {
      final runController = RunListController(
        repository: _MemoryRunRepository(),
      );
      addTearDown(runController.dispose);
      final service = _FakeLocationService();
      addTearDown(service.close);
      final tileProvider = _FakeTileProvider();

      await tester.pumpWidget(
        CupertinoApp(
          theme: AppTheme.light(),
          home: RunTrackingPage(
            runController: runController,
            locationService: service,
            tileProvider: tileProvider,
            initialCenter: const Coordinate(23.041452, 113.377235),
          ),
        ),
      );
      await tester.pump();
      final tileBefore = tester.widget<TileLayer>(
        find.byKey(const ValueKey('run-map-tiles')),
      );

      service.controller.add(_fixAt(const Coordinate(23.041452, 113.377235)));
      await tester.pump();
      expect(
        identical(
          tileBefore,
          tester.widget<TileLayer>(find.byKey(const ValueKey('run-map-tiles'))),
        ),
        isTrue,
      );
      expect(find.byKey(const ValueKey('run-map-polyline')), findsNothing);

      // 计时刷新不重建瓦片层；第二个点出现后才新增折线，瓦片层仍是同一实例。
      await tester.pump(const Duration(seconds: 1));
      service.controller.add(_fixAt(const Coordinate(23.042352, 113.377235)));
      await tester.pump();
      await tester.pump();
      expect(_textOf(tester, 'run-distance'), '0.10 km');
      expect(find.byKey(const ValueKey('run-map-polyline')), findsOneWidget);
      expect(
        identical(
          tileBefore,
          tester.widget<TileLayer>(find.byKey(const ValueKey('run-map-tiles'))),
        ),
        isTrue,
      );
    });

    testWidgets('跑步页新增轨迹点增量复用已有点的 LatLng，不重建整段坐标', (tester) async {
      final runController = RunListController(
        repository: _MemoryRunRepository(),
      );
      addTearDown(runController.dispose);
      final service = _FakeLocationService();
      addTearDown(service.close);
      final tileProvider = _FakeTileProvider();

      await tester.pumpWidget(
        CupertinoApp(
          theme: AppTheme.light(),
          home: RunTrackingPage(
            runController: runController,
            locationService: service,
            tileProvider: tileProvider,
            initialCenter: const Coordinate(23.041452, 113.377235),
          ),
        ),
      );
      await tester.pump();
      service.controller.add(_fixAt(const Coordinate(23.041452, 113.377235)));
      await tester.pump();
      service.controller.add(_fixAt(const Coordinate(23.042352, 113.377235)));
      await tester.pump();
      await tester.pump();

      final pointsBefore = tester
          .widget<PolylineLayer>(find.byKey(const ValueKey('run-map-polyline')))
          .polylines
          .first
          .points;
      expect(pointsBefore, hasLength(2));
      final firstBefore = pointsBefore[0];
      final secondBefore = pointsBefore[1];

      service.controller.add(_fixAt(const Coordinate(23.043252, 113.377235)));
      await tester.pump();
      await tester.pump();
      final pointsAfter = tester
          .widget<PolylineLayer>(find.byKey(const ValueKey('run-map-polyline')))
          .polylines
          .first
          .points;
      expect(pointsAfter, hasLength(3));
      expect(identical(pointsAfter, pointsBefore), isTrue);
      expect(identical(pointsAfter[0], firstBefore), isTrue);
      expect(identical(pointsAfter[1], secondBefore), isTrue);
      expect(pointsAfter[2], isNot(same(secondBefore)));

      // 自动跟随用增量包围盒适配，最新视野仍完整包含整段轨迹。
      final map = tester.widget<FlutterMap>(
        find.byKey(const ValueKey('run-map')),
      );
      final visible = map.mapController!.camera.visibleBounds;
      for (final point in pointsAfter) {
        expect(visible.contains(point), isTrue);
      }
    });
  });
}
