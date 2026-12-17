import 'package:campus_run_match/core/geo/geo_utils.dart';
import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/application/campus_selection_controller.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/campus/presentation/campus_home_page.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/domain/active_rooms.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final DateTime _now = DateTime.utc(2026, 12, 17, 10);

const _campus = Campus(
  id: 'gzdx-dxc',
  school: '广州大学',
  campusName: '大学城校区',
  province: '广东省',
  city: '广州市',
  district: '番禺区',
  center: Coordinate(23.044, 113.367),
  radiusM: 800,
  status: CampusStatus.pending,
  source: CampusSource(type: CampusSourceType.sample),
  spots: [
    MeetingSpot(
      id: 'track',
      name: '田径场',
      coordinate: Coordinate(23.0446, 113.3672),
    ),
  ],
);

RunRoom _room({
  String id = 'room_1',
  String code = '123456',
  String campusId = 'gzdx-dxc',
  DateTime? startAt,
  DateTime? createdAt,
  DateTime? expiresAt,
}) {
  final created = createdAt ?? DateTime.utc(2026, 12, 17, 9);
  return RunRoom(
    id: id,
    code: code,
    campusId: campusId,
    spotId: 'track',
    spotName: '田径场',
    startAt: startAt ?? DateTime.utc(2026, 12, 17, 12),
    distanceKm: 5,
    paceText: "5'30\"",
    maxMembers: 4,
    note: '轻松跑',
    hostDeviceId: 'device-secret',
    createdAt: created,
    expiresAt: expiresAt ?? created.add(const Duration(hours: 24)),
  );
}

class _FakeTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class _FakeRoomRepository implements RoomRepository {
  _FakeRoomRepository(List<RunRoom> rooms, {this.throwOnList = false})
    : _rooms = List.of(rooms);

  final List<RunRoom> _rooms;
  final bool throwOnList;
  int listCalls = 0;

  @override
  Future<List<RunRoom>> listAll() async {
    listCalls++;
    if (throwOnList) throw StateError('read failed');
    return List.of(_rooms);
  }

  @override
  Future<RunRoom?> findByCode(String code) async {
    for (final room in _rooms) {
      if (room.code == code) return room;
    }
    return null;
  }

  @override
  Future<void> leave(String roomId) async {
    _rooms.removeWhere((room) => room.id == roomId);
  }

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
  Future<void> clear() async {
    _rooms.clear();
  }
}

Future<void> _pumpHome(WidgetTester tester, RoomRepository repository) async {
  final controller = CampusSelectionController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    CupertinoApp(
      theme: AppTheme.light(),
      home: CampusHomePage(
        campus: _campus,
        controller: controller,
        tileProvider: _FakeTileProvider(),
        roomRepository: repository,
        clock: () => _now,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('当前房间：只保留当前校区未过期房间，按出发时间排序', () {
    final rooms = [
      _room(
        id: 'later',
        code: '222222',
        startAt: DateTime.utc(2026, 12, 17, 13),
      ),
      _room(
        id: 'earlier',
        code: '111111',
        startAt: DateTime.utc(2026, 12, 17, 11),
      ),
      _room(id: 'other', code: '333333', campusId: 'other-campus'),
      _room(
        id: 'expired',
        code: '444444',
        createdAt: DateTime.utc(2026, 12, 16, 8),
        expiresAt: DateTime.utc(2026, 12, 16, 9),
      ),
    ];
    final active = activeRoomsForCampus(
      rooms: rooms,
      campusId: 'gzdx-dxc',
      now: _now,
    );
    expect(active.map((room) => room.code).toList(), ['111111', '222222']);
  });

  testWidgets('校区主页显示当前房间快捷入口，退出房间后自动消失', (tester) async {
    final repository = _FakeRoomRepository([
      _room(),
      _room(
        id: 'expired',
        code: '654321',
        createdAt: DateTime.utc(2026, 12, 16, 8),
        expiresAt: DateTime.utc(2026, 12, 16, 9),
      ),
      _room(id: 'other', code: '777777', campusId: 'other-campus'),
    ]);
    await _pumpHome(tester, repository);

    await tester.drag(find.text('集合点'), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('当前房间'), findsOneWidget);
    expect(find.byKey(const ValueKey('active-room-123456')), findsOneWidget);
    expect(find.byKey(const ValueKey('active-room-654321')), findsNothing);
    expect(find.byKey(const ValueKey('active-room-777777')), findsNothing);
    expect(find.text('房间码 123456'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('active-room-123456')));
    await tester.pumpAndSettle();
    expect(find.text('房间详情'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('room-code'))).data,
      '123456',
    );

    await tester.tap(find.byKey(const ValueKey('leave-room-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-leave-room')));
    await tester.pumpAndSettle();

    expect(find.text('房间详情'), findsNothing);
    await tester.drag(find.text('集合点'), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('active-room-123456')), findsNothing);
    expect(find.text('当前房间'), findsNothing);
    expect(repository.listCalls, greaterThanOrEqualTo(2));
  });

  testWidgets('当前房间读取失败时不显示，不影响校区主页其它入口', (tester) async {
    final repository = _FakeRoomRepository(const [], throwOnList: true);
    await _pumpHome(tester, repository);
    await tester.drag(find.text('集合点'), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('当前房间'), findsNothing);
    expect(find.byKey(const ValueKey('create-room-button')), findsOneWidget);
    expect(find.text('开始跑步'), findsOneWidget);
    expect(repository.listCalls, 1);
  });
}
