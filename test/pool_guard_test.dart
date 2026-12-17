import 'dart:io';

import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:campus_run_match/features/room/presentation/room_detail_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

late CampusDataset _dataset;

Campus get _gzdx =>
    _dataset.campuses.firstWhere((campus) => campus.id == 'gzdx-dxc');

final DateTime _now = DateTime.utc(2026, 12, 17, 10);

RunRoom _poolRoom({
  required MeetingSpot spot,
  String code = '654321',
  String id = 'pool-1',
  int joinedCount = 1,
  int maxMembers = 4,
}) => RunRoom.fromJson(<String, dynamic>{
  'schema_version': RunRoom.schemaVersion,
  'id': id,
  'code': code,
  'campus_id': 'gzdx-dxc',
  'spot_id': spot.id,
  'spot_name': spot.name,
  'start_at': '2026-12-17T12:00:00.000Z',
  'distance_km': null,
  'pace_text': null,
  'max_members': maxMembers,
  'note': null,
  'created_at': '2026-12-17T10:00:00.000Z',
  'expires_at': '2026-12-18T10:00:00.000Z',
  'host_device_id': 'cloud',
  'is_cloud': true,
  'joined_count': joinedCount,
  'match_until': '2026-12-17T13:00:00.000Z',
  'match_distance_min_km': 3.0,
  'match_distance_max_km': 5.0,
  'match_pace_min_s': 300,
  'match_pace_max_s': 390,
});

class _PoolRepo implements RoomRepository, RoomEditable {
  _PoolRepo({required this.room, this.leaveErrors = const <Object>[]});

  RunRoom room;
  final List<Object> leaveErrors;
  final List<String> leftIds = <String>[];
  int? savedMaxMembers;

  @override
  Future<RunRoom> update({
    required String roomId,
    required String spotId,
    required String spotName,
    required DateTime startAt,
    required int maxMembers,
    double? distanceKm,
    String? paceText,
    String? note,
  }) async {
    savedMaxMembers = maxMembers;
    room = RunRoom.fromJson(<String, dynamic>{
      ...room.toJson(),
      'spot_id': spotId,
      'spot_name': spotName,
      'start_at': startAt.toUtc().toIso8601String(),
      'max_members': maxMembers,
      'distance_km': distanceKm,
      'pace_text': paceText,
      'note': note,
    });
    return room;
  }

  @override
  Future<void> leave(String roomId) async {
    leftIds.add(roomId);
    if (leaveErrors.isNotEmpty) throw leaveErrors.removeAt(0);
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
  Future<RunRoom?> findByCode(String code) async => null;

  @override
  Future<List<RunRoom>> listAll() async => <RunRoom>[room];

  @override
  Future<void> clear() async {}
}

Future<void> _pumpDetail(
  WidgetTester tester, {
  required RunRoom room,
  required RoomRepository repository,
  Campus? campus,
}) async {
  await tester.pumpWidget(
    CupertinoApp(
      theme: AppTheme.light(),
      home: RoomDetailPage(
        key: UniqueKey(),
        room: room,
        campusName: _gzdx.displayName,
        campus: campus,
        repository: repository,
        clock: () => _now,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(
  WidgetTester tester,
  Finder finder, {
  double delta = 300,
}) async {
  await tester.scrollUntilVisible(
    finder,
    delta,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    _dataset = CampusDataset.decode(
      File('assets/data/campuses.json').readAsStringSync(),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('池房主编辑：人数上限不能低于已匹配人数并给出提示', (tester) async {
    final spot = _gzdx.spots.first;
    final repo = _PoolRepo(
      room: _poolRoom(spot: spot, joinedCount: 3, maxMembers: 5),
    );
    await _pumpDetail(tester, room: repo.room, repository: repo, campus: _gzdx);

    await _scrollTo(tester, find.byKey(const ValueKey('edit-room-button')));
    await tester.tap(find.byKey(const ValueKey('edit-room-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('room-max-min-hint')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('room-max-min-hint'))).data,
      '已匹配 3 人，人数上限不能低于 3 人',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('room-max-value'))).data,
      '5 人',
    );

    final minus = find.byKey(const ValueKey('room-max-minus'));
    await tester.ensureVisible(minus);
    await tester.pumpAndSettle();
    await tester.tap(minus);
    await tester.pump();
    await tester.tap(minus);
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('room-max-value'))).data,
      '3 人',
    );
    await tester.tap(minus);
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('room-max-value'))).data,
      '3 人',
    );

    final submit = find.byKey(const ValueKey('room-edit-submit'));
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(repo.savedMaxMembers, 3);
    await _scrollTo(
      tester,
      find.byKey(const ValueKey('room-joined-count')),
      delta: -300,
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('room-joined-count'))).data,
      '3 / 3 人 · 已满员',
    );
  });

  testWidgets('满员匹配池显示已满员，房主退出改为解散匹配池并说明会移出成员', (tester) async {
    final spot = _gzdx.spots.first;
    final room = _poolRoom(spot: spot, joinedCount: 4, maxMembers: 4);
    final repo = _PoolRepo(room: room);
    await _pumpDetail(tester, room: room, repository: repo);

    await _scrollTo(tester, find.byKey(const ValueKey('room-joined-count')));
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('room-joined-count'))).data,
      '4 / 4 人 · 已满员',
    );

    final leave = find.byKey(const ValueKey('leave-room-button'));
    await _scrollTo(tester, leave);
    expect(find.text('解散匹配池'), findsOneWidget);
    await tester.tap(leave);
    await tester.pumpAndSettle();

    expect(find.text('解散匹配池？'), findsOneWidget);
    expect(find.textContaining('已经匹配进来的成员也会被移出'), findsOneWidget);
    expect(find.text('解散'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm-leave-room')));
    await tester.pumpAndSettle();

    expect(repo.leftIds, <String>[room.id]);
  });

  testWidgets('解散匹配池失败：提示解散失败且仍停留在房间详情', (tester) async {
    final spot = _gzdx.spots.first;
    final room = _poolRoom(spot: spot, joinedCount: 2, maxMembers: 4);
    final repo = _PoolRepo(
      room: room,
      leaveErrors: <Object>[StateError('offline')],
    );
    await _pumpDetail(tester, room: room, repository: repo);

    final leave = find.byKey(const ValueKey('leave-room-button'));
    await _scrollTo(tester, leave);
    await tester.tap(leave);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-leave-room')));
    await tester.pumpAndSettle();

    expect(find.text('解散失败'), findsOneWidget);
    expect(find.text('没有解散匹配池，请检查网络后再试一次。'), findsOneWidget);
    expect(repo.leftIds, <String>[room.id]);
    expect(find.byKey(const ValueKey('room-code')), findsOneWidget);
  });
}
