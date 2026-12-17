import 'dart:convert';

import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/room/data/ble_room_announcer.dart';
import 'package:campus_run_match/features/room/data/ble_room_finder.dart';
import 'package:campus_run_match/features/room/data/ble_room_transport.dart';
import 'package:campus_run_match/features/room/data/composite_nearby_room_finder.dart';
import 'package:campus_run_match/features/room/data/lan_room_announcer.dart';
import 'package:campus_run_match/features/room/data/lan_room_finder.dart';
import 'package:campus_run_match/features/room/data/local_room_host.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/domain/ble_room_protocol.dart';
import 'package:campus_run_match/features/room/domain/lan_room_protocol.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:campus_run_match/features/room/presentation/nearby_rooms_page.dart';
import 'package:campus_run_match/features/room/presentation/room_detail_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime _now = DateTime.utc(2026, 12, 17, 10);

RunRoom _room({
  String code = '123456',
  String campusId = 'gzdx-dxc',
  String spotName = '田径场',
  DateTime? startAt,
  DateTime? createdAt,
  DateTime? expiresAt,
  String? note = '轻松跑',
}) {
  final created = createdAt ?? DateTime.utc(2026, 12, 17, 9);
  return RunRoom(
    id: 'room_$code',
    code: code,
    campusId: campusId,
    spotId: 'track',
    spotName: spotName,
    startAt: startAt ?? DateTime.utc(2026, 12, 17, 12),
    distanceKm: 5,
    paceText: "5'30\"",
    maxMembers: 4,
    note: note,
    hostDeviceId: 'device-secret',
    createdAt: created,
    expiresAt: expiresAt ?? created.add(const Duration(hours: 24)),
  );
}

class _FakeBleTransport implements BleRoomTransport {
  _FakeBleTransport({
    this.payloads = const [],
    this.startError,
    this.scanError,
  });

  final List<List<int>> payloads;
  final Object? startError;
  final Object? scanError;

  /// exchange 的固定返回值；为 null 时回退到广播端 onMessage 处理（测试可写）。
  List<int>? exchangeResult;
  List<int> Function()? offerProvider;
  List<int> Function(List<int> payload)? onMessage;
  List<List<int>>? lastScan;
  final List<List<int>> exchanged = <List<int>>[];
  int starts = 0;
  int stops = 0;
  int scans = 0;
  Duration? lastTimeout;

  List<int>? get advertised => offerProvider?.call();

  @override
  Future<void> startAdvertising({
    required List<int> Function() offerPayload,
    required List<int> Function(List<int> payload)? onMessage,
  }) async {
    starts++;
    if (startError != null) throw startError!;
    offerProvider = offerPayload;
    this.onMessage = onMessage;
  }

  @override
  Future<void> stopAdvertising() async {
    stops++;
    offerProvider = null;
    onMessage = null;
  }

  @override
  Future<List<BleScannedDevice>> scanOfferPayloads({
    required Duration timeout,
  }) async {
    scans++;
    lastTimeout = timeout;
    if (scanError != null) throw scanError!;
    return [
      for (var i = 0; i < payloads.length; i++)
        BleScannedDevice(id: 'dev-$i', payload: payloads[i]),
    ];
  }

  @override
  Future<List<int>?> exchange({
    required String id,
    required List<int> payload,
    required Duration timeout,
  }) async {
    exchanged.add(payload);
    if (exchangeResult != null) return exchangeResult;
    return onMessage?.call(payload);
  }
}

class _FakeNearbyFinder implements NearbyRoomFinder {
  _FakeNearbyFinder(this.handler);

  final Future<List<LanRoom>> Function() handler;
  int calls = 0;

  @override
  Future<List<LanRoom>> find() {
    calls++;
    return handler();
  }
}

class _FakeLanAnnouncer implements LanRoomAnnouncer {
  _FakeLanAnnouncer({this.throwsOnStart = false});

  final bool throwsOnStart;
  int starts = 0;
  int stops = 0;

  @override
  Future<void> start() async {
    starts++;
    if (throwsOnStart) throw StateError('lan failed');
  }

  @override
  Future<void> stop() async {
    stops++;
  }
}

class _FakeBleAnnouncer implements BleRoomAnnouncer {
  _FakeBleAnnouncer({this.throwsOnStart = false});

  final bool throwsOnStart;
  int starts = 0;
  int stops = 0;

  @override
  Future<void> start() async {
    starts++;
    if (throwsOnStart) throw StateError('ble failed');
  }

  @override
  Future<void> stop() async {
    stops++;
  }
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

void main() {
  group('蓝牙房间协议', () {
    test('offer 往返不带设备 ID，超长备注截断到 480 字节以内', () {
      final uuids = [bleRoomServiceUuid, bleRoomOfferCharacteristicUuid];
      final uuidPattern = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
      );
      for (final uuid in uuids) {
        expect(uuidPattern.hasMatch(uuid), isTrue);
      }

      final room = _room();
      final bytes = encodeBleRoomOffer(room: room, campusName: '广州大学 · 大学城校区');
      expect(bytes.length, lessThanOrEqualTo(bleMaxOfferBytes));
      final offer = decodeBleRoomOffer(bytes);
      expect(offer, isNotNull);
      expect(offer!.room.code, '123456');
      expect(offer.campusName, '广州大学 · 大学城校区');
      expect(offer.room.spotName, '田径场');
      expect(offer.room.note, '轻松跑');
      expect(utf8.decode(bytes), isNot(contains('device-secret')));

      final longRoom = _room(note: '慢跑注意拉伸' * 40);
      final longBytes = encodeBleRoomOffer(
        room: longRoom,
        campusName: '广州大学 · 大学城校区',
      );
      expect(longBytes.length, lessThanOrEqualTo(bleMaxOfferBytes));
      final longOffer = decodeBleRoomOffer(longBytes);
      expect(longOffer, isNotNull);
      expect(longOffer!.room.note, isNotNull);
      expect(longOffer.room.note!.length, lessThan(longRoom.note!.length));
      expect(utf8.decode(longBytes), isNot(contains('device-secret')));
    });

    test('特征值超长、非 offer 或损坏时返回 null', () {
      expect(decodeBleRoomOffer(const []), isNull);
      expect(
        decodeBleRoomOffer(List<int>.filled(bleMaxOfferBytes + 1, 32)),
        isNull,
      );
      expect(decodeBleRoomOffer(encodeLanProbe()), isNull);
      expect(decodeBleRoomOffer(utf8.encode('not-json')), isNull);
      expect(decodeBleRoomOffer(utf8.encode('{}')), isNull);
      final valid = encodeBleRoomOffer(
        room: _room(),
        campusName: '广州大学 · 大学城校区',
      );
      expect(decodeBleRoomOffer(valid), isNotNull);
    });
  });

  group('蓝牙广播与发现', () {
    test('广播端把编码后的 offer 交给传输，停止时调用停止', () async {
      final transport = _FakeBleTransport();
      final announcer = BluetoothBleRoomAnnouncer(
        session: LocalRoomHostSession(
          room: _room(),
          campusName: '广州大学 · 大学城校区',
          clock: () => _now,
        ),
        transportFactory: () => transport,
      );

      await announcer.start();
      expect(transport.starts, 1);
      expect(transport.advertised, isNotNull);
      final offer = decodeBleRoomOffer(transport.advertised!);
      expect(offer, isNotNull);
      expect(offer!.room.code, '123456');
      expect(
        utf8.decode(transport.advertised!),
        isNot(contains('device-secret')),
      );

      await announcer.stop();
      expect(transport.stops, 1);
      expect(transport.advertised, isNull);
    });

    test('广播启动失败会清理并抛出，不留下半开状态', () async {
      final transport = _FakeBleTransport(startError: StateError('off'));
      final announcer = BluetoothBleRoomAnnouncer(
        session: LocalRoomHostSession(
          room: _room(),
          campusName: '广州大学 · 大学城校区',
          clock: () => _now,
        ),
        transportFactory: () => transport,
      );
      await expectLater(announcer.start(), throwsStateError);
      expect(transport.stops, 1);
      await announcer.stop();
      expect(transport.stops, 1);
    });

    test('蓝牙发现只返回当前校区、未过期、去重并排序的房间', () async {
      final expired = _room(
        code: '444444',
        createdAt: DateTime.utc(2026, 12, 17, 8),
        expiresAt: DateTime.utc(2026, 12, 17, 9),
      );
      final otherCampus = _room(code: '333333', campusId: 'other-campus');
      final later = _room(
        code: '222222',
        startAt: DateTime.utc(2026, 12, 17, 13),
      );
      final earlier = _room(
        code: '111111',
        startAt: DateTime.utc(2026, 12, 17, 11),
      );
      List<int> encode(RunRoom room, [String campus = '广州大学 · 大学城校区']) =>
          encodeBleRoomOffer(room: room, campusName: campus);

      final transport = _FakeBleTransport(
        payloads: [
          encode(later),
          encode(earlier),
          encode(otherCampus),
          encode(expired),
          encode(later),
          utf8.encode('bad'),
          encodeLanProbe(),
        ],
      );
      final finder = BleNearbyRoomFinder(
        campusId: 'gzdx-dxc',
        timeout: const Duration(milliseconds: 30),
        transportFactory: () => transport,
        clock: () => _now,
      );

      final rooms = await finder.find();
      expect(rooms.map((r) => r.room.code).toList(), ['111111', '222222']);
      expect(rooms.every((r) => r.source == NearbyRoomSource.ble), isTrue);
      expect(rooms.every((r) => r.room.campusId == 'gzdx-dxc'), isTrue);
      expect(transport.scans, 1);
      expect(transport.lastTimeout, const Duration(milliseconds: 30));

      final failing = BleNearbyRoomFinder(
        campusId: 'gzdx-dxc',
        transportFactory: () =>
            _FakeBleTransport(scanError: StateError('denied')),
        clock: () => _now,
      );
      await expectLater(failing.find(), throwsStateError);
    });

    test('组合发现任一路成功即可用，合并去重排序，两路都失败才报错', () async {
      final lanRoom = LanRoom(
        room: _room(code: '123456'),
        campusName: '广州大学 · 大学城校区',
      );
      final sameFromBle = LanRoom(
        room: _room(code: '123456'),
        campusName: '广州大学 · 大学城校区',
        source: NearbyRoomSource.ble,
      );
      final bleOnly = LanRoom(
        room: _room(code: '222222', startAt: DateTime.utc(2026, 12, 17, 13)),
        campusName: '广州大学 · 大学城校区',
        source: NearbyRoomSource.ble,
      );
      final composite = CompositeNearbyRoomFinder(
        lan: _FakeNearbyFinder(() async => [lanRoom]),
        ble: _FakeNearbyFinder(() async => [sameFromBle, bleOnly]),
      );
      final merged = await composite.find();
      expect(merged.map((r) => r.room.code).toList(), ['123456', '222222']);
      expect(merged.first.source, NearbyRoomSource.lan);

      final bleOnlyFinder = CompositeNearbyRoomFinder(
        lan: _FakeNearbyFinder(() async => throw StateError('wifi off')),
        ble: _FakeNearbyFinder(() async => [bleOnly]),
      );
      final fallback = await bleOnlyFinder.find();
      expect(fallback.single.room.code, '222222');
      expect(fallback.single.source, NearbyRoomSource.ble);

      final bothFail = CompositeNearbyRoomFinder(
        lan: _FakeNearbyFinder(() async => throw StateError('wifi off')),
        ble: _FakeNearbyFinder(() async => throw StateError('ble off')),
      );
      await expectLater(bothFail.find(), throwsStateError);
    });
  });

  testWidgets('附近房间：同时展示 Wi-Fi 与蓝牙结果并标注来源', (tester) async {
    final lanFinder = _FakeNearbyFinder(
      () async => [
        LanRoom(
          room: _room(code: '123456'),
          campusName: '广州大学 · 大学城校区',
        ),
      ],
    );
    final bleFinder = _FakeNearbyFinder(
      () async => [
        LanRoom(
          room: _room(code: '222222', startAt: DateTime.utc(2026, 12, 17, 13)),
          campusName: '广州大学 · 大学城校区',
          source: NearbyRoomSource.ble,
        ),
      ],
    );
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: NearbyRoomsPage(finder: lanFinder, bleFinder: bleFinder),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('nearby-rooms-count')), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('nearby-rooms-count')))
          .data,
      '附近发现 2 个房间 · 点开看备注，申请后等房主同意',
    );
    expect(find.byKey(const ValueKey('nearby-room-123456')), findsOneWidget);
    expect(find.byKey(const ValueKey('nearby-room-222222')), findsOneWidget);
    expect(find.textContaining('· Wi-Fi'), findsOneWidget);
    expect(find.textContaining('· 蓝牙'), findsOneWidget);
    expect(lanFinder.calls, 1);
    expect(bleFinder.calls, 1);

    await tester.tap(find.byKey(const ValueKey('nearby-room-222222')));
    await tester.pumpAndSettle();
    expect(find.text('房间详情'), findsOneWidget);
    expect(
      find.text('来自附近设备（局域网 / 蓝牙）：房间只保存在对方设备上，对方关闭共享或离开后可能消失。'),
      findsOneWidget,
    );
  });

  testWidgets('房间详情：进入自动同时启动局域网与蓝牙，停止时都停止', (tester) async {
    final lan = _FakeLanAnnouncer();
    final ble = _FakeBleAnnouncer();
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RoomDetailPage(
          room: _room(),
          campusName: '广州大学 · 大学城校区',
          repository: _FakeRoomRepository(),
          clock: () => _now,
          announcerFactory: (_) => lan,
          bleAnnouncerFactory: (_) => ble,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(lan.starts, 1);
    expect(ble.starts, 1);
    await tester.dragUntilVisible(
      find.byKey(const ValueKey('lan-share-status')),
      find.byType(ListView),
      const Offset(0, -160),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lan-share-status')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('toggle-lan-share')));
    await tester.pumpAndSettle();
    expect(lan.stops, 1);
    expect(ble.stops, 1);
    expect(find.byKey(const ValueKey('lan-share-status')), findsNothing);
  });

  testWidgets('房间详情：仅蓝牙成功也算共享成功，两路都失败才提示', (tester) async {
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RoomDetailPage(
          room: _room(),
          campusName: '广州大学 · 大学城校区',
          repository: _FakeRoomRepository(),
          clock: () => _now,
          announcerFactory: (_) => _FakeLanAnnouncer(throwsOnStart: true),
          bleAnnouncerFactory: (_) => _FakeBleAnnouncer(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(
      find.byKey(const ValueKey('lan-share-status')),
      find.byType(ListView),
      const Offset(0, -160),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lan-share-status')), findsOneWidget);
    expect(find.byKey(const ValueKey('lan-share-error')), findsNothing);

    await tester.pumpWidget(
      CupertinoApp(
        key: UniqueKey(),
        theme: AppTheme.light(),
        home: RoomDetailPage(
          room: _room(),
          campusName: '广州大学 · 大学城校区',
          repository: _FakeRoomRepository(),
          clock: () => _now,
          announcerFactory: (_) => _FakeLanAnnouncer(throwsOnStart: true),
          bleAnnouncerFactory: (_) => _FakeBleAnnouncer(throwsOnStart: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(
      find.byKey(const ValueKey('lan-share-error')),
      find.byType(ListView),
      const Offset(0, -160),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lan-share-status')), findsNothing);
    expect(find.byKey(const ValueKey('lan-share-error')), findsOneWidget);
  });
}
