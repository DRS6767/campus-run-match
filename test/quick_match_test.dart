import 'dart:convert';

import 'package:campus_run_match/core/geo/geo_utils.dart';
import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/application/campus_selection_controller.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/campus/presentation/campus_home_page.dart';
import 'package:campus_run_match/features/room/data/cloud_room_api.dart';
import 'package:campus_run_match/features/room/data/cloud_room_cache.dart';
import 'package:campus_run_match/features/room/data/cloud_room_transport.dart';
import 'package:campus_run_match/features/room/data/hybrid_room_repository.dart';
import 'package:campus_run_match/features/room/data/local_room_repository.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/domain/room_match.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:campus_run_match/features/room/presentation/room_text.dart';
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

Map<String, dynamic> _poolRoomJson({
  String code = '654321',
  String id = 'pool-1',
  int joinedCount = 1,
  String startAt = '2026-12-17T12:00:00.000Z',
  String matchUntil = '2026-12-17T13:00:00.000Z',
}) => <String, dynamic>{
  'id': id,
  'code': code,
  'campus_id': 'gzdx-dxc',
  'spot_id': 'track',
  'spot_name': '田径场',
  'start_at': startAt,
  'distance_km': null,
  'pace_text': null,
  'max_members': 5,
  'note': null,
  'created_at': '2026-12-17T10:00:00.000Z',
  'expires_at': '2026-12-18T10:00:00.000Z',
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
}) {
  final json = _poolRoomJson(code: code, id: id, joinedCount: joinedCount)
    ..['schema_version'] = RunRoom.schemaVersion
    ..['host_device_id'] = 'cloud'
    ..['is_cloud'] = true;
  return RunRoom.fromJson(json);
}

class _RecordedRequest {
  _RecordedRequest({
    required this.method,
    required this.uri,
    required this.headers,
    required this.body,
  });

  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final String? body;
}

class _QueueTransport implements CloudRoomTransport {
  _QueueTransport(this.handlers);

  final List<CloudRoomResponse Function()> handlers;
  final List<_RecordedRequest> requests = <_RecordedRequest>[];

  @override
  Future<CloudRoomResponse> send({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    String? body,
  }) async {
    requests.add(
      _RecordedRequest(method: method, uri: uri, headers: headers, body: body),
    );
    return handlers.removeAt(0)();
  }
}

class _FakeTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class _MatchRepo
    implements
        RoomRepository,
        RoomMatchmaker,
        CloudRoomAware,
        RoomMembershipAware {
  _MatchRepo({this.result});

  @override
  bool get cloudEnabled => true;
  RoomMatchResult? result;
  RoomMatchRequest? lastRequest;
  RunRoom? room;
  bool member = false;
  final List<String> left = <String>[];

  @override
  Future<RoomMatchResult> match(RoomMatchRequest request) async {
    lastRequest = request;
    final matched = result!;
    room = matched.room;
    member = !matched.isOwner;
    return matched;
  }

  @override
  Future<bool> isJoinedMember(String roomId) async =>
      member && room?.id == roomId;

  @override
  Future<List<RunRoom>> listAll() async =>
      room == null ? <RunRoom>[] : <RunRoom>[room!];

  @override
  Future<RunRoom?> findByCode(String code) async =>
      room?.code == code ? room : null;

  @override
  Future<void> leave(String roomId) async {
    left.add(roomId);
    if (room?.id == roomId) room = null;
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
    room = null;
  }
}

class _LocalOnlyRepo implements RoomRepository {
  @override
  Future<List<RunRoom>> listAll() async => <RunRoom>[];
  @override
  Future<RunRoom?> findByCode(String code) async => null;
  @override
  Future<void> leave(String roomId) async {}
  @override
  Future<void> clear() async {}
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

Future<void> _openQuickMatch(WidgetTester tester) async {
  await tester.drag(find.text('集合点'), const Offset(0, -500));
  await tester.pumpAndSettle();
  final button = find.byKey(const ValueKey('quick-match-button'));
  expect(button, findsOneWidget);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('匹配池房间字段解析、往返 JSON 与时间窗 / 范围文案', () {
    final room = _poolRoom(joinedCount: 3);
    expect(room.isPool, isTrue);
    expect(room.joinedCount, 3);
    expect(room.matchDistanceMinKm, 3.0);
    expect(room.matchDistanceMaxKm, 5.0);
    expect(room.matchPaceMinS, 300);
    expect(room.matchPaceMaxS, 390);

    final roundTrip = RunRoom.fromJson(room.toJson());
    expect(roundTrip.isPool, isTrue);
    expect(roundTrip.joinedCount, 3);
    expect(roundTrip.matchUntil, room.matchUntil);

    final label = formatRoomStartLabel(room);
    expect(label, contains('–'));
    expect(formatRoomDistanceRange(3, 5), '3.0–5.0 km');
    expect(formatRoomDistanceRange(8, null), '8.0 km 以上');
    expect(formatRoomDistanceRange(null, null), '不限');
    expect(formatRoomPaceRange(300, 390), "5'00\"–6'30\"");
    expect(formatRoomPaceRange(null, null), '不限');
    expect(roomDistancePaceText(room), '按匹配范围');
  });

  test('轻云匹配 API：解析池房间 / 令牌，成员退出 DELETE members 且 404 视为已退出', () async {
    final transport = _QueueTransport([
      () => CloudRoomResponse(
        statusCode: 201,
        body: jsonEncode(<String, dynamic>{
          'matched': false,
          'role': 'owner',
          'room': _poolRoomJson(),
          'owner_token': 'owner-1',
        }),
      ),
      () => CloudRoomResponse(
        statusCode: 200,
        body: jsonEncode(<String, dynamic>{
          'matched': true,
          'role': 'member',
          'room': _poolRoomJson(joinedCount: 2),
          'member_token': 'member-1',
        }),
      ),
      () => const CloudRoomResponse(statusCode: 204, body: ''),
      () => const CloudRoomResponse(statusCode: 404, body: '{}'),
      () => const CloudRoomResponse(statusCode: 429, body: '{}'),
    ]);
    final api = CloudRoomApi(
      baseUrl: 'https://rooms.example.dev/',
      transport: transport,
    );
    const request = RoomMatchRequest(
      campusId: 'gzdx-dxc',
      spotId: 'track',
      spotName: '田径场',
      timeWindowMinutes: 60,
      maxMembers: 5,
      distanceMinKm: 3,
      distanceMaxKm: 5,
      paceMinS: 300,
      paceMaxS: 390,
    );

    final owner = await api.match(request);
    expect(owner.isOwner, isTrue);
    expect(owner.matched, isFalse);
    expect(owner.token, 'owner-1');
    expect(owner.room.isPool, isTrue);
    expect(owner.room.isCloud, isTrue);
    expect(owner.room.joinedCount, 1);
    final sent =
        jsonDecode(transport.requests.first.body!) as Map<String, dynamic>;
    expect(sent['time_window_minutes'], 60);
    expect(sent['distance_min_km'], 3.0);
    expect(sent['pace_max_s'], 390);
    expect(sent.containsKey('device_id'), isFalse);

    final member = await api.match(request);
    expect(member.isOwner, isFalse);
    expect(member.matched, isTrue);
    expect(member.token, 'member-1');
    expect(member.room.joinedCount, 2);
    expect(member.room.matchUntil, isNotNull);

    await api.leaveMember(code: '654321', memberToken: 'member-1');
    expect(transport.requests.last.method, 'DELETE');
    expect(
      transport.requests.last.uri.toString(),
      'https://rooms.example.dev/v1/rooms/654321/members',
    );
    expect(transport.requests.last.headers['authorization'], 'Bearer member-1');
    await api.leaveMember(code: '654321', memberToken: 'member-1');
    expect(
      () => api.leaveMember(code: '654321', memberToken: 'member-1'),
      throwsA(isA<RoomRateLimitedException>()),
    );
  });

  test('混合仓库：先匹配的人缓存房主令牌，后匹配的人缓存成员令牌；成员退出只释放名额', () async {
    final prefs = await SharedPreferences.getInstance();
    final local = LocalRoomRepository(preferences: prefs, clock: () => _now);
    final transport = _QueueTransport([
      () => CloudRoomResponse(
        statusCode: 201,
        body: jsonEncode(<String, dynamic>{
          'matched': false,
          'role': 'owner',
          'room': _poolRoomJson(code: '111111', id: 'pool-owner'),
          'owner_token': 'owner-tok',
        }),
      ),
      () => CloudRoomResponse(
        statusCode: 200,
        body: jsonEncode(<String, dynamic>{
          'matched': true,
          'role': 'member',
          'room': _poolRoomJson(
            code: '222222',
            id: 'pool-member',
            joinedCount: 2,
          ),
          'member_token': 'member-tok',
        }),
      ),
      () => const CloudRoomResponse(statusCode: 204, body: ''),
      () => const CloudRoomResponse(statusCode: 204, body: ''),
    ]);
    final hybrid = HybridRoomRepository(
      local: local,
      cloud: CloudRoomApi(
        baseUrl: 'https://rooms.example.dev',
        transport: transport,
      ),
    );
    const request = RoomMatchRequest(
      campusId: 'gzdx-dxc',
      spotId: 'track',
      spotName: '田径场',
      timeWindowMinutes: 60,
      maxMembers: 5,
    );

    final owner = await hybrid.match(request);
    expect(owner.isOwner, isTrue);
    expect(await hybrid.isOwnedLocally('pool-owner'), isTrue);
    expect(await hybrid.isJoinedMember('pool-owner'), isFalse);

    final member = await hybrid.match(request);
    expect(member.isOwner, isFalse);
    expect(await hybrid.isJoinedMember('pool-member'), isTrue);
    expect(await hybrid.isOwnedLocally('pool-member'), isFalse);
    expect((await hybrid.listAll()).map((r) => r.id), <String>[
      'pool-owner',
      'pool-member',
    ]);
    expect((await hybrid.findByCode('222222'))?.joinedCount, 2);
    expect(transport.requests, hasLength(2), reason: '成员房间从本机缓存命中');

    await hybrid.leave('pool-member');
    expect(transport.requests, hasLength(3));
    expect(transport.requests.last.method, 'DELETE');
    expect(transport.requests.last.uri.path, '/v1/rooms/222222/members');
    expect(
      transport.requests.last.headers['authorization'],
      'Bearer member-tok',
    );
    expect(await hybrid.isJoinedMember('pool-member'), isFalse);
    expect((await CloudMembershipCache().readAll()), isEmpty);
    expect((await hybrid.listAll()).map((r) => r.id), <String>['pool-owner']);

    await hybrid.leave('pool-owner');
    expect(transport.requests.last.uri.path, '/v1/rooms/111111');
    expect(
      transport.requests.last.headers['authorization'],
      'Bearer owner-tok',
    );
    expect(await hybrid.listAll(), isEmpty);
  });

  testWidgets('快速匹配：选范围点匹配直接进入房间详情，成员只读且退出释放名额', (tester) async {
    final repo = _MatchRepo(
      result: RoomMatchResult(
        room: _poolRoom(joinedCount: 2).asCloudRoom(),
        matched: true,
        isOwner: false,
        token: 'member-tok',
      ),
    );
    await _pumpHome(tester, repo);
    await _openQuickMatch(tester);
    expect(find.byKey(const ValueKey('quick-match-submit')), findsOneWidget);
    expect(find.text('60 分钟内出发'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('quick-match-time-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quick-match-time-30')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('quick-match-distance-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quick-match-distance-1')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('quick-match-pace-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quick-match-pace-1')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('quick-match-max-plus')));
    await tester.pumpAndSettle();
    expect(find.text('5 人'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('quick-match-submit')));
    await tester.pumpAndSettle();

    final request = repo.lastRequest!;
    expect(request.timeWindowMinutes, 30);
    expect(request.distanceMinKm, 3);
    expect(request.distanceMaxKm, 5);
    expect(request.paceMinS, 300);
    expect(request.paceMaxS, 390);
    expect(request.maxMembers, 5);

    expect(find.byKey(const ValueKey('match-notice')), findsOneWidget);
    expect(find.textContaining('已自动加入匹配池'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('2 / 5 人'), findsOneWidget);
    expect(find.text('3.0–5.0 km'), findsOneWidget);
    expect(find.text("5'00\"–6'30\""), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-room-button')), findsNothing);
    expect(find.byKey(const ValueKey('share-room-text')), findsNothing);
    expect(find.byKey(const ValueKey('show-room-qr')), findsNothing);

    final leaveButton = find.byKey(const ValueKey('leave-room-button'));
    await tester.tap(leaveButton);
    await tester.pumpAndSettle();
    expect(find.text('退出匹配？'), findsOneWidget);
    expect(find.text('退出匹配'), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('confirm-leave-room')));
    await tester.pumpAndSettle();
    expect(repo.left, <String>['pool-1']);
    expect(find.byKey(const ValueKey('match-notice')), findsNothing);
  });

  testWidgets('未配置轻云时点快速匹配只弹说明对话框，不进入表单', (tester) async {
    await _pumpHome(tester, _LocalOnlyRepo());
    await _openQuickMatch(tester);
    expect(find.text('快速匹配暂未开启'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quick-match-unavailable-ok')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quick-match-submit')), findsNothing);
  });

  testWidgets('已有进行中的匹配池时点快速匹配：提示并可回到当前匹配池', (tester) async {
    final repo = _MatchRepo(result: null);
    repo.room = _poolRoom(joinedCount: 2);
    repo.member = false;
    await _pumpHome(tester, repo);
    await _openQuickMatch(tester);

    expect(find.text('你已在一个匹配池中'), findsOneWidget);
    expect(find.textContaining('回到当前匹配池，或仍然重新匹配'), findsOneWidget);
    expect(find.textContaining('2 / 5 人'), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-match-reopen')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-match-rematch')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-match-submit')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('quick-match-reopen')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('room-code'))).data,
      '654321',
    );
    expect(repo.lastRequest, isNull);
  });

  testWidgets('匹配成员已有进行中的匹配池：回到池后仍按成员只读展示', (tester) async {
    final repo = _MatchRepo(result: null);
    repo.room = _poolRoom(joinedCount: 2);
    repo.member = true;
    await _pumpHome(tester, repo);
    await _openQuickMatch(tester);

    await tester.tap(find.byKey(const ValueKey('quick-match-reopen')));
    await tester.pumpAndSettle();
    expect(find.textContaining('你正在这个匹配池里'), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-room-button')), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('退出匹配'), findsOneWidget);
  });

  testWidgets('已有匹配池时可选仍然重新匹配；匹配窗已结束的旧池不再拦截', (tester) async {
    final repo = _MatchRepo(
      result: RoomMatchResult(
        room: _poolRoom(code: '777777', id: 'pool-new').asCloudRoom(),
        matched: false,
        isOwner: true,
        token: 'owner-new',
      ),
    );
    repo.room = _poolRoom(joinedCount: 1);
    await _pumpHome(tester, repo);
    await _openQuickMatch(tester);
    await tester.tap(find.byKey(const ValueKey('quick-match-rematch')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quick-match-submit')), findsOneWidget);
    expect(repo.lastRequest, isNull);

    await tester.tap(find.byKey(const ValueKey('quick-match-cancel')));
    await tester.pumpAndSettle();

    final ended = RunRoom.fromJson(
      _poolRoomJson(
        code: '111111',
        id: 'pool-ended',
        startAt: '2026-12-17T08:00:00.000Z',
        matchUntil: '2026-12-17T09:00:00.000Z',
      )..addAll(<String, dynamic>{
        'schema_version': RunRoom.schemaVersion,
        'host_device_id': 'cloud',
        'is_cloud': true,
      }),
    );
    final repo2 = _MatchRepo(result: null)..room = ended;
    await _pumpHome(tester, repo2);
    await _openQuickMatch(tester);
    expect(find.byKey(const ValueKey('quick-match-submit')), findsOneWidget);
    expect(find.text('你已在一个匹配池中'), findsNothing);
  });

  testWidgets('已有匹配池提示选取消：留在主页不进入表单', (tester) async {
    final repo = _MatchRepo(result: null)..room = _poolRoom(joinedCount: 1);
    await _pumpHome(tester, repo);
    await _openQuickMatch(tester);
    await tester.tap(find.byKey(const ValueKey('quick-match-existing-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('你已在一个匹配池中'), findsNothing);
    expect(find.byKey(const ValueKey('quick-match-submit')), findsNothing);
    expect(find.byKey(const ValueKey('quick-match-button')), findsOneWidget);
  });
}
