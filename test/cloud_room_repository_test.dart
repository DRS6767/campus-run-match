import 'dart:convert';

import 'package:campus_run_match/features/room/data/cloud_room_api.dart';
import 'package:campus_run_match/features/room/data/cloud_room_cache.dart';
import 'package:campus_run_match/features/room/data/cloud_room_transport.dart';
import 'package:campus_run_match/features/room/data/default_room_repository.dart';
import 'package:campus_run_match/features/room/data/hybrid_room_repository.dart';
import 'package:campus_run_match/features/room/data/local_room_repository.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  final List<Future<CloudRoomResponse> Function()> handlers;
  final List<_RecordedRequest> requests = <_RecordedRequest>[];

  @override
  Future<CloudRoomResponse> send({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    String? body,
  }) {
    requests.add(
      _RecordedRequest(method: method, uri: uri, headers: headers, body: body),
    );
    return handlers.removeAt(0)();
  }
}

Map<String, dynamic> _serverRoom({
  String code = '654321',
  String id = 'cloud-1',
}) => <String, dynamic>{
  'id': id,
  'code': code,
  'campus_id': 'gzdx-dxc',
  'spot_id': 'gzdx-track',
  'spot_name': '田径场',
  'start_at': '2026-12-17T12:00:00.000Z',
  'distance_km': 5.0,
  'pace_text': "5'30\"",
  'max_members': 4,
  'note': '轻松跑',
  'created_at': '2026-12-17T10:00:00.000Z',
  'expires_at': '2026-12-18T10:00:00.000Z',
};

void main() {
  final now = DateTime.utc(2026, 12, 17, 10);

  test('轻云创建会缓存房主房间与令牌；查房命中缓存不再联网；退出删除云端并清缓存，本机房间仍走本机', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final transport = _QueueTransport([
      () async => CloudRoomResponse(
        statusCode: 201,
        body: jsonEncode(<String, dynamic>{
          'room': _serverRoom(),
          'owner_token': 'tok-1',
        }),
      ),
      () async => const CloudRoomResponse(statusCode: 204, body: ''),
      () async => const CloudRoomResponse(statusCode: 404, body: '{}'),
    ]);
    final local = LocalRoomRepository(
      preferences: prefs,
      idGenerator: () => 'local-1',
      codeGenerator: () => '111111',
      clock: () => now,
    );
    final hybrid = HybridRoomRepository(
      local: local,
      cloud: CloudRoomApi(
        baseUrl: 'https://rooms.example.dev',
        transport: transport,
      ),
    );
    expect(hybrid.cloudEnabled, isTrue);

    final cloudRoom = await hybrid.create(
      campusId: 'gzdx-dxc',
      spotId: 'gzdx-track',
      spotName: '田径场',
      startAt: DateTime.utc(2026, 12, 17, 12),
      maxMembers: 4,
      distanceKm: 5,
      paceText: "5'30\"",
      note: '轻松跑',
    );
    expect(cloudRoom.isCloud, isTrue);
    expect(cloudRoom.code, '654321');
    expect(transport.requests, hasLength(1));

    final all = await hybrid.listAll();
    expect(all.map((room) => room.id), <String>['cloud-1']);
    expect(await hybrid.isOwnedLocally('cloud-1'), isTrue);

    final cachedRoom = await hybrid.findByCode('654321');
    expect(cachedRoom?.code, '654321');
    expect(cachedRoom?.isCloud, isTrue);
    expect(transport.requests, hasLength(1), reason: '房主房间从本机缓存命中');

    await hybrid.leave('cloud-1');
    expect(transport.requests, hasLength(2));
    expect(transport.requests.last.method, 'DELETE');
    expect(transport.requests.last.headers['authorization'], 'Bearer tok-1');
    expect(await hybrid.listAll(), isEmpty);
    expect(await hybrid.findByCode('654321'), isNull);
    expect(transport.requests, hasLength(3));
    expect(transport.requests.last.method, 'GET');
    expect(await CloudRoomCache().readAll(), isEmpty);

    // 本机创建的房间（绕过云端直接写本地）仍只走本地。
    final localRoom = await local.create(
      campusId: 'gzdx-dxc',
      spotId: 'gzdx-track',
      spotName: '田径场',
      startAt: DateTime.utc(2026, 12, 17, 12),
      maxMembers: 4,
    );
    expect(localRoom.code, '111111');
    expect((await hybrid.findByCode('111111'))?.isCloud, isFalse);
    expect(await hybrid.isOwnedLocally('local-1'), isTrue);
    await hybrid.leave('local-1');
    expect(transport.requests, hasLength(3), reason: '退出本机房间不请求云端');
    expect(await local.listAll(), isEmpty);
  });

  test('查房顺序：本机优先，其次缓存，最后云端；云端 404 / 410 / 断网分别处理', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final local = LocalRoomRepository(
      preferences: prefs,
      idGenerator: () => 'local-1',
      codeGenerator: () => '111111',
      clock: () => now,
    );
    await local.create(
      campusId: 'gzdx-dxc',
      spotId: 'gzdx-track',
      spotName: '田径场',
      startAt: DateTime.utc(2026, 12, 17, 12),
      maxMembers: 4,
    );

    final transport = _QueueTransport([
      () async => CloudRoomResponse(
        statusCode: 200,
        body: jsonEncode(<String, dynamic>{
          'room': _serverRoom(code: '222222', id: 'cloud-2'),
        }),
      ),
      () async => const CloudRoomResponse(statusCode: 404, body: '{}'),
      () async => const CloudRoomResponse(statusCode: 410, body: '{}'),
      () async => throw Exception('offline'),
    ]);
    final hybrid = HybridRoomRepository(
      local: local,
      cloud: CloudRoomApi(
        baseUrl: 'https://rooms.example.dev',
        transport: transport,
      ),
    );

    final localRoom = await hybrid.findByCode(' 111111 ');
    expect(localRoom?.id, 'local-1');
    expect(transport.requests, isEmpty);

    final cloudRoom = await hybrid.findByCode('222222');
    expect(cloudRoom?.id, 'cloud-2');
    expect(cloudRoom?.isCloud, isTrue);
    expect(cloudRoom?.hostDeviceId, 'cloud');
    expect(await hybrid.isOwnedLocally('cloud-2'), isFalse);
    final list = await hybrid.listAll();
    expect(list.map((room) => room.id), <String>['local-1']);

    expect(await hybrid.findByCode('333333'), isNull);

    await expectLater(
      hybrid.findByCode('444444'),
      throwsA(
        isA<RoomLookupException>().having(
          (error) => error.kind,
          'kind',
          RoomLookupError.expired,
        ),
      ),
    );

    await expectLater(
      hybrid.findByCode('555555'),
      throwsA(
        isA<RoomLookupException>().having(
          (error) => error.kind,
          'kind',
          RoomLookupError.network,
        ),
      ),
    );
    expect(transport.requests, hasLength(4));
  });

  test('未配置轻云时保持纯本机；clear 同时清掉本机数据与轻云缓存', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'room_draft_v1': '{"note":"旧草稿"}',
    });
    final prefs = await SharedPreferences.getInstance();

    final transport = _QueueTransport([
      () async => CloudRoomResponse(
        statusCode: 201,
        body: jsonEncode(<String, dynamic>{
          'room': _serverRoom(),
          'owner_token': 'tok-1',
        }),
      ),
    ]);
    final localOnly = LocalRoomRepository(
      preferences: prefs,
      idGenerator: () => 'local-1',
      codeGenerator: () => '111111',
      clock: () => now,
    );
    final noCloud = HybridRoomRepository(local: localOnly);
    expect(noCloud.cloudEnabled, isFalse);
    final localRoom = await noCloud.create(
      campusId: 'gzdx-dxc',
      spotId: 'gzdx-track',
      spotName: '田径场',
      startAt: DateTime.utc(2026, 12, 17, 12),
      maxMembers: 4,
    );
    expect(localRoom.isCloud, isFalse);
    expect(localRoom.code, '111111');
    expect(localRoom.hostDeviceId, isNot('cloud'));

    final hybrid = HybridRoomRepository(
      local: LocalRoomRepository(preferences: prefs, clock: () => now),
      cloud: CloudRoomApi(
        baseUrl: 'https://rooms.example.dev',
        transport: transport,
      ),
    );
    await hybrid.create(
      campusId: 'gzdx-dxc',
      spotId: 'gzdx-track',
      spotName: '田径场',
      startAt: DateTime.utc(2026, 12, 17, 12),
      maxMembers: 4,
    );
    expect((await CloudRoomCache().readAll()), hasLength(1));

    await hybrid.clear();
    expect(await CloudRoomCache().readAll(), isEmpty);
    expect(prefs.getString('rooms_v1'), isNull);
    expect(prefs.getString('device_id_v1'), isNull);
    expect(prefs.getString('room_draft_v1'), isNull);
  });

  test('默认仓库工厂：未给地址返回本地仓库，给了地址返回轻云仓库', () {
    final local = createDefaultRoomRepository(apiBase: '');
    expect(local, isA<LocalRoomRepository>());
    expect(local, isNot(isA<CloudRoomAware>()));

    final cloud = createDefaultRoomRepository(
      apiBase: 'https://rooms.example.dev',
    );
    expect(cloud, isA<HybridRoomRepository>());
    expect((cloud as CloudRoomAware).cloudEnabled, isTrue);
  });

  test('RunRoom：本机 JSON 往返不变；asCloudRoom 标记 isCloud 且不带真实设备 ID', () {
    final local = RunRoom(
      id: 'r1',
      code: '123456',
      campusId: 'c',
      spotId: 's',
      spotName: '田径场',
      startAt: DateTime.utc(2026, 12, 17, 12),
      maxMembers: 4,
      hostDeviceId: 'device-secret',
      createdAt: now,
      expiresAt: now.add(const Duration(hours: 24)),
    );
    final roundTrip = RunRoom.fromJson(local.toJson());
    expect(roundTrip.isCloud, isFalse);
    expect(roundTrip.toJson().containsKey('is_cloud'), isFalse);
    expect(roundTrip.hostDeviceId, 'device-secret');

    final cloud = local.asCloudRoom();
    expect(cloud.isCloud, isTrue);
    expect(cloud.hostDeviceId, 'cloud');
    final cloudRoundTrip = RunRoom.fromJson(cloud.toJson());
    expect(cloudRoundTrip.isCloud, isTrue);
    expect(cloudRoundTrip.hostDeviceId, 'cloud');
  });
}
