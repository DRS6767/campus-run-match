import 'dart:convert';

import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/room/data/cloud_room_api.dart';
import 'package:campus_run_match/features/room/data/cloud_room_cache.dart';
import 'package:campus_run_match/features/room/data/cloud_room_transport.dart';
import 'package:campus_run_match/features/room/data/hybrid_room_repository.dart';
import 'package:campus_run_match/features/room/data/local_room_repository.dart';
import 'package:campus_run_match/features/room/presentation/join_room_page.dart';
import 'package:campus_run_match/features/room/presentation/room_detail_page.dart';
import 'package:flutter/cupertino.dart';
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

Future<HybridRoomRepository> _hybrid(
  _QueueTransport transport, {
  DateTime Function()? clock,
}) async {
  final prefs = await SharedPreferences.getInstance();
  final local = LocalRoomRepository(
    preferences: prefs,
    clock: clock ?? () => DateTime.utc(2026, 12, 17, 10),
  );
  return HybridRoomRepository(
    local: local,
    cloud: CloudRoomApi(
      baseUrl: 'https://rooms.example.dev',
      transport: transport,
    ),
  );
}

Future<void> _pumpJoin(
  WidgetTester tester,
  HybridRoomRepository repository,
) async {
  await tester.pumpWidget(
    CupertinoApp(
      key: UniqueKey(),
      theme: AppTheme.light(),
      home: JoinRoomPage(
        repository: repository,
        campuses: const [],
        clock: () => DateTime.utc(2026, 12, 17, 11),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _enterCodeAndSubmit(WidgetTester tester, String code) async {
  await tester.enterText(find.byKey(const ValueKey('room-code-input')), code);
  await tester.tap(find.byKey(const ValueKey('join-room-submit')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('输入房间码查到别人的轻云房间：只读详情、不显示退出与附近共享', (tester) async {
    final transport = _QueueTransport([
      () async => CloudRoomResponse(
        statusCode: 200,
        body: jsonEncode(<String, dynamic>{'room': _serverRoom()}),
      ),
    ]);
    final repository = await _hybrid(transport);
    await _pumpJoin(tester, repository);

    expect(find.text('轻云房间：其他设备输入同一个房间码即可跨网络加入。'), findsOneWidget);
    expect(find.text('输入 6 位数字房间码，先查本机房间，再查轻云房间。'), findsOneWidget);

    await _enterCodeAndSubmit(tester, '654321');

    expect(find.text('654321'), findsOneWidget);
    expect(find.byKey(const ValueKey('cloud-remote-note')), findsOneWidget);
    expect(find.byKey(const ValueKey('lan-remote-note')), findsNothing);
    expect(find.byKey(const ValueKey('leave-room-button')), findsNothing);
    expect(find.byKey(const ValueKey('toggle-lan-share')), findsNothing);
    expect(find.byKey(const ValueKey('copy-room-code')), findsNothing);
    expect(find.byKey(const ValueKey('close-nearby-room')), findsOneWidget);

    expect(transport.requests, hasLength(1));
    expect(transport.requests.single.method, 'GET');
    expect(
      transport.requests.single.uri.toString(),
      'https://rooms.example.dev/v1/rooms/654321',
    );

    await tester.tap(find.byKey(const ValueKey('close-nearby-room')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('join-room-submit')), findsOneWidget);
  });

  testWidgets('查房遇到 410 过期、429 限流、断网分别提示可重试', (tester) async {
    final transport = _QueueTransport([
      () async => const CloudRoomResponse(statusCode: 410, body: '{}'),
      () async => const CloudRoomResponse(statusCode: 429, body: '{}'),
      () async => throw Exception('offline'),
    ]);
    final repository = await _hybrid(transport);
    await _pumpJoin(tester, repository);

    await _enterCodeAndSubmit(tester, '654321');
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('join-room-error'))).data,
      '房间已过期',
    );

    await _enterCodeAndSubmit(tester, '654320');
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('join-room-error'))).data,
      '操作太频繁，请稍后再试',
    );

    await _enterCodeAndSubmit(tester, '123456');
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('join-room-error'))).data,
      '查询房间失败，请重试',
    );
    expect(find.byKey(const ValueKey('join-room-submit')), findsOneWidget);
    expect(transport.requests, hasLength(3));
  });

  testWidgets('轻云房主详情：显示云端说明，退出确认后带令牌删除云端并返回', (tester) async {
    final transport = _QueueTransport([
      () async => CloudRoomResponse(
        statusCode: 201,
        body: jsonEncode(<String, dynamic>{
          'room': _serverRoom(),
          'owner_token': 'tok-1',
        }),
      ),
      () async => const CloudRoomResponse(statusCode: 204, body: ''),
    ]);
    final repository = await _hybrid(transport);
    final room = await repository.create(
      campusId: 'gzdx-dxc',
      spotId: 'gzdx-track',
      spotName: '田径场',
      startAt: DateTime.utc(2026, 12, 17, 12),
      maxMembers: 4,
      distanceKm: 5,
    );

    await tester.pumpWidget(
      CupertinoApp(
        key: UniqueKey(),
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => CupertinoPageScaffold(
            child: Center(
              child: CupertinoButton(
                key: const ValueKey('open-detail'),
                onPressed: () => Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                    builder: (_) => RoomDetailPage(
                      room: room,
                      campusName: '广州大学 · 大学城校区',
                      repository: repository,
                      clock: () => DateTime.utc(2026, 12, 17, 11),
                    ),
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-detail')));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -350));
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const ValueKey('room-storage-note'))).data,
      contains('轻云房间保存在云端'),
    );

    await tester.tap(find.byKey(const ValueKey('leave-room-button')));
    await tester.pumpAndSettle();
    expect(find.text('退出这个轻云房间？'), findsOneWidget);
    expect(find.text('退出后将从云端删除这个房间，其他设备无法再用房间码加入。'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('confirm-leave-room')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('open-detail')), findsOneWidget);
    expect(transport.requests, hasLength(2));
    expect(transport.requests.last.method, 'DELETE');
    expect(transport.requests.last.headers['authorization'], 'Bearer tok-1');
    expect(await repository.listAll(), isEmpty);
    expect(await CloudRoomCache().readAll(), isEmpty);
  });

  testWidgets('轻云房主删除失败时停留在详情并提示检查网络', (tester) async {
    final transport = _QueueTransport([
      () async => CloudRoomResponse(
        statusCode: 201,
        body: jsonEncode(<String, dynamic>{
          'room': _serverRoom(),
          'owner_token': 'tok-1',
        }),
      ),
      () async => const CloudRoomResponse(statusCode: 500, body: '{}'),
    ]);
    final repository = await _hybrid(transport);
    final room = await repository.create(
      campusId: 'gzdx-dxc',
      spotId: 'gzdx-track',
      spotName: '田径场',
      startAt: DateTime.utc(2026, 12, 17, 12),
      maxMembers: 4,
    );

    await tester.pumpWidget(
      CupertinoApp(
        key: UniqueKey(),
        theme: AppTheme.light(),
        home: RoomDetailPage(
          room: room,
          campusName: '广州大学 · 大学城校区',
          repository: repository,
          clock: () => DateTime.utc(2026, 12, 17, 11),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('leave-room-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-leave-room')));
    await tester.pumpAndSettle();

    expect(find.text('退出失败'), findsOneWidget);
    expect(find.text('没有删除云端房间，请检查网络后再试一次。'), findsOneWidget);
    expect(await repository.listAll(), hasLength(1));

    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('leave-room-button')), findsOneWidget);
  });

  testWidgets('轻云房主退出被限流时提示稍后再试并保留房间', (tester) async {
    final transport = _QueueTransport([
      () async => CloudRoomResponse(
        statusCode: 201,
        body: jsonEncode(<String, dynamic>{
          'room': _serverRoom(),
          'owner_token': 'tok-1',
        }),
      ),
      () async => const CloudRoomResponse(statusCode: 429, body: '{}'),
    ]);
    final repository = await _hybrid(transport);
    final room = await repository.create(
      campusId: 'gzdx-dxc',
      spotId: 'gzdx-track',
      spotName: '田径场',
      startAt: DateTime.utc(2026, 12, 17, 12),
      maxMembers: 4,
    );

    await tester.pumpWidget(
      CupertinoApp(
        key: UniqueKey(),
        theme: AppTheme.light(),
        home: RoomDetailPage(
          room: room,
          campusName: '广州大学 · 大学城校区',
          repository: repository,
          clock: () => DateTime.utc(2026, 12, 17, 11),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('leave-room-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-leave-room')));
    await tester.pumpAndSettle();

    expect(find.text('退出失败'), findsOneWidget);
    expect(find.text('操作太频繁，请稍后再试。'), findsOneWidget);
    expect(await repository.listAll(), hasLength(1));

    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('leave-room-button')), findsOneWidget);
  });
}
