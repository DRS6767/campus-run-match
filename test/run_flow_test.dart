import 'dart:async';
import 'dart:io';

import 'package:campus_run_match/app.dart';
import 'package:campus_run_match/core/geo/geo_utils.dart';
import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/application/campus_selection_controller.dart';
import 'package:campus_run_match/features/campus/data/campus_repository.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/campus/domain/location_fix.dart';
import 'package:campus_run_match/features/location/data/location_service.dart';
import 'package:campus_run_match/features/run/application/run_list_controller.dart';
import 'package:campus_run_match/features/run/data/run_repository.dart';
import 'package:campus_run_match/features/run/domain/run_session.dart';
import 'package:campus_run_match/features/run/presentation/run_tracking_page.dart';
import 'package:campus_run_match/features/profile/data/profile_store.dart';
import 'package:campus_run_match/features/profile/domain/user_profile.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class _FakeCampusRepository extends CampusRepository {
  _FakeCampusRepository(this.dataset);

  final CampusDataset dataset;

  @override
  Future<CampusDataset> loadBundled() async => dataset;
}

class _FakeRunLocationService implements LocationService {
  final StreamController<LocationFix> controller =
      StreamController<LocationFix>.broadcast();

  bool permissionDeniedOnWatch = false;
  int watchCalls = 0;
  int appSettingsCalls = 0;
  int locationSettingsCalls = 0;

  @override
  Future<LocationFix> getCurrentFix() async =>
      _fixAt(const Coordinate(23.041452, 113.377235));

  @override
  Stream<LocationFix> watchForeground() {
    watchCalls++;
    if (permissionDeniedOnWatch) {
      return Stream<LocationFix>.error(
        const LocationException(LocationFailureKind.permissionDenied),
      );
    }
    return controller.stream;
  }

  void emit(LocationFix fix) => controller.add(fix);

  @override
  Future<bool> openAppSettings() async {
    appSettingsCalls++;
    return true;
  }

  @override
  Future<bool> openLocationSettings() async {
    locationSettingsCalls++;
    return true;
  }

  Future<void> close() => controller.close();
}

LocationFix _fixAt(Coordinate coordinate, {DateTime? at}) => LocationFix(
  coordinate: coordinate,
  accuracyM: 8,
  source: LocationSource.gps,
  at: at ?? DateTime.utc(2026, 12, 17, 8, 30),
);

class _MemoryRunRepository extends RunRepository {
  _MemoryRunRepository()
    : super(directoryProvider: () async => Directory.systemTemp);

  final List<RunSession> _saved = <RunSession>[];

  @override
  Future<void> save(RunSession session) async {
    _saved.removeWhere((s) => s.id == session.id);
    _saved.add(session);
  }

  @override
  Future<List<RunSession>> list() async {
    final copy = [..._saved]
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return copy;
  }

  @override
  Future<void> delete(String id) async {
    _saved.removeWhere((s) => s.id == id);
  }

  @override
  Future<void> clear() async {
    _saved.clear();
  }
}

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data!;

Finder _rowsWithKeyPrefix(String prefix) => find.byWidgetPredicate(
  (w) =>
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith(prefix),
);

Future<void> _openRecordTab(
  WidgetTester tester, {
  required _FakeRunLocationService service,
  required RunListController runController,
}) async {
  final dataset = CampusDataset.decode(
    File('assets/data/campuses.json').readAsStringSync(),
  );
  final campusController = CampusSelectionController(
    repository: _FakeCampusRepository(dataset),
  );
  addTearDown(campusController.dispose);
  await campusController.ensureLoaded();
  await tester.pumpWidget(
    CampusRunApp(
      key: UniqueKey(),
      campusController: campusController,
      locationService: service,
      runController: runController,
      tileProvider: _FakeTileProvider(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('tab-records')).first);
  await tester.pumpAndSettle();
}

final String _seededProfile = ProfileStore.encode(
  const UserProfile(username: '测试跑友'),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      ProfileStore.storageKey: _seededProfile,
    });
  });

  testWidgets('记录 tab → 开始跑步 → 100 m / 30 s → 保存 → 列表可见 → 左滑删除', (
    tester,
  ) async {
    final repo = _MemoryRunRepository();
    final runController = RunListController(repository: repo);
    addTearDown(runController.dispose);
    final service = _FakeRunLocationService();
    addTearDown(service.close);

    await _openRecordTab(
      tester,
      service: service,
      runController: runController,
    );
    expect(find.text('还没有跑步记录'), findsOneWidget);

    await tester.tap(find.text('开始一次跑步'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('正在获取定位…'), findsOneWidget);
    expect(find.byKey(const ValueKey('run-map')), findsNothing);

    final start = DateTime.utc(2026, 12, 17, 8, 30);
    service.emit(_fixAt(const Coordinate(23.041452, 113.377235), at: start));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const ValueKey('run-map')), findsOneWidget);
    expect(_textOf(tester, 'run-distance'), '0.00 km');
    expect(_textOf(tester, 'run-duration'), '00:00');
    expect(_textOf(tester, 'run-pace'), "--'--\"");

    // 再往北走约 100 m（纬度 +0.0009°）。
    service.emit(
      _fixAt(
        const Coordinate(23.041902, 113.377235),
        at: start.add(const Duration(seconds: 10)),
      ),
    );
    await tester.pump();
    service.emit(
      _fixAt(
        const Coordinate(23.042352, 113.377235),
        at: start.add(const Duration(seconds: 20)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 30));

    expect(_textOf(tester, 'run-distance'), '0.10 km');
    expect(_textOf(tester, 'run-duration'), '00:30');
    expect(_textOf(tester, 'run-pace'), "5'00\"");
    expect(find.byKey(const ValueKey('run-map-polyline')), findsOneWidget);
    expect(find.byKey(const ValueKey('run-map-current')), findsOneWidget);
    expect(find.text('© OpenStreetMap contributors (ODbL)'), findsOneWidget);

    // 结束二次确认 → 保存并回到记录列表。
    await tester.tap(find.byKey(const ValueKey('run-finish-button')));
    await tester.pumpAndSettle();
    expect(find.text('结束跑步？'), findsOneWidget);
    await tester.tap(find.text('结束').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('run-finish-button')), findsNothing);
    expect(find.text('还没有跑步记录'), findsNothing);
    // 统计区新增目标 / 个人纪录后，记录行在首屏下方，先滚到记录列表。
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('0.10 km'), findsWidgets);
    expect(find.text('00:30'), findsWidgets);
    expect(_rowsWithKeyPrefix('run-row-'), findsOneWidget);

    final saved = await repo.list();
    expect(saved, hasLength(1));
    expect(saved.single.distanceM, closeTo(100.08, 0.5));
    expect(saved.single.durationS, 30);
    expect(saved.single.points, hasLength(3));
    expect(saved.single.avgPaceSPerKm, closeTo(299.76, 1.0));

    // 左滑 → 确认 → 删除。
    await tester.drag(_rowsWithKeyPrefix('run-row-'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('删除这条记录？'), findsOneWidget);
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();

    expect(find.text('还没有跑步记录'), findsOneWidget);
    expect(await repo.list(), isEmpty);
  });

  testWidgets('暂停时不计时、不接收点；继续后不把暂停期间的位移算进距离', (tester) async {
    final repo = _MemoryRunRepository();
    final runController = RunListController(repository: repo);
    addTearDown(runController.dispose);
    final service = _FakeRunLocationService();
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

    final start = DateTime.utc(2026, 12, 17, 8, 30);
    service.emit(_fixAt(const Coordinate(23.041452, 113.377235), at: start));
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));
    expect(_textOf(tester, 'run-duration'), '00:10');

    await tester.tap(find.byKey(const ValueKey('run-pause-toggle')));
    await tester.pump();
    expect(find.text('继续'), findsOneWidget);
    expect(find.text('已暂停，点「继续」接着记录'), findsOneWidget);

    await tester.pump(const Duration(seconds: 20));
    expect(_textOf(tester, 'run-duration'), '00:10');

    // 暂停期间的点不接收。
    service.emit(
      _fixAt(
        const Coordinate(23.042352, 113.377235),
        at: start.add(const Duration(seconds: 40)),
      ),
    );
    await tester.pump();
    expect(_textOf(tester, 'run-distance'), '0.00 km');

    await tester.tap(find.byKey(const ValueKey('run-pause-toggle')));
    await tester.pump();
    expect(find.text('暂停'), findsOneWidget);

    // 继续后的第一个点是新一段的起点，不跨暂停累计距离。
    service.emit(
      _fixAt(
        const Coordinate(23.042352, 113.377235),
        at: start.add(const Duration(seconds: 50)),
      ),
    );
    await tester.pump();
    expect(_textOf(tester, 'run-distance'), '0.00 km');

    // 再走约 100 m 才计入距离。
    service.emit(
      _fixAt(
        const Coordinate(23.043252, 113.377235),
        at: start.add(const Duration(seconds: 60)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    expect(_textOf(tester, 'run-distance'), '0.10 km');
    expect(_textOf(tester, 'run-duration'), '00:15');
  });

  testWidgets('定位权限被拒：显示去设置 / 重试；重试成功后可开跑', (tester) async {
    final repo = _MemoryRunRepository();
    final runController = RunListController(repository: repo);
    addTearDown(runController.dispose);
    final service = _FakeRunLocationService()..permissionDeniedOnWatch = true;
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
    await tester.pumpAndSettle();

    expect(find.text('未开启定位权限'), findsOneWidget);
    await tester.tap(find.text('去设置'));
    await tester.pump();
    expect(service.appSettingsCalls, 1);

    service.permissionDeniedOnWatch = false;
    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(find.text('正在获取定位…'), findsOneWidget);

    service.emit(_fixAt(const Coordinate(23.041452, 113.377235)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('距离'), findsOneWidget);
    expect(find.text('暂停'), findsOneWidget);
  });

  testWidgets('校区主页「开始跑步」进入跑步页；返回需确认放弃且不保存', (tester) async {
    final dataset = CampusDataset.decode(
      File('assets/data/campuses.json').readAsStringSync(),
    );
    final campusController = CampusSelectionController(
      repository: _FakeCampusRepository(dataset),
    );
    addTearDown(campusController.dispose);
    await campusController.ensureLoaded();
    final campus = dataset.campuses.firstWhere((c) => c.id == 'gzdx-dxc');
    await campusController.confirm(campus);

    final repo = _MemoryRunRepository();
    final runController = RunListController(repository: repo);
    addTearDown(runController.dispose);
    final service = _FakeRunLocationService();
    addTearDown(service.close);

    await tester.pumpWidget(
      CampusRunApp(
        key: UniqueKey(),
        campusController: campusController,
        locationService: service,
        runController: runController,
        tileProvider: _FakeTileProvider(),
      ),
    );
    await tester.pumpAndSettle();

    // 地图占用了列表上半部的手势，从「集合点」标题处往上拖露出底部按钮。
    await tester.drag(find.text('集合点'), const Offset(0, -400));
    await tester.pumpAndSettle();
    final startButton = find.text('开始跑步');
    expect(startButton, findsOneWidget);
    await tester.ensureVisible(startButton);
    await tester.pumpAndSettle();
    await tester.tap(startButton);
    await tester.pump();

    service.emit(_fixAt(const Coordinate(23.044662, 113.367198)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('run-map')), findsOneWidget);
    expect(find.text('距离'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('run-back')));
    await tester.pumpAndSettle();
    expect(find.text('放弃这次跑步？'), findsOneWidget);
    await tester.tap(find.text('放弃').last);
    await tester.pumpAndSettle();

    expect(find.text('开始跑步'), findsOneWidget);
    expect(runController.sessions, isEmpty);
    expect(await repo.list(), isEmpty);
  });

  testWidgets('设置页清除本地数据：校区选择与跑步记录一起消失', (tester) async {
    final dataset = CampusDataset.decode(
      File('assets/data/campuses.json').readAsStringSync(),
    );
    final campusController = CampusSelectionController(
      repository: _FakeCampusRepository(dataset),
    );
    addTearDown(campusController.dispose);
    await campusController.ensureLoaded();
    await campusController.confirm(dataset.campuses.first);

    final repo = _MemoryRunRepository();
    final runController = RunListController(repository: repo);
    addTearDown(runController.dispose);
    final started = DateTime.utc(2026, 12, 17, 8, 30);
    await runController.save(
      RunSession(
        id: 'run_seed',
        startedAt: started,
        endedAt: started.add(const Duration(seconds: 30)),
        distanceM: 100.08,
        durationS: 30,
        avgPaceSPerKm: 299.76,
        points: const [],
      ),
    );
    final service = _FakeRunLocationService();
    addTearDown(service.close);

    await tester.pumpWidget(
      CampusRunApp(
        key: UniqueKey(),
        campusController: campusController,
        locationService: service,
        runController: runController,
        tileProvider: _FakeTileProvider(),
      ),
    );
    await tester.pumpAndSettle();

    // 先确认记录 tab 有这条记录。
    await tester.tap(find.byKey(const ValueKey('tab-records')).first);
    await tester.pumpAndSettle();
    expect(find.text('0.10 km'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('tab-settings')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除本地数据'));
    await tester.pumpAndSettle();
    expect(
      find.text('将删除本机保存的校区选择、跑步记录、房间、目标与偏好设置及导出文件，且不可恢复。'),
      findsOneWidget,
    );
    await tester.tap(find.text('清除'));
    await tester.pumpAndSettle();

    expect(campusController.selectedCampus, isNull);
    expect(runController.sessions, isEmpty);
    expect(await repo.list(), isEmpty);

    await tester.tap(find.byKey(const ValueKey('tab-records')).first);
    await tester.pumpAndSettle();
    expect(find.text('还没有跑步记录'), findsOneWidget);
    expect(find.text('0.10 km'), findsNothing);
  });
}
