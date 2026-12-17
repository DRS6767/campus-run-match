import 'dart:async';
import 'dart:io';

import 'package:campus_run_match/core/geo/geo_utils.dart';
import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/domain/location_fix.dart';
import 'package:campus_run_match/features/location/data/location_service.dart';
import 'package:campus_run_match/features/run/application/run_list_controller.dart';
import 'package:campus_run_match/features/run/data/run_repository.dart';
import 'package:campus_run_match/features/run/domain/run_session.dart';
import 'package:campus_run_match/features/run/domain/run_split_accumulator.dart';
import 'package:campus_run_match/features/run/presentation/run_detail_page.dart';
import 'package:campus_run_match/features/run/presentation/run_tracking_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';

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

LocationFix _fixAt(Coordinate coordinate) => LocationFix(
  coordinate: coordinate,
  accuracyM: 8,
  source: LocationSource.gps,
  at: DateTime.utc(2026, 12, 17, 8, 30),
);

class _MemoryRunRepository extends RunRepository {
  _MemoryRunRepository()
    : super(directoryProvider: () async => Directory.systemTemp);

  final List<RunSession> _saved = <RunSession>[];

  @override
  Future<void> save(RunSession session) async {
    _saved.add(session);
  }

  @override
  Future<List<RunSession>> list() async => List.of(_saved);

  @override
  Future<void> delete(String id) async {
    _saved.removeWhere((session) => session.id == id);
  }

  @override
  Future<void> clear() async => _saved.clear();
}

RunSession _session({
  double distanceM = 2500,
  int durationS = 900,
  List<RunSplit> splits = const [],
}) {
  final start = DateTime.utc(2026, 12, 17, 8, 30);
  return RunSession(
    id: 'run_split_view',
    startedAt: start,
    endedAt: start.add(Duration(seconds: durationS)),
    distanceM: distanceM,
    durationS: durationS,
    avgPaceSPerKm: RunSession.paceSPerKm(
      distanceM: distanceM,
      durationS: durationS,
    ),
    points: const [],
    splits: splits,
  );
}

void main() {
  group('RunSplitAccumulator', () {
    test('跨整公里按位移比例插值分段用时', () {
      final acc = RunSplitAccumulator();
      acc.addSegment(deltaM: 600, elapsedS: 180);
      expect(acc.splits, isEmpty);
      acc.addSegment(deltaM: 600, elapsedS: 360);
      expect(acc.splits, hasLength(1));
      expect(acc.splits.single.index, 1);
      expect(acc.splits.single.durationS, 300);

      acc.addSegment(deltaM: 1000, elapsedS: 700);
      expect(acc.splits, hasLength(2));
      expect(acc.splits[1].index, 2);
      expect(acc.splits[1].durationS, 332);
      expect(acc.distanceM, closeTo(2200, 0.001));
    });

    test('一段跨多公里会切出多个分段，无效位移与回退时间被忽略', () {
      final acc = RunSplitAccumulator();
      acc.addSegment(deltaM: 2500, elapsedS: 900);
      expect(acc.splits.map((s) => s.index).toList(), [1, 2]);
      expect(acc.splits[0].durationS, 360);
      expect(acc.splits[1].durationS, 360);
      expect(acc.splits.last.durationS, 360);

      acc.addSegment(deltaM: -10, elapsedS: 1000);
      acc.addSegment(deltaM: double.nan, elapsedS: 1000);
      expect(acc.splits, hasLength(2));
      expect(acc.distanceM, 2500);

      final reset = RunSplitAccumulator();
      reset.syncElapsed(120);
      reset.addSegment(deltaM: 500, elapsedS: 60);
      expect(reset.splits, isEmpty);
    });

    test('syncElapsed 只在暂停后推进有效用时', () {
      final acc = RunSplitAccumulator();
      acc.addSegment(deltaM: 500, elapsedS: 100);
      acc.syncElapsed(200);
      acc.addSegment(deltaM: 500, elapsedS: 200);
      expect(acc.splits, hasLength(1));
      // 前 500m 用 100s，后 500m 从 200s 到 200s 的区间内插值到 200s。
      expect(acc.splits.single.durationS, 200);
    });
  });

  test('RunSession JSON 保留 splits，旧记录没有 splits 也能读取', () {
    final session = _session(
      splits: const [
        RunSplit(index: 1, durationS: 330),
        RunSplit(index: 2, durationS: 345),
      ],
    );
    final json = session.toJson();
    expect(json['schema_version'], 1);
    final parsed = RunSession.fromJson(json);
    expect(parsed.splits.map((s) => s.durationS).toList(), [330, 345]);

    final legacy = SessionJsonHelper.withoutSplits(json);
    final old = RunSession.fromJson(legacy);
    expect(old.splits, isEmpty);

    expect(
      () => RunSession.fromJson({...json, 'splits': 'bad'}),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => RunSession.fromJson({
        ...json,
        'splits': [
          {'index': 0, 'duration_s': 300},
        ],
      }),
      throwsA(isA<FormatException>()),
    );
  });

  testWidgets('详情页显示公里分段，无分段时不显示该区', (tester) async {
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RunDetailPage(
          session: _session(
            splits: const [
              RunSplit(index: 1, durationS: 300),
              RunSplit(index: 2, durationS: 360),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('公里分段'), findsOneWidget);
    expect(find.byKey(const ValueKey('run-split-1')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('run-split-pace-1'))).data,
      "5'00\"",
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('run-split-pace-2'))).data,
      "6'00\"",
    );

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RunDetailPage(session: _session()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('公里分段'), findsNothing);
  });

  testWidgets('跑满 1 公里后保存含一条分段', (tester) async {
    final repository = _MemoryRunRepository();
    final runController = RunListController(repository: repository);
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
    expect(find.byKey(const ValueKey('run-latest-split')), findsNothing);

    // 每段向北约 100.08 m，共 10 段 ≈ 1000.8 m。
    for (var i = 1; i <= 10; i++) {
      await tester.pump(const Duration(seconds: 30));
      service.controller.add(
        _fixAt(Coordinate(23.041452 + 0.0009 * i, 113.377235)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(seconds: 1));

    final latestSplit = find.byKey(const ValueKey('run-latest-split'));
    expect(latestSplit, findsOneWidget);
    expect(tester.widget<Text>(latestSplit).data, startsWith('第 1 公里 · '));

    await tester.tap(find.byKey(const ValueKey('run-finish-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-finish-run')));
    await tester.pumpAndSettle();

    final saved = await repository.list();
    expect(saved, hasLength(1));
    final session = saved.single;
    expect(session.distanceM, closeTo(1000.8, 3));
    expect(session.splits, hasLength(1));
    expect(session.splits.single.index, 1);
    expect(session.splits.single.durationS, inInclusiveRange(290, 305));
  });
}

class SessionJsonHelper {
  static Map<String, dynamic> withoutSplits(Map<String, dynamic> json) {
    final copy = Map<String, dynamic>.from(json);
    copy.remove('splits');
    return copy;
  }
}
