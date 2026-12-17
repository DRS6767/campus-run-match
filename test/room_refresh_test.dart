import 'dart:convert';

import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/room/data/cloud_room_api.dart';
import 'package:campus_run_match/features/room/data/cloud_room_cache.dart';
import 'package:campus_run_match/features/room/data/cloud_room_transport.dart';
import 'package:campus_run_match/features/room/data/hybrid_room_repository.dart';
import 'package:campus_run_match/features/room/data/local_room_repository.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:campus_run_match/features/room/presentation/room_detail_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final DateTime _now = DateTime.utc(2026, 12, 17, 10);

Map<String, dynamic> _poolRoomJson({
  String code = '654321',
  String id = 'pool-1',
  int joinedCount = 1,
  int maxMembers = 4,
  String startAt = '2026-12-17T12:00:00.000Z',
  String matchUntil = '2026-12-17T13:00:00.000Z',
}) => <String, dynamic>{
  'schema_version': RunRoom.schemaVersion,
  'id': id,
  'code': code,
  'campus_id': 'gzdx-dxc',
  'spot_id': 'track',
  'spot_name': '田径场',
  'start_at': startAt,
  'distance_km': null,
  'pace_text': null,
  'max_members': maxMembers,
  'note': null,
  'created_at': '2026-12-17T10:00:00.000Z',
  'expires_at': '2026-12-18T10:00:00.000Z',
  'host_device_id': 'cloud',
  'is_cloud': true,
  'joined_count': joinedCount,
  'match_until': matchUntil,
  'match_distance_min_km': 3.0,
  'match_distance_max_km': 5.0,
  'match_pace_min_s': 300,
  'match_pace_max_s': 390,
};

RunRoom _poolRoom({
  String code = '654321',
  String id = 'pool-1',
  int joinedCount = 1,
  int maxMembers = 4,
  String startAt = '2026-12-17T12:00:00.000Z',
  String matchUntil = '2026-12-17T13:00:00.000Z',
}) => RunRoom.fromJson(
  _poolRoomJson(
    code: code,
    id: id,
    joinedCount: joinedCount,
    maxMembers: maxMembers,
    startAt: startAt,
    matchUntil: matchUntil,
  ),
);

class _QueueTransport implements CloudRoomTransport {
  _QueueTransport(this.handlers);

  final List<CloudRoomResponse Function()> handlers;
  final List<({String method, Uri uri, Map<String, String> headers})> requests =
      [];

  @override
  Future<CloudRoomResponse> send({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    String? body,
  }) async {
    requests.add((method: method, uri: uri, headers: headers));
    return handlers.removeAt(0)();
  }
}

class _RefreshRepo implements RoomRepository, RoomRefreshable {
  _RefreshRepo({required this.result, this.error});

  RunRoom result;
  RoomRefreshError? error;
  int calls = 0;

  @override
  Future<RunRoom> refresh(RunRoom room) async {
    calls++;
    final failure = error;
    if (failure != null) throw RoomRefreshException(failure);
    return result;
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
  Future<List<RunRoom>> listAll() async => <RunRoom>[result];

  @override
  Future<void> leave(String roomId) async {}

  @override
  Future<void> clear() async {}
}

Future<void> _pumpDetail(
  WidgetTester tester, {
  required RunRoom room,
  required RoomRepository repository,
  bool remote = false,
  bool cloudRemote = false,
  bool joinedMember = false,
  DateTime Function()? clock,
}) async {
  await tester.pumpWidget(
    CupertinoApp(
      theme: AppTheme.light(),
      home: RoomDetailPage(
        room: room,
        campusName: '广州大学 · 大学城校区',
        repository: repository,
        clock: clock ?? () => _now,
        remote: remote,
        cloudRemote: cloudRemote,
        joinedMember: joinedMember,
        matchNotice: '已自动加入匹配池，当前 ${room.joinedCount} / ${room.maxMembers} 人。',
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapRefresh(WidgetTester tester) async {
  await tester.drag(find.byType(ListView), const Offset(0, -300));
  await tester.pumpAndSettle();
  final button = find.byKey(const ValueKey('refresh-pool-button'));
  expect(button, findsOneWidget);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('混合仓库刷新池房间：更新本机房主与成员缓存，404 / 410 / 429 / 500 映射对应错误', () async {
    final prefs = await SharedPreferences.getInstance();
    final local = LocalRoomRepository(preferences: prefs, clock: () => _now);
    final cache = CloudRoomCache();
    final memberships = CloudMembershipCache();
    await cache.save(
      CloudCachedRoom(room: _poolRoom(joinedCount: 1), ownerToken: 'owner-tok'),
    );
    await memberships.save(
      CloudMemberRoom(
        room: _poolRoom(code: '222222', id: 'pool-2', joinedCount: 1),
        memberToken: 'member-tok',
      ),
    );
    await memberships.save(
      CloudMemberRoom(
        room: _poolRoom(code: '333333', id: 'pool-3', joinedCount: 1),
        memberToken: 'gone-tok',
      ),
    );
    final transport = _QueueTransport([
      () => CloudRoomResponse(
        statusCode: 200,
        body: jsonEncode({
          'room': _poolRoomJson(joinedCount: 3, maxMembers: 5),
        }),
      ),
      () => CloudRoomResponse(
        statusCode: 200,
        body: jsonEncode({
          'room': _poolRoomJson(
            code: '222222',
            id: 'pool-2',
            joinedCount: 4,
            maxMembers: 5,
          ),
        }),
      ),
      () => const CloudRoomResponse(statusCode: 404, body: '{}'),
      () => const CloudRoomResponse(statusCode: 410, body: '{}'),
      () => const CloudRoomResponse(statusCode: 429, body: '{}'),
      () => const CloudRoomResponse(statusCode: 500, body: '{}'),
    ]);
    final hybrid = HybridRoomRepository(
      local: local,
      cloud: CloudRoomApi(
        baseUrl: 'https://rooms.example.dev',
        transport: transport,
      ),
      cache: cache,
      membershipCache: memberships,
    );

    final ownerFresh = await hybrid.refresh(_poolRoom(joinedCount: 1));
    expect(ownerFresh.joinedCount, 3);
    expect(ownerFresh.maxMembers, 5);
    expect(transport.requests.last.method, 'GET');
    expect(transport.requests.last.uri.path, '/v1/rooms/654321');
    final ownerCached = await cache.findByRoomId('pool-1');
    expect(ownerCached!.room.joinedCount, 3);
    expect(ownerCached.room.maxMembers, 5);
    expect(ownerCached.ownerToken, 'owner-tok');

    final memberFresh = await hybrid.refresh(
      _poolRoom(code: '222222', id: 'pool-2', joinedCount: 1),
    );
    expect(memberFresh.joinedCount, 4);
    final memberCached = await memberships.findByRoomId('pool-2');
    expect(memberCached!.room.joinedCount, 4);
    expect(memberCached.memberToken, 'member-tok');

    await expectLater(
      hybrid.refresh(_poolRoom(code: '333333', id: 'pool-3')),
      throwsA(
        isA<RoomRefreshException>().having(
          (e) => e.kind,
          'kind',
          RoomRefreshError.notFound,
        ),
      ),
    );
    expect(await memberships.findByRoomId('pool-3'), isNull);

    await expectLater(
      hybrid.refresh(_poolRoom()),
      throwsA(
        isA<RoomRefreshException>().having(
          (e) => e.kind,
          'kind',
          RoomRefreshError.expired,
        ),
      ),
    );
    await expectLater(
      hybrid.refresh(_poolRoom()),
      throwsA(
        isA<RoomRefreshException>().having(
          (e) => e.kind,
          'kind',
          RoomRefreshError.rateLimited,
        ),
      ),
    );
    await expectLater(
      hybrid.refresh(_poolRoom()),
      throwsA(
        isA<RoomRefreshException>().having(
          (e) => e.kind,
          'kind',
          RoomRefreshError.network,
        ),
      ),
    );
  });

  testWidgets('池房间详情可手动刷新匹配进度，人数更新并提示已刷新 / 已是最新', (tester) async {
    final repo = _RefreshRepo(result: _poolRoom(joinedCount: 3, maxMembers: 5));
    await _pumpDetail(
      tester,
      room: _poolRoom(joinedCount: 1),
      repository: repo,
    );
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('room-joined-count'))).data,
      '1 / 4 人',
    );
    expect(find.byKey(const ValueKey('refresh-pool-button')), findsOneWidget);

    await _tapRefresh(tester);
    expect(repo.calls, 1);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('room-joined-count'))).data,
      '3 / 5 人',
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('refresh-pool-message')))
          .data,
      '已刷新：当前 3 / 5 人',
    );

    await _tapRefresh(tester);
    expect(repo.calls, 2);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('refresh-pool-message')))
          .data,
      '已是最新：3 / 5 人',
    );
  });

  testWidgets('匹配成员刷新被限流时提示稍后再试，人数保持不变', (tester) async {
    final repo = _RefreshRepo(
      result: _poolRoom(joinedCount: 2, maxMembers: 5),
      error: RoomRefreshError.rateLimited,
    );
    await _pumpDetail(
      tester,
      room: _poolRoom(joinedCount: 2, maxMembers: 5),
      repository: repo,
      remote: true,
      cloudRemote: true,
      joinedMember: true,
    );

    await _tapRefresh(tester);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('refresh-pool-message')))
          .data,
      '操作太频繁，请稍后再试',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('room-joined-count'))).data,
      '2 / 5 人',
    );
    expect(find.byKey(const ValueKey('refresh-pool-button')), findsOneWidget);
  });

  testWidgets('刷新发现房间已不存在时提示并隐藏刷新按钮', (tester) async {
    final repo = _RefreshRepo(
      result: _poolRoom(joinedCount: 1),
      error: RoomRefreshError.notFound,
    );
    await _pumpDetail(
      tester,
      room: _poolRoom(joinedCount: 1),
      repository: repo,
    );

    await _tapRefresh(tester);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('refresh-pool-message')))
          .data,
      '房间已不存在，可能房主已退出或已过期',
    );
    expect(find.byKey(const ValueKey('refresh-pool-button')), findsNothing);
  });

  testWidgets('普通本机房间不显示刷新按钮', (tester) async {
    final localRoom = RunRoom(
      id: 'local-1',
      code: '123456',
      campusId: 'gzdx-dxc',
      spotId: 'track',
      spotName: '田径场',
      startAt: DateTime.utc(2026, 12, 17, 12),
      maxMembers: 4,
      hostDeviceId: 'device-1',
      createdAt: DateTime.utc(2026, 12, 17, 10),
      expiresAt: DateTime.utc(2026, 12, 18, 10),
    );
    final repo = _RefreshRepo(result: localRoom);
    await _pumpDetail(tester, room: localRoom, repository: repo);
    expect(find.byKey(const ValueKey('refresh-pool-button')), findsNothing);
    expect(find.byKey(const ValueKey('refresh-pool-auto-hint')), findsNothing);
  });

  testWidgets('池房间详情前台每 20 秒自动刷新，人数静默更新', (tester) async {
    final repo = _RefreshRepo(result: _poolRoom(joinedCount: 3, maxMembers: 5));
    await _pumpDetail(
      tester,
      room: _poolRoom(joinedCount: 1),
      repository: repo,
    );
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('refresh-pool-auto-hint')))
          .data,
      '等待新成员时每 20 秒自动刷新',
    );
    expect(repo.calls, 0);

    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(repo.calls, 1);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('room-joined-count'))).data,
      '3 / 5 人',
    );
    expect(find.byKey(const ValueKey('refresh-pool-message')), findsNothing);
  });

  testWidgets('自动刷新发现房间已不存在：提示并停止自动刷新', (tester) async {
    final repo = _RefreshRepo(
      result: _poolRoom(joinedCount: 1),
      error: RoomRefreshError.notFound,
    );
    await _pumpDetail(
      tester,
      room: _poolRoom(joinedCount: 1),
      repository: repo,
    );
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();

    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(repo.calls, 1);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('refresh-pool-message')))
          .data,
      '房间已不存在，可能房主已退出或已过期',
    );
    expect(find.byKey(const ValueKey('refresh-pool-button')), findsNothing);
    expect(find.byKey(const ValueKey('refresh-pool-auto-hint')), findsNothing);

    await tester.pump(const Duration(seconds: 40));
    await tester.pump();
    expect(repo.calls, 1);
  });

  testWidgets('自动刷新网络失败保持静默，下一轮自动重试并恢复更新', (tester) async {
    final repo = _RefreshRepo(
      result: _poolRoom(joinedCount: 1),
      error: RoomRefreshError.network,
    );
    await _pumpDetail(
      tester,
      room: _poolRoom(joinedCount: 1),
      repository: repo,
    );
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();

    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(repo.calls, 1);
    expect(find.byKey(const ValueKey('refresh-pool-message')), findsNothing);
    expect(
      find.byKey(const ValueKey('refresh-pool-auto-hint')),
      findsOneWidget,
    );

    repo.error = null;
    repo.result = _poolRoom(joinedCount: 2, maxMembers: 4);
    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(repo.calls, 2);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('room-joined-count'))).data,
      '2 / 4 人',
    );
  });

  testWidgets('匹配时间窗结束后停止自动刷新并提示，手动刷新仍可用', (tester) async {
    final closed = _poolRoom(
      joinedCount: 2,
      startAt: '2026-12-17T08:00:00.000Z',
      matchUntil: '2026-12-17T09:00:00.000Z',
    );
    final repo = _RefreshRepo(result: closed);
    await _pumpDetail(tester, room: closed, repository: repo);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('refresh-pool-auto-hint')), findsNothing);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('refresh-pool-closed-hint')))
          .data,
      '匹配时间窗已结束，不再自动刷新',
    );
    expect(find.byKey(const ValueKey('refresh-pool-button')), findsOneWidget);

    await tester.pump(const Duration(seconds: 60));
    await tester.pump();
    expect(repo.calls, 0);

    await tester.tap(find.byKey(const ValueKey('refresh-pool-button')));
    await tester.pumpAndSettle();
    expect(repo.calls, 1);
  });

  testWidgets('手动刷新拿到延长后的时间窗后恢复自动刷新', (tester) async {
    final closed = _poolRoom(
      joinedCount: 2,
      startAt: '2026-12-17T08:00:00.000Z',
      matchUntil: '2026-12-17T09:00:00.000Z',
    );
    final reopened = _poolRoom(
      joinedCount: 3,
      startAt: '2026-12-17T12:00:00.000Z',
      matchUntil: '2026-12-17T14:00:00.000Z',
    );
    final repo = _RefreshRepo(result: reopened);
    await _pumpDetail(tester, room: closed, repository: repo);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('refresh-pool-button')));
    await tester.pumpAndSettle();
    expect(repo.calls, 1);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('room-joined-count'))).data,
      '3 / 4 人',
    );
    expect(
      find.byKey(const ValueKey('refresh-pool-closed-hint')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('refresh-pool-auto-hint')),
      findsOneWidget,
    );

    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(repo.calls, 2);
  });

  testWidgets('停留页面期间匹配时间窗到期：自动刷新停止并切换提示', (tester) async {
    var now = DateTime.utc(2026, 12, 17, 10);
    final room = _poolRoom(
      joinedCount: 1,
      startAt: '2026-12-17T09:00:00.000Z',
      matchUntil: '2026-12-17T10:00:10.000Z',
    );
    final repo = _RefreshRepo(result: room);
    await _pumpDetail(tester, room: room, repository: repo, clock: () => now);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('refresh-pool-auto-hint')),
      findsOneWidget,
    );

    now = DateTime.utc(2026, 12, 17, 10, 0, 20);
    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(repo.calls, 0);
    expect(find.byKey(const ValueKey('refresh-pool-auto-hint')), findsNothing);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('refresh-pool-closed-hint')))
          .data,
      '匹配时间窗已结束，不再自动刷新',
    );
    expect(find.byKey(const ValueKey('refresh-pool-button')), findsOneWidget);

    await tester.pump(const Duration(seconds: 60));
    await tester.pump();
    expect(repo.calls, 0);
  });
}
