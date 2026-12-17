import 'dart:async';
import 'dart:convert';

import 'package:campus_run_match/features/room/data/cloud_room_api.dart';
import 'package:campus_run_match/features/room/data/cloud_room_transport.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:flutter_test/flutter_test.dart';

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

class _FakeTransport implements CloudRoomTransport {
  _FakeTransport(this.handler);

  final Future<CloudRoomResponse> Function(_RecordedRequest request) handler;
  final List<_RecordedRequest> requests = <_RecordedRequest>[];

  @override
  Future<CloudRoomResponse> send({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    String? body,
  }) {
    final request = _RecordedRequest(
      method: method,
      uri: uri,
      headers: headers,
      body: body,
    );
    requests.add(request);
    return handler(request);
  }
}

Map<String, dynamic> _serverRoom({
  String code = '654321',
  String id = 'cloud-room-1',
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
  test('创建轻云房间：上传公开字段、不带设备 ID，解析宿主令牌与云房间标记', () async {
    final transport = _FakeTransport(
      (request) async => CloudRoomResponse(
        statusCode: 201,
        body: jsonEncode(<String, dynamic>{
          'room': _serverRoom(),
          'owner_token': 'owner-token-1',
        }),
      ),
    );
    final api = CloudRoomApi(
      baseUrl: 'https://rooms.example.dev/',
      transport: transport,
    );

    final result = await api.create(
      campusId: 'gzdx-dxc',
      spotId: 'gzdx-track',
      spotName: '田径场',
      startAt: DateTime.utc(2026, 12, 17, 12),
      maxMembers: 4,
      distanceKm: 5,
      paceText: " 5'30\" ",
      note: ' 轻松跑 ',
    );

    expect(transport.requests, hasLength(1));
    final request = transport.requests.single;
    expect(request.method, 'POST');
    expect(request.uri.toString(), 'https://rooms.example.dev/v1/rooms');
    expect(request.headers['content-type'], contains('application/json'));
    final sent = jsonDecode(request.body!) as Map<String, dynamic>;
    expect(sent, <String, dynamic>{
      'campus_id': 'gzdx-dxc',
      'spot_id': 'gzdx-track',
      'spot_name': '田径场',
      'start_at': '2026-12-17T12:00:00.000Z',
      'max_members': 4,
      'distance_km': 5.0,
      'pace_text': "5'30\"",
      'note': '轻松跑',
    });
    expect(sent.containsKey('host_device_id'), isFalse);
    expect(sent.containsKey('device_id'), isFalse);

    expect(result.ownerToken, 'owner-token-1');
    expect(result.room.code, '654321');
    expect(result.room.isCloud, isTrue);
    expect(result.room.hostDeviceId, 'cloud');
    expect(result.room.maxMembers, 4);
    expect(result.room.distanceKm, 5.0);
  });

  test('查房：200 返回云房间；404 返回 null', () async {
    final responses = <CloudRoomResponse>[
      CloudRoomResponse(
        statusCode: 200,
        body: jsonEncode(<String, dynamic>{'room': _serverRoom()}),
      ),
      const CloudRoomResponse(
        statusCode: 404,
        body: '{"error":"room_not_found"}',
      ),
    ];
    final transport = _FakeTransport((request) async => responses.removeAt(0));
    final api = CloudRoomApi(
      baseUrl: 'https://rooms.example.dev',
      transport: transport,
    );

    final found = await api.findByCode('654321');
    expect(found, isNotNull);
    expect(found!.code, '654321');
    expect(found.isCloud, isTrue);
    expect(found.hostDeviceId, 'cloud');
    expect(transport.requests.single.method, 'GET');
    expect(
      transport.requests.single.uri.toString(),
      'https://rooms.example.dev/v1/rooms/654321',
    );

    final missing = await api.findByCode('000000');
    expect(missing, isNull);
  });

  test('查房异常：410 过期、500 / 断网 / 坏响应给出对应错误', () async {
    Future<RoomLookupException> capture(
      Future<CloudRoomResponse> Function(_RecordedRequest) handler,
    ) async {
      final api = CloudRoomApi(
        baseUrl: 'https://rooms.example.dev',
        transport: _FakeTransport(handler),
      );
      try {
        await api.findByCode('654321');
      } on RoomLookupException catch (error) {
        return error;
      }
      fail('应该抛出 RoomLookupException');
    }

    final expired = await capture(
      (_) async => const CloudRoomResponse(statusCode: 410, body: '{}'),
    );
    expect(expired.kind, RoomLookupError.expired);

    final serverError = await capture(
      (_) async => const CloudRoomResponse(statusCode: 500, body: '{}'),
    );
    expect(serverError.kind, RoomLookupError.network);

    final offline = await capture((_) async => throw TimeoutException('slow'));
    expect(offline.kind, RoomLookupError.network);

    final badBody = await capture(
      (_) async => const CloudRoomResponse(statusCode: 200, body: '{"room":1}'),
    );
    expect(badBody.kind, RoomLookupError.invalidResponse);
  });

  test('删除房间：带 Bearer 房主令牌；204 / 404 视为成功，403 抛错', () async {
    final responses = <CloudRoomResponse>[
      const CloudRoomResponse(statusCode: 204, body: ''),
      const CloudRoomResponse(statusCode: 404, body: '{}'),
      const CloudRoomResponse(statusCode: 403, body: '{}'),
    ];
    final transport = _FakeTransport((request) async => responses.removeAt(0));
    final api = CloudRoomApi(
      baseUrl: 'https://rooms.example.dev',
      transport: transport,
    );

    await api.delete(code: '654321', ownerToken: 'tok-1');
    expect(transport.requests.last.method, 'DELETE');
    expect(
      transport.requests.last.uri.toString(),
      'https://rooms.example.dev/v1/rooms/654321',
    );
    expect(transport.requests.last.headers['authorization'], 'Bearer tok-1');

    await api.delete(code: '654321', ownerToken: 'tok-1');
    expect(
      () => api.delete(code: '654321', ownerToken: 'bad'),
      throwsA(isA<CloudRoomException>()),
    );

    final offline = CloudRoomApi(
      baseUrl: 'https://rooms.example.dev',
      transport: _FakeTransport((_) async => throw TimeoutException('slow')),
    );
    expect(
      () => offline.delete(code: '654321', ownerToken: 'tok-1'),
      throwsA(isA<CloudRoomException>()),
    );
  });

  test('创建失败与非法响应都会抛 CloudRoomException', () async {
    final serverError = CloudRoomApi(
      baseUrl: 'https://rooms.example.dev',
      transport: _FakeTransport(
        (_) async => const CloudRoomResponse(statusCode: 500, body: '{}'),
      ),
    );
    expect(
      () => serverError.create(
        campusId: 'c',
        spotId: 's',
        spotName: 'n',
        startAt: DateTime.utc(2026, 12, 17, 12),
        maxMembers: 4,
      ),
      throwsA(isA<CloudRoomException>()),
    );

    final badBody = CloudRoomApi(
      baseUrl: 'https://rooms.example.dev',
      transport: _FakeTransport(
        (_) async => CloudRoomResponse(
          statusCode: 201,
          body: jsonEncode(<String, dynamic>{'room': _serverRoom()}),
        ),
      ),
    );
    expect(
      () => badBody.create(
        campusId: 'c',
        spotId: 's',
        spotName: 'n',
        startAt: DateTime.utc(2026, 12, 17, 12),
        maxMembers: 4,
      ),
      throwsA(isA<CloudRoomException>()),
    );
  });

  test('编辑轻云房间：PUT 带房主令牌并只上传公开字段，解析更新后的云房间', () async {
    final transport = _FakeTransport(
      (request) async => CloudRoomResponse(
        statusCode: 200,
        body: jsonEncode(<String, dynamic>{
          'room': <String, dynamic>{
            ..._serverRoom(),
            'spot_id': 'gzdx-gym',
            'spot_name': '体育馆',
            'max_members': 6,
            'distance_km': null,
            'pace_text': null,
            'note': '慢跑',
          },
        }),
      ),
    );
    final api = CloudRoomApi(
      baseUrl: 'https://rooms.example.dev',
      transport: transport,
    );

    final updated = await api.update(
      code: '654321',
      ownerToken: 'tok-1',
      campusId: 'gzdx-dxc',
      spotId: 'gzdx-gym',
      spotName: '体育馆',
      startAt: DateTime.utc(2026, 12, 17, 13, 30),
      maxMembers: 6,
      paceText: '   ',
      note: ' 慢跑 ',
    );

    final request = transport.requests.single;
    expect(request.method, 'PUT');
    expect(request.uri.toString(), 'https://rooms.example.dev/v1/rooms/654321');
    expect(request.headers['authorization'], 'Bearer tok-1');
    expect(request.headers['content-type'], contains('application/json'));
    final sent = jsonDecode(request.body!) as Map<String, dynamic>;
    expect(sent, <String, dynamic>{
      'campus_id': 'gzdx-dxc',
      'spot_id': 'gzdx-gym',
      'spot_name': '体育馆',
      'start_at': '2026-12-17T13:30:00.000Z',
      'max_members': 6,
      'note': '慢跑',
    });
    expect(sent.containsKey('distance_km'), isFalse);
    expect(sent.containsKey('pace_text'), isFalse);
    expect(sent.containsKey('host_device_id'), isFalse);

    expect(updated.code, '654321');
    expect(updated.spotName, '体育馆');
    expect(updated.maxMembers, 6);
    expect(updated.distanceKm, isNull);
    expect(updated.paceText, isNull);
    expect(updated.note, '慢跑');
    expect(updated.isCloud, isTrue);
    expect(updated.hostDeviceId, 'cloud');
  });

  test('编辑轻云房间异常：403 / 404 / 410 / 500 / 断网 / 坏响应映射为对应错误', () async {
    CloudRoomApi apiFor(Future<CloudRoomResponse> Function() handler) =>
        CloudRoomApi(
          baseUrl: 'https://rooms.example.dev',
          transport: _FakeTransport((_) => handler()),
        );

    Future<RoomUpdateException> capture(
      Future<CloudRoomResponse> Function() handler,
    ) async {
      try {
        await apiFor(handler).update(
          code: '654321',
          ownerToken: 'tok-1',
          campusId: 'gzdx-dxc',
          spotId: 'gzdx-track',
          spotName: '田径场',
          startAt: DateTime.utc(2026, 12, 17, 12),
          maxMembers: 4,
        );
      } on RoomUpdateException catch (error) {
        return error;
      }
      fail('应该抛出 RoomUpdateException');
    }

    expect(
      (await capture(
        () async => const CloudRoomResponse(statusCode: 403, body: '{}'),
      )).kind,
      RoomUpdateError.forbidden,
    );
    expect(
      (await capture(
        () async => const CloudRoomResponse(statusCode: 404, body: '{}'),
      )).kind,
      RoomUpdateError.notFound,
    );
    expect(
      (await capture(
        () async => const CloudRoomResponse(statusCode: 410, body: '{}'),
      )).kind,
      RoomUpdateError.expired,
    );
    expect(
      (await capture(
        () async => const CloudRoomResponse(statusCode: 500, body: '{}'),
      )).kind,
      RoomUpdateError.invalidResponse,
    );
    expect(
      (await capture(() async => throw TimeoutException('slow'))).kind,
      RoomUpdateError.network,
    );
    expect(
      (await capture(
        () async =>
            const CloudRoomResponse(statusCode: 200, body: '{"room":1}'),
      )).kind,
      RoomUpdateError.invalidResponse,
    );
  });

  test(
    '429 限流：查房返回 rateLimited，创建 / 编辑 / 删除抛 RoomRateLimitedException',
    () async {
      final lookup = CloudRoomApi(
        baseUrl: 'https://rooms.example.dev',
        transport: _FakeTransport(
          (_) async => const CloudRoomResponse(statusCode: 429, body: '{}'),
        ),
      );
      await expectLater(
        lookup.findByCode('654321'),
        throwsA(
          isA<RoomLookupException>().having(
            (error) => error.kind,
            'kind',
            RoomLookupError.rateLimited,
          ),
        ),
      );

      final createApi = CloudRoomApi(
        baseUrl: 'https://rooms.example.dev',
        transport: _FakeTransport(
          (_) async => const CloudRoomResponse(statusCode: 429, body: '{}'),
        ),
      );
      await expectLater(
        createApi.create(
          campusId: 'c',
          spotId: 's',
          spotName: 'n',
          startAt: DateTime.utc(2026, 12, 17, 12),
          maxMembers: 4,
        ),
        throwsA(isA<RoomRateLimitedException>()),
      );

      final updateApi = CloudRoomApi(
        baseUrl: 'https://rooms.example.dev',
        transport: _FakeTransport(
          (_) async => const CloudRoomResponse(statusCode: 429, body: '{}'),
        ),
      );
      await expectLater(
        updateApi.update(
          code: '654321',
          ownerToken: 'tok-1',
          campusId: 'c',
          spotId: 's',
          spotName: 'n',
          startAt: DateTime.utc(2026, 12, 17, 12),
          maxMembers: 4,
        ),
        throwsA(isA<RoomRateLimitedException>()),
      );

      final deleteApi = CloudRoomApi(
        baseUrl: 'https://rooms.example.dev',
        transport: _FakeTransport(
          (_) async => const CloudRoomResponse(statusCode: 429, body: '{}'),
        ),
      );
      await expectLater(
        deleteApi.delete(code: '654321', ownerToken: 'tok-1'),
        throwsA(isA<RoomRateLimitedException>()),
      );
    },
  );
}
