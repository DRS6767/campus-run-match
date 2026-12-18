import 'dart:async';

import 'package:campus_run_match/core/geo/geo_utils.dart';
import 'package:campus_run_match/features/campus/domain/location_fix.dart';
import 'package:campus_run_match/features/location/data/location_service.dart';
import 'package:campus_run_match/features/run/application/run_tracking_controller.dart';
import 'package:campus_run_match/features/run/domain/run_insights.dart';
import 'package:campus_run_match/features/run/domain/run_split_accumulator.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeLocationService implements LocationService {
  final StreamController<LocationFix> controller =
      StreamController<LocationFix>.broadcast();

  @override
  Future<LocationFix> getCurrentFix() async => throw UnimplementedError();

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

void main() {
  test('分段视图复用同一实例，最新分段差值增量更新且与 compareSplits 一致', () {
    final acc = RunSplitAccumulator();
    final view = acc.splits;
    expect(identical(view, acc.splits), isTrue);
    expect(acc.latestComparison, isNull);

    acc.addSegment(deltaM: 600, elapsedS: 180);
    expect(acc.splits, isEmpty);
    expect(acc.latestComparison, isNull);

    acc.addSegment(deltaM: 600, elapsedS: 360);
    expect(acc.splits, hasLength(1));
    expect(identical(view, acc.splits), isTrue);
    expect(acc.latestComparison!.split.index, 1);
    expect(acc.latestComparison!.split.durationS, 300);
    expect(acc.latestComparison!.deltaFromPreviousS, isNull);

    acc.addSegment(deltaM: 1000, elapsedS: 700);
    final expected = compareSplits(acc.splits).last;
    expect(acc.splits, hasLength(2));
    expect(identical(view, acc.splits), isTrue);
    expect(acc.latestComparison!.split.index, expected.split.index);
    expect(
      acc.latestComparison!.deltaFromPreviousS,
      expected.deltaFromPreviousS,
    );
    expect(acc.latestComparison!.shortDeltaLabel, expected.shortDeltaLabel);

    // 无效（0 秒）分段不参与前后差比较，和 compareSplits 行为一致。
    final withInvalid = RunSplitAccumulator();
    withInvalid.addSegment(deltaM: 1000, elapsedS: 0);
    expect(withInvalid.latestComparison!.deltaFromPreviousS, isNull);
    withInvalid.addSegment(deltaM: 1000, elapsedS: 300);
    final invalidExpected = compareSplits(withInvalid.splits).last;
    expect(
      withInvalid.latestComparison!.deltaFromPreviousS,
      invalidExpected.deltaFromPreviousS,
    );
  });

  test('跑步中轨迹点视图不随计时刷新重复分配', () async {
    final service = _FakeLocationService();
    final controller = RunTrackingController(
      minPointDistanceM: 1,
      maxAccuracyM: 100,
    );
    addTearDown(() async {
      controller.dispose();
      await service.close();
    });

    controller.start(service);
    final view = controller.points;
    expect(identical(view, controller.points), isTrue);
    expect(identical(controller.splits, controller.splits), isTrue);

    service.controller.add(_fixAt(const Coordinate(23.041452, 113.377235)));
    await Future<void>.delayed(Duration.zero);
    expect(controller.points, hasLength(1));
    expect(identical(view, controller.points), isTrue);
    expect(identical(controller.splits, controller.splits), isTrue);
    expect(
      () => controller.points.add(controller.points.first),
      throwsUnsupportedError,
    );
  });
}
