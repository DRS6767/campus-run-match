import 'dart:convert';
import 'dart:io';

import 'package:campus_run_match/app.dart';
import 'package:campus_run_match/core/geo/geo_utils.dart';
import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/application/campus_selection_controller.dart';
import 'package:campus_run_match/features/campus/data/campus_repository.dart';
import 'package:campus_run_match/features/campus/data/campus_selection_store.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/campus/domain/campus_selection.dart';
import 'package:campus_run_match/features/campus/domain/location_fix.dart';
import 'package:campus_run_match/features/location/data/location_service.dart';
import 'package:campus_run_match/features/room/data/lan_room_finder.dart';
import 'package:campus_run_match/features/room/data/local_room_repository.dart';
import 'package:campus_run_match/features/room/presentation/room_detail_page.dart';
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
  const _FakeCampusRepository(this.dataset);

  final CampusDataset dataset;

  @override
  Future<CampusDataset> loadBundled() async => dataset;
}

class _FakeLocationService implements LocationService {
  @override
  Future<LocationFix> getCurrentFix() async => LocationFix(
    coordinate: const Coordinate(23.044662, 113.367198),
    accuracyM: 10,
    source: LocationSource.gps,
    at: DateTime.utc(2026, 12, 17, 8),
  );

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> openLocationSettings() async => true;

  @override
  Stream<LocationFix> watchForeground() => const Stream<LocationFix>.empty();
}

late CampusDataset _dataset;

Campus get _gzdx =>
    _dataset.campuses.firstWhere((campus) => campus.id == 'gzdx-dxc');

void _seedSelection(String campusId) {
  SharedPreferences.setMockInitialValues({
    ProfileStore.storageKey: _seededProfile,
    CampusSelectionStore.storageKey: jsonEncode(
      CampusSelection(
        campusId: campusId,
        confirmedAt: DateTime.utc(2026, 12, 17, 8),
      ).toJson(),
    ),
  });
}

Future<LocalRoomRepository> _newRepository({
  String id = 'room_test',
  String code = '123456',
  DateTime Function()? clock,
  SharedPreferences? preferences,
}) async {
  final prefs = preferences ?? await SharedPreferences.getInstance();
  return LocalRoomRepository(
    preferences: prefs,
    idGenerator: () => id,
    codeGenerator: () => code,
    clock: clock ?? () => DateTime.now().toUtc(),
  );
}

class _EmptyNearbyFinder implements NearbyRoomFinder {
  @override
  Future<List<LanRoom>> find() async => const <LanRoom>[];
}

Future<void> _pumpHome(WidgetTester tester, LocalRoomRepository repo) async {
  final controller = CampusSelectionController(
    repository: _FakeCampusRepository(_dataset),
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    CampusRunApp(
      key: UniqueKey(),
      campusController: controller,
      locationService: _FakeLocationService(),
      tileProvider: _FakeTileProvider(),
      roomRepository: repo,
      nearbyRoomFinder: _EmptyNearbyFinder(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollToRoomButtons(WidgetTester tester) async {
  await tester.drag(find.text('集合点'), const Offset(0, -400));
  await tester.pumpAndSettle();
}

Future<void> _openJoinPage(WidgetTester tester) async {
  await _scrollToRoomButtons(tester);
  await tester.tap(find.byKey(const ValueKey('join-room-button')));
  await tester.pumpAndSettle();
  expect(find.text('输入房间码'), findsOneWidget);
}

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data!;


final String _seededProfile = ProfileStore.encode(const UserProfile(username: '测试跑友'));

void main() {
  setUpAll(() {
    _dataset = CampusDataset.decode(
      File('assets/data/campuses.json').readAsStringSync(),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({ProfileStore.storageKey: _seededProfile});
  });

  testWidgets('创建房间：填字段 → 6 位房间码 → 详情字段齐全 → 24h 过期', (tester) async {
    _seedSelection('gzdx-dxc');
    final prefs = await SharedPreferences.getInstance();
    final repo = await _newRepository(preferences: prefs);
    final spot = _gzdx.spots.first;

    await _pumpHome(tester, repo);
    await _scrollToRoomButtons(tester);
    await tester.tap(find.byKey(const ValueKey('create-room-button')));
    await tester.pumpAndSettle();

    expect(find.text('创建房间'), findsWidgets);
    expect(find.byKey(const ValueKey('room-create-submit')), findsOneWidget);
    expect(find.text(spot.name), findsOneWidget);
    expect(_textOf(tester, 'room-max-value'), '4 人');

    // 人数上限：默认 4，+ 两次到 6，− 一次到 5。
    await tester.tap(find.byKey(const ValueKey('room-max-plus')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('room-max-plus')));
    await tester.pump();
    expect(_textOf(tester, 'room-max-value'), '6 人');
    await tester.tap(find.byKey(const ValueKey('room-max-minus')));
    await tester.pump();
    expect(_textOf(tester, 'room-max-value'), '5 人');

    // 出发时间选择器可打开并确认。
    await tester.ensureVisible(find.byKey(const ValueKey('room-start-row')));
    await tester.tap(find.byKey(const ValueKey('room-start-row')));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoDatePicker), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('room-start-done')));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoDatePicker), findsNothing);

    final distanceInput = find.byKey(const ValueKey('room-distance-input'));
    await tester.ensureVisible(distanceInput);
    await tester.enterText(distanceInput, '3.5');
    final paceInput = find.byKey(const ValueKey('room-pace-input'));
    await tester.ensureVisible(paceInput);
    await tester.enterText(paceInput, '6\'00"');
    final noteInput = find.byKey(const ValueKey('room-note-input'));
    await tester.ensureVisible(noteInput);
    await tester.enterText(noteInput, '慢跑 3 公里');

    final submit = find.byKey(const ValueKey('room-create-submit'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    // 进详情：6 位房间码 + 全部字段。
    expect(find.text('房间详情'), findsOneWidget);
    expect(_textOf(tester, 'room-code'), '123456');
    expect(find.text('广州大学 · 大学城校区'), findsOneWidget);
    expect(find.text(spot.name), findsOneWidget);
    expect(find.text('1 / 5 人'), findsOneWidget);
    expect(find.text('3.5 km · 配速 6\'00"'), findsOneWidget);
    expect(find.text('慢跑 3 公里'), findsOneWidget);
    expect(find.textContaining('有效至'), findsOneWidget);

    final saved = await repo.findByCode('123456');
    expect(saved, isNotNull);
    expect(saved!.campusId, 'gzdx-dxc');
    expect(saved.spotId, spot.id);
    expect(saved.spotName, spot.name);
    expect(saved.maxMembers, 5);
    expect(saved.distanceKm, 3.5);
    expect(saved.paceText, '6\'00"');
    expect(saved.note, '慢跑 3 公里');
    expect(saved.hostDeviceId, isNotEmpty);
    expect(
      prefs.getString(LocalRoomRepository.deviceIdKey),
      saved.hostDeviceId,
    );
    expect(
      saved.expiresAt.difference(saved.createdAt),
      const Duration(hours: 24),
    );
    expect(saved.isExpiredAt(DateTime.now().toUtc()), isFalse);
  });

  testWidgets('创建房间：非法距离不落盘并给出提示', (tester) async {
    _seedSelection('gzdx-dxc');
    final repo = await _newRepository();

    await _pumpHome(tester, repo);
    await _scrollToRoomButtons(tester);
    await tester.tap(find.byKey(const ValueKey('create-room-button')));
    await tester.pumpAndSettle();

    final distanceInput = find.byKey(const ValueKey('room-distance-input'));
    await tester.ensureVisible(distanceInput);
    await tester.enterText(distanceInput, '-1');
    final submit = find.byKey(const ValueKey('room-create-submit'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pump();

    expect(find.text('距离请填大于 0 的数字（km）'), findsOneWidget);
    expect(find.text('房间详情'), findsNothing);
    expect(await repo.listAll(), isEmpty);
  });

  testWidgets('输入房间码：非法 / 未找到提示，正确码进详情，退出房间后房间删除', (tester) async {
    _seedSelection('gzdx-dxc');
    final prefs = await SharedPreferences.getInstance();
    final repo = await _newRepository(preferences: prefs);
    final spot = _gzdx.spots.first;
    await repo.create(
      campusId: 'gzdx-dxc',
      spotId: spot.id,
      spotName: spot.name,
      startAt: DateTime.now().add(const Duration(hours: 1)),
      maxMembers: 6,
      distanceKm: 4,
      paceText: '5\'30"',
      note: '轻松跑',
    );

    await _pumpHome(tester, repo);
    await _openJoinPage(tester);

    final input = find.byKey(const ValueKey('room-code-input'));
    final submit = find.byKey(const ValueKey('join-room-submit'));

    await tester.enterText(input, '12');
    await tester.tap(submit);
    await tester.pump();
    expect(find.text('请输入 6 位数字房间码'), findsOneWidget);

    await tester.enterText(input, '999999');
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.textContaining('没有找到这个房间'), findsOneWidget);

    await tester.enterText(input, '123456');
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(find.text('房间详情'), findsOneWidget);
    expect(_textOf(tester, 'room-code'), '123456');
    expect(find.text('广州大学 · 大学城校区'), findsOneWidget);
    expect(find.text(spot.name), findsOneWidget);
    expect(find.text('1 / 6 人'), findsOneWidget);
    expect(find.text('4.0 km · 配速 5\'30"'), findsOneWidget);
    expect(find.text('轻松跑'), findsOneWidget);

    // 退出房间：先取消，不删除。
    await tester.tap(find.byKey(const ValueKey('leave-room-button')));
    await tester.pumpAndSettle();
    expect(find.text('退出这个房间？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('房间详情'), findsOneWidget);
    expect(await repo.findByCode('123456'), isNotNull);

    // 再确认退出：删除房间并回到校区主页。
    await tester.tap(find.byKey(const ValueKey('leave-room-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('退出').last);
    await tester.pumpAndSettle();

    expect(find.text('房间详情'), findsNothing);
    expect(find.byKey(const ValueKey('room-code')), findsNothing);
    expect(find.byKey(const ValueKey('create-room-button')), findsOneWidget);
    expect(await repo.findByCode('123456'), isNull);
    expect(await repo.listAll(), isEmpty);
  });

  testWidgets('过期房间：输入房间码提示已过期，不能进入详情', (tester) async {
    _seedSelection('gzdx-dxc');
    final repo = await _newRepository(
      clock: () => DateTime.now().toUtc().subtract(const Duration(hours: 25)),
    );
    final spot = _gzdx.spots.first;
    await repo.create(
      campusId: 'gzdx-dxc',
      spotId: spot.id,
      spotName: spot.name,
      startAt: DateTime.now().add(const Duration(hours: 1)),
      maxMembers: 4,
    );

    await _pumpHome(tester, repo);
    await _openJoinPage(tester);
    await tester.enterText(
      find.byKey(const ValueKey('room-code-input')),
      '123456',
    );
    await tester.tap(find.byKey(const ValueKey('join-room-submit')));
    await tester.pumpAndSettle();

    expect(find.text('房间已过期'), findsOneWidget);
    expect(find.text('房间详情'), findsNothing);
  });

  testWidgets('过期房间详情仍可查看并标注已过期', (tester) async {
    final repo = await _newRepository(
      clock: () => DateTime.now().toUtc().subtract(const Duration(hours: 25)),
    );
    final spot = _gzdx.spots.first;
    final room = await repo.create(
      campusId: 'gzdx-dxc',
      spotId: spot.id,
      spotName: spot.name,
      startAt: DateTime.now().add(const Duration(hours: 1)),
      maxMembers: 4,
    );

    await tester.pumpWidget(
      CupertinoApp(
        key: UniqueKey(),
        theme: AppTheme.light(),
        home: RoomDetailPage(
          room: room,
          campusName: '广州大学 · 大学城校区',
          repository: repo,
          clock: () => DateTime.now().toUtc(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(_textOf(tester, 'room-code'), '123456');
    expect(_textOf(tester, 'room-expiry-text'), '已过期');
    expect(find.text('未设置'), findsOneWidget);
  });

  testWidgets('设置清除本地数据同时清空房间与匿名设备 ID', (tester) async {
    _seedSelection('gzdx-dxc');
    final prefs = await SharedPreferences.getInstance();
    final repo = await _newRepository(preferences: prefs);
    final spot = _gzdx.spots.first;
    await repo.create(
      campusId: 'gzdx-dxc',
      spotId: spot.id,
      spotName: spot.name,
      startAt: DateTime.now().add(const Duration(hours: 1)),
      maxMembers: 4,
    );
    expect(prefs.getString(LocalRoomRepository.roomsKey), isNotNull);
    expect(prefs.getString(LocalRoomRepository.deviceIdKey), isNotNull);

    await _pumpHome(tester, repo);
    await tester.tap(find.byKey(const ValueKey('tab-settings')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除本地数据'));
    await tester.pumpAndSettle();
    expect(find.text('将删除本机保存的校区选择、跑步记录、房间、目标与偏好设置及导出文件，且不可恢复。'), findsOneWidget);
    await tester.tap(find.text('清除'));
    await tester.pumpAndSettle();

    expect(await repo.listAll(), isEmpty);
    expect(await repo.findByCode('123456'), isNull);
    expect(prefs.getString(LocalRoomRepository.roomsKey), isNull);
    expect(prefs.getString(LocalRoomRepository.deviceIdKey), isNull);
    expect(find.text('未设置'), findsOneWidget);
  });
}
