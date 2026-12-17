import 'package:campus_run_match/core/geo/geo_utils.dart';
import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/domain/location_fix.dart';
import 'package:campus_run_match/features/location/data/location_service.dart';
import 'package:campus_run_match/features/room/data/local_room_repository.dart';
import 'package:campus_run_match/features/room/data/room_arrival_store.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/domain/arrival_check.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:campus_run_match/features/room/presentation/room_detail_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _spot = Coordinate(23.0, 113.0);
final DateTime _now = DateTime.utc(2026, 12, 17, 10, 30);

RunRoom _room() {
  final created = DateTime.utc(2026, 12, 17, 9);
  return RunRoom(
    id: 'room_123456',
    code: '123456',
    campusId: 'gzdx-dxc',
    spotId: 'track',
    spotName: '田径场',
    startAt: DateTime.utc(2026, 12, 17, 12),
    distanceKm: 5,
    paceText: "5'30\"",
    maxMembers: 4,
    note: '轻松跑',
    hostDeviceId: 'device-secret',
    createdAt: created,
    expiresAt: created.add(const Duration(hours: 24)),
  );
}

class _FakeArrivalStore implements RoomArrivalStore {
  _FakeArrivalStore({this.existing});

  DateTime? existing;
  final Map<String, DateTime> values = {};
  int writes = 0;
  int clears = 0;

  @override
  Future<DateTime?> read(String roomCode) async => values[roomCode] ?? existing;

  @override
  Future<void> write(String roomCode, DateTime at) async {
    writes++;
    values[roomCode] = at;
  }

  @override
  Future<void> clear(String roomCode) async {
    clears++;
    values.remove(roomCode);
    existing = null;
  }

  @override
  Future<void> clearAll() async {
    values.clear();
    existing = null;
  }
}

class _FakeLocationService implements LocationService {
  _FakeLocationService({this.fix, this.error});

  final LocationFix? fix;
  final LocationException? error;
  int calls = 0;

  @override
  Future<LocationFix> getCurrentFix() async {
    calls++;
    if (error != null) throw error!;
    return fix!;
  }

  @override
  Stream<LocationFix> watchForeground() => throw UnimplementedError();

  @override
  Future<bool> openAppSettings() async => false;

  @override
  Future<bool> openLocationSettings() async => false;
}

LocationFix _fixAt(Coordinate coordinate) => LocationFix(
  coordinate: coordinate,
  accuracyM: 12,
  source: LocationSource.gps,
  at: _now,
);

class _FakeRoomRepository implements RoomRepository {
  @override
  Future<RunRoom> create({
    required String campusId,
    required String spotId,
    required String spotName,
    required DateTime startAt,
    required int maxMembers,
    double? distanceKm,
    String? paceText,
    String? note,
  }) => throw UnimplementedError();

  @override
  Future<RunRoom?> findByCode(String code) async => null;

  @override
  Future<List<RunRoom>> listAll() async => const [];

  @override
  Future<void> leave(String roomId) async {}

  @override
  Future<void> clear() async {}
}

Future<void> _pumpDetail(
  WidgetTester tester, {
  required LocationService locationService,
  required RoomArrivalStore arrivalStore,
  Coordinate? spot = _spot,
}) async {
  await tester.pumpWidget(
    CupertinoApp(
      theme: AppTheme.light(),
      home: RoomDetailPage(
        room: _room(),
        campusName: '广州大学 · 大学城校区',
        repository: _FakeRoomRepository(),
        clock: () => _now,
        spotCoordinate: spot,
        locationService: locationService,
        arrivalStore: arrivalStore,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapArrival(WidgetTester tester) async {
  await tester.dragUntilVisible(
    find.byKey(const ValueKey('arrival-confirm-button')),
    find.byType(ListView),
    const Offset(0, -200),
  );
  await tester.pumpAndSettle();
  final button = find.byKey(const ValueKey('arrival-confirm-button'));
  expect(button, findsOneWidget);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  test('到场判定：150 米内到场，超出给出距离文案', () {
    final near = evaluateArrival(
      userWgs84: const Coordinate(23.0004, 113.0),
      spotWgs84: _spot,
    );
    expect(near.arrived, isTrue);
    expect(near.distanceM, lessThan(arrivalRadiusM));

    final far = evaluateArrival(
      userWgs84: const Coordinate(23.002, 113.0),
      spotWgs84: _spot,
    );
    expect(far.arrived, isFalse);
    expect(far.distanceM, greaterThan(arrivalRadiusM));

    expect(formatArrivalDistance(89.4), '89 米');
    expect(formatArrivalDistance(1250), '1.3 km');
    expect(formatArrivalDistance(double.nan), '未知距离');
  });

  test('到场记录按房间码存 SharedPreferences，退出/清除可删', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = SharedPreferencesRoomArrivalStore(preferences: prefs);
    await store.write('123456', DateTime.utc(2026, 12, 17, 10, 30));
    expect(await store.read('123456'), DateTime.utc(2026, 12, 17, 10, 30));
    await store.write('654321', DateTime.utc(2026, 12, 17, 11));
    await store.clear('123456');
    expect(await store.read('123456'), isNull);
    expect(await store.read('654321'), isNotNull);

    await store.clearAll();
    expect(await store.read('654321'), isNull);

    await store.write('123456', _now);
    await prefs.setString(LocalRoomRepository.roomsKey, '[]');
    await prefs.setString(LocalRoomRepository.deviceIdKey, 'device-secret');
    final repository = LocalRoomRepository(preferences: prefs);
    await repository.clear();
    expect(prefs.getKeys().where((k) => k.startsWith('room_arrival')), isEmpty);
    expect(prefs.getString(LocalRoomRepository.roomsKey), isNull);
    expect(prefs.getString(LocalRoomRepository.deviceIdKey), isNull);
  });

  testWidgets('到场确认：150 米内定位成功记录已到场', (tester) async {
    final store = _FakeArrivalStore();
    final location = _FakeLocationService(
      fix: _fixAt(const Coordinate(23.0004, 113.0)),
    );
    await _pumpDetail(tester, locationService: location, arrivalStore: store);
    expect(find.byKey(const ValueKey('arrival-status')), findsNothing);

    await _tapArrival(tester);

    expect(location.calls, 1);
    expect(store.writes, 1);
    expect(store.values['123456'], _now);
    expect(find.byKey(const ValueKey('arrival-status')), findsOneWidget);
    expect(find.textContaining('已到场 · '), findsOneWidget);
    expect(find.byKey(const ValueKey('arrival-message')), findsNothing);
    expect(find.text('重新确认到场'), findsOneWidget);
  });

  testWidgets('到场确认：超出范围 / 权限被拒 / 无坐标时提示或隐藏', (tester) async {
    final store = _FakeArrivalStore();
    await _pumpDetail(
      tester,
      locationService: _FakeLocationService(
        fix: _fixAt(const Coordinate(23.002, 113.0)),
      ),
      arrivalStore: store,
    );
    await _tapArrival(tester);
    expect(store.writes, 0);
    expect(find.byKey(const ValueKey('arrival-status')), findsNothing);
    expect(find.byKey(const ValueKey('arrival-message')), findsOneWidget);
    expect(find.textContaining('距离集合点约'), findsOneWidget);
    expect(find.textContaining('150 米内再确认'), findsOneWidget);

    await tester.pumpWidget(
      CupertinoApp(
        key: UniqueKey(),
        theme: AppTheme.light(),
        home: RoomDetailPage(
          room: _room(),
          campusName: '广州大学 · 大学城校区',
          repository: _FakeRoomRepository(),
          clock: () => _now,
          spotCoordinate: _spot,
          locationService: _FakeLocationService(
            error: const LocationException(
              LocationFailureKind.permissionDenied,
            ),
          ),
          arrivalStore: store,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _tapArrival(tester);
    expect(find.text('未开启定位权限，无法到场确认。'), findsOneWidget);

    await tester.pumpWidget(
      CupertinoApp(
        key: UniqueKey(),
        theme: AppTheme.light(),
        home: RoomDetailPage(
          room: _room(),
          campusName: '广州大学 · 大学城校区',
          repository: _FakeRoomRepository(),
          clock: () => _now,
          arrivalStore: store,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arrival-confirm-button')), findsNothing);
  });

  testWidgets('到场确认：打开已到场房间直接显示记录', (tester) async {
    final store = _FakeArrivalStore(existing: _now);
    await _pumpDetail(
      tester,
      locationService: _FakeLocationService(
        fix: _fixAt(const Coordinate(23.0004, 113.0)),
      ),
      arrivalStore: store,
    );
    await tester.dragUntilVisible(
      find.byKey(const ValueKey('arrival-status')),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arrival-status')), findsOneWidget);
    expect(find.text('重新确认到场'), findsOneWidget);
  });
}
