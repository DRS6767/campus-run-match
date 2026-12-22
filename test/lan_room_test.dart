import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/application/campus_selection_controller.dart';
import 'package:campus_run_match/features/campus/data/campus_repository.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/campus/presentation/campus_home_page.dart';
import 'package:campus_run_match/features/room/data/ble_room_announcer.dart';
import 'package:campus_run_match/features/room/data/lan_room_announcer.dart';
import 'package:campus_run_match/features/room/data/lan_room_finder.dart';
import 'package:campus_run_match/features/room/data/lan_transport.dart';
import 'package:campus_run_match/features/room/data/local_room_host.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/domain/lan_room_protocol.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:campus_run_match/features/room/presentation/nearby_rooms_page.dart';
import 'package:campus_run_match/features/room/presentation/room_detail_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime _now = DateTime.utc(2026, 12, 17, 10);

RunRoom _room({
  String code = '123456',
  String spotName = '田径场',
  DateTime? startAt,
  double? distanceKm = 5,
  String? paceText = "5'30\"",
  String? note = '轻松跑',
}) {
  final createdAt = DateTime.utc(2026, 12, 17, 9);
  return RunRoom(
    id: 'room_$code',
    code: code,
    campusId: 'gzdx-dxc',
    spotId: 'track',
    spotName: spotName,
    startAt: startAt ?? DateTime.utc(2026, 12, 17, 12),
    distanceKm: distanceKm,
    paceText: paceText,
    maxMembers: 4,
    note: note,
    hostDeviceId: 'device-1',
    createdAt: createdAt,
    expiresAt: createdAt.add(const Duration(hours: 24)),
  );
}

class _FakeTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class _ConstCampusRepository extends CampusRepository {
  const _ConstCampusRepository(this.dataset);

  final CampusDataset dataset;

  @override
  Future<CampusDataset> loadBundled() async => dataset;
}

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

class _FakeFinder implements NearbyRoomFinder {
  _FakeFinder(this.handler);

  final Future<List<LanRoom>> Function(int call) handler;
  int calls = 0;

  @override
  Future<List<LanRoom>> find() {
    calls++;
    return handler(calls);
  }
}

class _FakeAnnouncer implements LanRoomAnnouncer {
  _FakeAnnouncer({this.throwsOnStart = false});

  final bool throwsOnStart;
  int starts = 0;
  int stops = 0;

  @override
  Future<void> start() async {
    starts++;
    if (throwsOnStart) throw StateError('bind failed');
  }

  @override
  Future<void> stop() async {
    stops++;
  }
}

class _FakeBleAnnouncer implements BleRoomAnnouncer {
  _FakeBleAnnouncer({this.throwsOnStart = false});

  final bool throwsOnStart;

  @override
  Future<void> start() async {
    if (throwsOnStart) throw StateError('ble failed');
  }

  @override
  Future<void> stop() async {}
}

/// 内存 UDP 网络：广播发给所有同端口端点，单播按端口投递。
class _FakeLanNetwork {
  final Map<int, List<_FakeTransport>> _byPort = {};
  int _nextEphemeral = 50000;

  Future<LanTransport> bind(int port) async {
    final actual = port == 0 ? _nextEphemeral++ : port;
    final transport = _FakeTransport(this, actual);
    _byPort.putIfAbsent(actual, () => []).add(transport);
    return transport;
  }

  void unregister(_FakeTransport transport) {
    _byPort[transport.boundPort]?.remove(transport);
  }

  void deliver({
    required List<int> bytes,
    required int fromPort,
    required int toPort,
    bool broadcast = false,
  }) {
    final targets = _byPort[toPort];
    if (targets == null) return;
    for (final target in List.of(targets)) {
      if (target._closed) continue;
      target._controller.add(
        LanDatagram(
          bytes: bytes,
          address: InternetAddress('192.168.1.5'),
          port: fromPort,
        ),
      );
    }
  }
}

class _FakeTransport implements LanTransport {
  _FakeTransport(this._network, this.boundPort);

  final _FakeLanNetwork _network;
  @override
  final int boundPort;
  final StreamController<LanDatagram> _controller =
      StreamController<LanDatagram>.broadcast();
  bool _closed = false;

  @override
  Stream<LanDatagram> get datagrams => _controller.stream;

  @override
  void setBroadcastEnabled(bool enabled) {}

  @override
  void send(List<int> bytes, InternetAddress address, int port) {
    if (_closed) return;
    _network.deliver(
      bytes: bytes,
      fromPort: boundPort,
      toPort: port,
      broadcast: address.address == '255.255.255.255',
    );
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _network.unregister(this);
    await _controller.close();
  }
}

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data!;

Map<String, dynamic> _offerJson({
  Object? app = lanAppId,
  Object? version = lanProtocolVersion,
  Object? type = 'offer',
  Object? campusName = '广州大学 · 大学城校区',
  Map<String, dynamic>? roomOverrides,
}) {
  final room = <String, dynamic>{
    'code': '123456',
    'campus_id': 'gzdx-dxc',
    'spot_id': 'track',
    'spot_name': '田径场',
    'start_at': '2026-12-17T12:00:00.000Z',
    'distance_km': 5,
    'pace_text': "5'30\"",
    'max_members': 4,
    'note': '轻松跑',
    'created_at': '2026-12-17T09:00:00.000Z',
    'expires_at': '2026-12-18T09:00:00.000Z',
    ...?roomOverrides,
  };
  return {
    'app': app,
    'v': version,
    'type': type,
    'campus_name': campusName,
    'room': room,
  };
}

List<int> _bytes(Map<String, dynamic> json) => utf8.encode(jsonEncode(json));

void main() {
  group('局域网房间协议', () {
    test('probe 编解码往返；版本 / app / 类型不对返回 null', () {
      expect(decodeLanMessage(encodeLanProbe()), isA<LanProbe>());
      expect(
        decodeLanMessage(_bytes(_offerJson(type: 'probe'))),
        isA<LanProbe>(),
      );
      expect(decodeLanMessage(_bytes(_offerJson(type: 'hello'))), isNull);
      expect(decodeLanMessage(_bytes(_offerJson(app: 'other'))), isNull);
      expect(decodeLanMessage(_bytes(_offerJson(version: 2))), isNull);
      expect(decodeLanMessage(_bytes(_offerJson(version: 1.0))), isNull);
      expect(decodeLanMessage(_bytes(_offerJson(version: '1'))), isNull);
      expect(decodeLanMessage(utf8.encode('not json')), isNull);
      expect(decodeLanMessage(const []), isNull);
    });

    test('offer 编解码往返，不带设备 ID', () {
      final room = _room();
      final message = decodeLanMessage(
        encodeLanOffer(room: room, campusName: '广州大学 · 大学城校区'),
      );
      expect(message, isA<LanOffer>());
      final offer = message as LanOffer;
      expect(offer.campusName, '广州大学 · 大学城校区');
      expect(offer.room.code, '123456');
      expect(offer.room.campusId, 'gzdx-dxc');
      expect(offer.room.spotName, '田径场');
      expect(offer.room.startAt, DateTime.utc(2026, 12, 17, 12));
      expect(offer.room.distanceKm, 5);
      expect(offer.room.paceText, "5'30\"");
      expect(offer.room.maxMembers, 4);
      expect(offer.room.note, '轻松跑');
      expect(offer.room.hostDeviceId, 'lan');
      expect(offer.room.id, 'lan_123456');
      final raw = utf8.decode(
        encodeLanOffer(room: room, campusName: '广州大学 · 大学城校区'),
      );
      expect(raw, isNot(contains('device-1')));
    });

    test('offer 字段非法、超长或过期时间不合法时返回 null', () {
      expect(
        decodeLanMessage(_bytes(_offerJson(roomOverrides: {'code': '12345'}))),
        isNull,
      );
      expect(decodeLanMessage(_bytes(_offerJson(campusName: '  '))), isNull);
      expect(
        decodeLanMessage(_bytes(_offerJson(roomOverrides: {'max_members': 1}))),
        isNull,
      );
      expect(
        decodeLanMessage(
          _bytes(_offerJson(roomOverrides: {'distance_km': -5})),
        ),
        isNull,
      );
      expect(
        decodeLanMessage(
          _bytes(
            _offerJson(
              roomOverrides: {'expires_at': '2026-12-17T08:00:00.000Z'},
            ),
          ),
        ),
        isNull,
      );
      expect(
        decodeLanMessage(
          _bytes(_offerJson(roomOverrides: {'start_at': 'bad-time'})),
        ),
        isNull,
      );
      expect(
        decodeLanMessage(_bytes(_offerJson(roomOverrides: {'pace_text': ''}))),
        isNull,
      );
      expect(decodeLanMessage(List<int>.filled(2049, 32)), isNull);
    });
  });

  group('局域网发现与共享', () {
    test('共享端回应 probe，发现端拿到房间；停止共享或过期后不再出现', () async {
      final network = _FakeLanNetwork();
      final announcer = UdpLanRoomAnnouncer(
        session: LocalRoomHostSession(
          room: _room(),
          campusName: '广州大学 · 大学城校区',
          clock: () => _now,
        ),
        transportFactory: network.bind,
        clock: () => _now,
      );
      await announcer.start();

      final finder = UdpNearbyRoomFinder(
        timeout: const Duration(milliseconds: 10),
        transportFactory: network.bind,
        clock: () => _now,
      );
      final rooms = await finder.find();
      expect(rooms, hasLength(1));
      expect(rooms.single.room.code, '123456');
      expect(rooms.single.campusName, '广州大学 · 大学城校区');
      expect(rooms.single.room.spotName, '田径场');

      final expiredFinder = UdpNearbyRoomFinder(
        timeout: const Duration(milliseconds: 10),
        transportFactory: network.bind,
        clock: () => _now.add(const Duration(hours: 25)),
      );
      expect(await expiredFinder.find(), isEmpty);

      await announcer.stop();
      expect(await finder.find(), isEmpty);
    });

    test('多个房间按出发时间排序，重复 offer 去重', () async {
      final network = _FakeLanNetwork();
      final later = UdpLanRoomAnnouncer(
        session: LocalRoomHostSession(
          room: _room(
            code: '222222',
            spotName: '图书馆',
            startAt: DateTime.utc(2026, 12, 17, 13),
          ),
          campusName: '广州大学 · 大学城校区',
          clock: () => _now,
        ),
        transportFactory: network.bind,
        clock: () => _now,
      );
      final earlier = UdpLanRoomAnnouncer(
        session: LocalRoomHostSession(
          room: _room(
            code: '111111',
            spotName: '田径场',
            startAt: DateTime.utc(2026, 12, 17, 11),
          ),
          campusName: '华南师范大学 · 大学城校区',
          clock: () => _now,
        ),
        transportFactory: network.bind,
        clock: () => _now,
      );
      await later.start();
      await earlier.start();

      final finder = UdpNearbyRoomFinder(
        timeout: const Duration(milliseconds: 10),
        transportFactory: network.bind,
        clock: () => _now,
      );
      final rooms = await finder.find();
      expect(rooms.map((r) => r.room.code).toList(), ['111111', '222222']);
      expect(rooms.first.campusName, '华南师范大学 · 大学城校区');

      await later.stop();
      await earlier.stop();
    });
  });

  testWidgets('共享端进入详情自动开启；开启失败时提示，不崩溃', (tester) async {
    final fake = _FakeAnnouncer(throwsOnStart: true);
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RoomDetailPage(
          room: _room(),
          campusName: '广州大学 · 大学城校区',
          repository: _FakeRoomRepository(),
          clock: () => _now,
          announcerFactory: (_) => fake,
          bleAnnouncerFactory: (_) => _FakeBleAnnouncer(throwsOnStart: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();

    expect(fake.starts, 1);
    expect(find.byKey(const ValueKey('lan-share-error')), findsOneWidget);
    expect(find.text('共享失败：请确认已连接 Wi-Fi、开启蓝牙，并允许附近设备权限。'), findsOneWidget);
    expect(find.text('共享给附近设备'), findsOneWidget);
  });

  testWidgets('共享端自动开启，可手动停止 / 重新开启，退出页面时自动停止', (tester) async {
    final fake = _FakeAnnouncer();
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RoomDetailPage(
          room: _room(),
          campusName: '广州大学 · 大学城校区',
          repository: _FakeRoomRepository(),
          clock: () => _now,
          announcerFactory: (_) => fake,
          bleAnnouncerFactory: (_) => _FakeBleAnnouncer(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(fake.starts, 1, reason: '进入详情即自动广播');

    await tester.dragUntilVisible(
      find.byKey(const ValueKey('lan-share-status')),
      find.byType(ListView),
      const Offset(0, -160),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lan-share-status')), findsOneWidget);
    expect(find.text('停止共享给附近设备'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('toggle-lan-share')));
    await tester.pumpAndSettle();
    expect(fake.stops, 1);
    expect(find.byKey(const ValueKey('lan-share-status')), findsNothing);
    expect(find.text('共享给附近设备'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('toggle-lan-share')));
    await tester.pumpAndSettle();
    expect(fake.starts, 2);
    expect(find.byKey(const ValueKey('lan-share-status')), findsOneWidget);

    await tester.pumpWidget(
      CupertinoApp(theme: AppTheme.light(), home: const SizedBox.shrink()),
    );
    await tester.pumpAndSettle();
    expect(fake.stops, 2, reason: '退出页面停止共享');
  });

  testWidgets('附近房间：展示发现结果，点进远程详情只读并可关闭', (tester) async {
    final finder = _FakeFinder(
      (_) async => [LanRoom(room: _room(), campusName: '广州大学 · 大学城校区')],
    );
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: NearbyRoomsPage(finder: finder),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      _textOf(tester, 'nearby-rooms-count'),
      '附近发现 1 个房间 · 点开看备注，申请后等房主同意',
    );
    expect(find.byKey(const ValueKey('nearby-room-123456')), findsOneWidget);
    expect(find.text('广州大学 · 大学城校区 · 田径场'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nearby-room-123456')));
    await tester.pumpAndSettle();

    expect(find.text('房间详情'), findsOneWidget);
    expect(_textOf(tester, 'room-code'), '123456');
    expect(
      find.text('来自附近设备（局域网 / 蓝牙）：房间只保存在对方设备上，对方关闭共享或离开后可能消失。'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('close-nearby-room')), findsOneWidget);
    expect(find.byKey(const ValueKey('leave-room-button')), findsNothing);
    expect(find.byKey(const ValueKey('toggle-lan-share')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('close-nearby-room')));
    await tester.pumpAndSettle();
    expect(find.text('附近房间'), findsOneWidget);
    expect(find.byKey(const ValueKey('nearby-room-123456')), findsOneWidget);
  });

  testWidgets('附近房间：空列表与搜索失败均可重新搜索', (tester) async {
    final emptyFinder = _FakeFinder((_) async => const []);
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: NearbyRoomsPage(finder: emptyFinder),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('附近没有房间'), findsOneWidget);
    expect(emptyFinder.calls, 1);
    await tester.tap(find.text('重新搜索'));
    await tester.pumpAndSettle();
    expect(emptyFinder.calls, 2);

    final errorFinder = _FakeFinder((_) async => throw StateError('offline'));
    await tester.pumpWidget(
      CupertinoApp(
        key: UniqueKey(),
        theme: AppTheme.light(),
        home: NearbyRoomsPage(finder: errorFinder),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nearby-rooms-error')), findsOneWidget);
    expect(find.text('搜索失败'), findsOneWidget);
    expect(find.text('请确认已连接 Wi-Fi 或热点、开启蓝牙，并允许本地网络与附近设备权限。'), findsOneWidget);
    expect(errorFinder.calls, 1);
    await tester.tap(find.text('重新搜索'));
    await tester.pumpAndSettle();
    expect(errorFinder.calls, 2);
  });

  testWidgets('校区主页有「附近房间」入口并进入发现页', (tester) async {
    final dataset = CampusDataset.decode(
      File('assets/data/campuses.json').readAsStringSync(),
    );
    final campus = dataset.campuses.firstWhere((c) => c.id == 'gzdx-dxc');
    final controller = CampusSelectionController(
      repository: _ConstCampusRepository(dataset),
    );
    addTearDown(controller.dispose);
    final finder = _FakeFinder(
      (_) async => [
        LanRoom(
          room: _room(code: '654321'),
          campusName: '广州大学 · 大学城校区',
        ),
      ],
    );

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: CampusHomePage(
          campus: campus,
          controller: controller,
          tileProvider: _FakeTileProvider(),
          nearbyRoomFinder: finder,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.text('集合点'), const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nearby-rooms-button')));
    await tester.pumpAndSettle();

    expect(find.text('附近房间'), findsOneWidget);
    expect(find.byKey(const ValueKey('nearby-room-654321')), findsOneWidget);
    expect(finder.calls, 1);
  });

  testWidgets('房主收到新申请只局部刷新申请区，不重建房间头部', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    LocalRoomHostSession? captured;
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RoomDetailPage(
          room: _room(),
          campusName: '广州大学 · 大学城校区',
          repository: _FakeRoomRepository(),
          clock: () => _now,
          hostSummary: const <String, String>{'username': '房主'},
          announcerFactory: (session) {
            captured = session;
            return _FakeAnnouncer();
          },
          bleAnnouncerFactory: (_) => _FakeBleAnnouncer(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(captured, isNotNull);
    expect(find.byKey(const ValueKey('applicants-count')), findsOneWidget);

    final codeBefore = tester.widget<Text>(
      find.byKey(const ValueKey('room-code')),
    );
    final ack = captured!.handleJoin(
      'token-dddd',
      profile: const <String, String>{'nickname': '小红'},
    );
    expect(ack.reason, 'pending');
    await tester.pump();

    expect(find.text('待审批 1 人'), findsOneWidget);
    expect(find.byKey(const ValueKey('applicant-token-dddd')), findsOneWidget);
    expect(
      identical(
        codeBefore,
        tester.widget<Text>(find.byKey(const ValueKey('room-code'))),
      ),
      isTrue,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
