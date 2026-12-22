import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/room/data/ble_room_announcer.dart';
import 'package:campus_run_match/features/room/data/ble_room_finder.dart';
import 'package:campus_run_match/features/room/data/ble_room_transport.dart';
import 'package:campus_run_match/features/room/data/lan_room_announcer.dart';
import 'package:campus_run_match/features/room/data/lan_room_finder.dart';
import 'package:campus_run_match/features/room/data/lan_transport.dart';
import 'package:campus_run_match/features/room/data/local_room_host.dart';
import 'package:campus_run_match/features/room/data/local_room_repository.dart';
import 'package:campus_run_match/features/room/data/nearby_room_joiner.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/domain/ble_room_protocol.dart';
import 'package:campus_run_match/features/room/domain/lan_room_protocol.dart';
import 'package:campus_run_match/features/room/domain/room_match.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:campus_run_match/features/room/presentation/nearby_rooms_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final DateTime _now = DateTime.utc(2026, 12, 17, 10);
const _campusName = '广州大学 · 大学城校区';
const _hostAddress = '192.168.1.5';

RunRoom _room({
  String code = '123456',
  String id = 'room-1',
  String campusId = 'gzdx-dxc',
  int maxMembers = 2,
  int joinedCount = 1,
  DateTime? startAt,
  DateTime? matchUntil,
  double? dMin,
  double? dMax,
  int? pMin,
  int? pMax,
  DateTime? expiresAt,
}) => RunRoom(
  id: id,
  code: code,
  campusId: campusId,
  spotId: 'track',
  spotName: '田径场',
  startAt:
      startAt ?? (matchUntil != null ? _now : DateTime.utc(2026, 12, 17, 12)),
  distanceKm: 5,
  paceText: "5'30\"",
  maxMembers: maxMembers,
  note: '轻松跑',
  hostDeviceId: 'host-a',
  createdAt: DateTime.utc(2026, 12, 17, 9),
  expiresAt: expiresAt ?? DateTime.utc(2026, 12, 18, 9),
  joinedCount: joinedCount,
  matchUntil: matchUntil,
  matchDistanceMinKm: dMin,
  matchDistanceMaxKm: dMax,
  matchPaceMinS: pMin,
  matchPaceMaxS: pMax,
);

LanRoom _found(RunRoom room, {String campusName = _campusName}) => LanRoom(
  room: room,
  campusName: campusName,
  hostAddress: InternetAddress(_hostAddress),
  hostPort: lanDiscoveryPort,
);

class _FakeFinder implements NearbyRoomFinder {
  _FakeFinder(this.rooms);

  List<LanRoom> rooms;
  int calls = 0;

  @override
  Future<List<LanRoom>> find() async {
    calls++;
    return rooms;
  }
}

class _FakeJoiner implements NearbyRoomJoiner {
  _FakeJoiner({this.accepted = true, this.joinedCount, this.reason});

  bool accepted;
  int? joinedCount;
  String? reason;
  int joinCalls = 0;
  int leaveCalls = 0;
  String? lastToken;
  LanRoom? lastTarget;
  Map<String, String>? lastProfile;

  @override
  Future<NearbyJoinResult> join(
    LanRoom target, {
    required String token,
    Map<String, String>? profile,
  }) async {
    joinCalls++;
    lastToken = token;
    lastTarget = target;
    lastProfile = profile;
    final room = target.room;
    if (!accepted) {
      return NearbyJoinResult(
        accepted: false,
        reason: reason ?? 'full',
        joinedCount: room.joinedCount,
        maxMembers: room.maxMembers,
      );
    }
    return NearbyJoinResult(
      accepted: true,
      joinedCount: joinedCount ?? room.joinedCount + 1,
      maxMembers: room.maxMembers,
    );
  }

  @override
  Future<void> leave(LanRoom target, {required String token}) async {
    leaveCalls++;
    lastToken = token;
  }
}

// ---------- 内存 UDP 网络（与 lan_room_test 相同思路） ----------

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
  }) {
    final targets = _byPort[toPort];
    if (targets == null) return;
    for (final target in List.of(targets)) {
      if (target._closed) continue;
      target._controller.add(
        LanDatagram(
          bytes: bytes,
          address: InternetAddress(_hostAddress),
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
    _network.deliver(bytes: bytes, fromPort: boundPort, toPort: port);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _network.unregister(this);
    await _controller.close();
  }
}

// ---------- 内存 BLE 传输（广播端 & 中心端共用） ----------

class _FakeBleBus implements BleRoomTransport {
  List<int> Function()? offerProvider;
  List<int> Function(List<int> payload)? onMessage;
  String? lastExchangeId;
  int starts = 0;

  @override
  Future<void> startAdvertising({
    required List<int> Function() offerPayload,
    required List<int> Function(List<int> payload)? onMessage,
  }) async {
    starts++;
    offerProvider = offerPayload;
    this.onMessage = onMessage;
  }

  @override
  Future<void> stopAdvertising() async {
    offerProvider = null;
    onMessage = null;
  }

  @override
  Future<List<BleScannedDevice>> scanOfferPayloads({
    required Duration timeout,
  }) async {
    final offer = offerProvider;
    if (offer == null) return const [];
    return [BleScannedDevice(id: 'peripheral-1', payload: offer())];
  }

  @override
  Future<List<int>?> exchange({
    required String id,
    required List<int> payload,
    required Duration timeout,
  }) async {
    lastExchangeId = id;
    return onMessage?.call(payload);
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('加载 / 离开协议', () {
    test('join / join_ack / leave 往返且非法 token 返回 null', () {
      final join = decodeLanMessage(
        encodeLanJoin(code: '123456', token: 'token-aaaa'),
      );
      expect(join, isA<LanJoinRequest>());
      expect((join as LanJoinRequest).token, 'token-aaaa');
      expect(join.code, '123456');

      final ack = decodeLanMessage(
        encodeLanJoinAck(
          code: '123456',
          accepted: false,
          joinedCount: 2,
          maxMembers: 4,
          reason: 'full',
        ),
      );
      expect(ack, isA<LanJoinAck>());
      expect((ack as LanJoinAck).accepted, isFalse);
      expect(ack.reason, 'full');
      expect(ack.joinedCount, 2);
      expect(ack.maxMembers, 4);

      final okAck = decodeLanMessage(
        encodeLanJoinAck(
          code: '123456',
          accepted: true,
          joinedCount: 3,
          maxMembers: 4,
        ),
      ) as LanJoinAck;
      expect(okAck.accepted, isTrue);
      expect(okAck.reason, isNull);
      expect(okAck.joinedCount, 3);

      final leave = decodeLanMessage(
        encodeLanLeave(code: '123456', token: 'token-aaaa'),
      );
      expect(leave, isA<LanLeave>());

      expect(
        decodeLanMessage(
          utf8.encode(
            jsonEncode({
              'app': lanAppId,
              'v': 1,
              'type': 'join',
              'code': '123456',
              'token': 'bad',
            }),
          ),
        ),
        isNull,
      );
      expect(
        decodeLanMessage(
          utf8.encode(
            jsonEncode({
              'app': lanAppId,
              'v': 1,
              'type': 'leave',
              'code': '123456',
              'token': '',
            }),
          ),
        ),
        isNull,
      );
    });

    test('新 offer 携带人数与匹配范围；旧 offer 缺省按 1 人兼容', () {
      final room = _room(
        joinedCount: 3,
        maxMembers: 5,
        startAt: DateTime.utc(2026, 12, 17, 10),
        matchUntil: DateTime.utc(2026, 12, 17, 11),
        dMin: 3,
        dMax: 5,
        pMin: 300,
        pMax: 390,
      );
      final offer = decodeLanMessage(
        encodeLanOffer(room: room, campusName: _campusName),
      ) as LanOffer;
      expect(offer.room.joinedCount, 3);
      expect(offer.room.maxMembers, 5);
      expect(offer.room.matchUntil, DateTime.utc(2026, 12, 17, 11));
      expect(offer.room.matchDistanceMinKm, 3);
      expect(offer.room.matchDistanceMaxKm, 5);
      expect(offer.room.matchPaceMinS, 300);
      expect(offer.room.matchPaceMaxS, 390);

      final legacy = <String, dynamic>{
        'app': lanAppId,
        'v': lanProtocolVersion,
        'type': 'offer',
        'campus_name': _campusName,
        'room': <String, dynamic>{
          'code': '123456',
          'campus_id': 'gzdx-dxc',
          'spot_id': 'track',
          'spot_name': '田径场',
          'start_at': '2026-12-17T12:00:00.000Z',
          'max_members': 4,
          'created_at': '2026-12-17T09:00:00.000Z',
          'expires_at': '2026-12-18T09:00:00.000Z',
        },
      };
      final decoded =
          decodeLanMessage(utf8.encode(jsonEncode(legacy))) as LanOffer;
      expect(decoded.room.joinedCount, 1);
      expect(decoded.room.matchUntil, isNull);
    });
  });

  group('房主会话 LocalRoomHostSession', () {
    test('加入 / 续期 / 满员 / 离开 / 人数回调', () {
      final changes = <RunRoom>[];
      final session = LocalRoomHostSession(
        room: _room(maxMembers: 2),
        campusName: _campusName,
        clock: () => _now,
        onRoomChanged: changes.add,
      );
      expect(session.memberCount, 1);

      final first = session.handleJoin('token-aaaa');
      expect(first.accepted, isTrue);
      expect(first.joinedCount, 2);
      expect(session.memberCount, 2);
      expect(changes, hasLength(1));

      // 同一 token 续期不重复计数，也不再触发变更回调。
      final renew = session.handleJoin('token-aaaa');
      expect(renew.accepted, isTrue);
      expect(renew.joinedCount, 2);
      expect(changes, hasLength(1));

      final full = session.handleJoin('token-bbbb');
      expect(full.accepted, isFalse);
      expect(full.reason, 'full');
      expect(full.joinedCount, 2);

      final invalid = session.handleJoin('bad');
      expect(invalid.accepted, isFalse);
      expect(invalid.reason, 'invalid');

      session.handleLeave('token-aaaa');
      expect(session.memberCount, 1);
      expect(session.room.joinedCount, 1);
      expect(session.handleJoin('token-bbbb').accepted, isTrue);
      expect(session.room.joinedCount, 2);
      session.dispose();
    });

    test('过期房间拒绝加入；租约到期 sweep 自动回落人数', () {
      var now = _now;
      final session = LocalRoomHostSession(
        room: _room(maxMembers: 3),
        campusName: _campusName,
        clock: () => now,
      );
      expect(session.handleJoin('token-aaaa').joinedCount, 2);
      now = _now.add(const Duration(seconds: 46));
      session.sweep();
      expect(session.memberCount, 1);

      final expiredSession = LocalRoomHostSession(
        room: _room(expiresAt: DateTime.utc(2026, 12, 17, 9, 30)),
        campusName: _campusName,
        clock: () => _now,
      );
      final rejected = expiredSession.handleJoin('token-aaaa');
      expect(rejected.accepted, isFalse);
      expect(rejected.reason, 'expired');
      session.dispose();
      expiredSession.dispose();
    });

    test('BLE 控制消息 join / leave 编解码', () {
      final join = decodeBleControlMessage(
        encodeLanJoin(code: '123456', token: 'token-aaaa'),
      );
      expect(join, isA<LanJoinRequest>());
      expect(
        decodeBleControlMessage(
          encodeLanLeave(code: '123456', token: 'token-aaaa'),
        ),
        isA<LanLeave>(),
      );
      expect(decodeBleControlMessage(utf8.encode('bad')), isNull);
    });
  });

  group('局域网一键加入 / 退出（UDP）', () {
    test('发现 → join ack 人数生效 → 满员拒绝 → leave 回落', () async {
      final network = _FakeLanNetwork();
      final session = LocalRoomHostSession(
        room: _room(maxMembers: 2),
        campusName: _campusName,
        clock: () => _now,
      );
      final announcer = UdpLanRoomAnnouncer(
        session: session,
        transportFactory: network.bind,
        clock: () => _now,
      );
      await announcer.start();
      addTearDown(() async {
        await announcer.stop();
        session.dispose();
      });

      final finder = UdpNearbyRoomFinder(
        timeout: const Duration(milliseconds: 10),
        transportFactory: network.bind,
        clock: () => _now,
      );
      final rooms = await finder.find();
      expect(rooms, hasLength(1));
      final found = rooms.single;
      expect(found.hostAddress, InternetAddress(_hostAddress));
      expect(found.hostPort, lanDiscoveryPort);
      expect(found.room.joinedCount, 1);

      final joiner = LanRoomJoiner(
        transportFactory: network.bind,
        timeout: const Duration(milliseconds: 300),
      );
      final joined = await joiner.join(found, token: 'token-aaaa');
      expect(joined.accepted, isTrue);
      expect(joined.joinedCount, 2);
      expect(joined.maxMembers, 2);
      expect(session.memberCount, 2);

      final second = LanRoomJoiner(
        transportFactory: network.bind,
        timeout: const Duration(milliseconds: 300),
      );
      final rejected = await second.join(found, token: 'token-bbbb');
      expect(rejected.accepted, isFalse);
      expect(rejected.reason, 'full');

      await joiner.leave(found, token: 'token-aaaa');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(session.memberCount, 1);
    });
  });

  group('蓝牙一键加入 / 退出（GATT exchange）', () {
    test('BLE 发现带外设 id；join 写特征读 ack，人数更新；leave 回落', () async {
      final bus = _FakeBleBus();
      final session = LocalRoomHostSession(
        room: _room(maxMembers: 3),
        campusName: _campusName,
        clock: () => _now,
      );
      final announcer = BluetoothBleRoomAnnouncer(
        session: session,
        transportFactory: () => bus,
      );
      await announcer.start();
      addTearDown(() async {
        await announcer.stop();
        session.dispose();
      });

      final finder = BleNearbyRoomFinder(
        campusId: 'gzdx-dxc',
        timeout: const Duration(milliseconds: 10),
        transportFactory: () => bus,
        clock: () => _now,
      );
      final rooms = await finder.find();
      expect(rooms, hasLength(1));
      final found = rooms.single;
      expect(found.source, NearbyRoomSource.ble);
      expect(found.blePeripheralId, 'peripheral-1');

      final joiner = BleRoomJoiner(transportFactory: () => bus);
      final result = await joiner.join(found, token: 'token-aaaa');
      expect(result.accepted, isTrue);
      expect(result.joinedCount, 2);
      expect(bus.lastExchangeId, 'peripheral-1');
      expect(session.memberCount, 2);
      // 广播 offer 动态反映最新人数。
      expect(decodeBleRoomOffer(bus.offerProvider!())!.room.joinedCount, 2);

      await joiner.leave(found, token: 'token-aaaa');
      expect(session.memberCount, 1);
    });

    test('组合 joiner：首选通道 unavailable 时切另一通道，明确拒绝不重试', () async {
      final lan = _FakeJoiner(accepted: false, reason: 'unavailable');
      final ble = _FakeJoiner(accepted: true, joinedCount: 2);
      final composite = CompositeNearbyRoomJoiner(lan: lan, ble: ble);
      final target = LanRoom(
        room: _room(),
        campusName: _campusName,
        hostAddress: InternetAddress(_hostAddress),
        hostPort: lanDiscoveryPort,
        blePeripheralId: 'peripheral-1',
      );
      final result = await composite.join(target, token: 'token-aaaa');
      expect(result.accepted, isTrue);
      expect(lan.joinCalls, 1);
      expect(ble.joinCalls, 1);

      final lanFull = _FakeJoiner(accepted: false, reason: 'full');
      final ble2 = _FakeJoiner(accepted: true);
      final composite2 = CompositeNearbyRoomJoiner(lan: lanFull, ble: ble2);
      final rejected = await composite2.join(target, token: 'token-aaaa');
      expect(rejected.accepted, isFalse);
      expect(rejected.reason, 'full');
      expect(ble2.joinCalls, 0, reason: '房主明确拒绝时无需换通道');
    });
  });

  group('本地仓库：快速匹配 / 一键加入 / 心跳 / 退出', () {
    const request = RoomMatchRequest(
      campusId: 'gzdx-dxc',
      spotId: 'track',
      spotName: '田径场',
      timeWindowMinutes: 60,
      maxMembers: 4,
      distanceMinKm: 3,
      distanceMaxKm: 5,
      paceMinS: 300,
      paceMaxS: 390,
    );

    test('附近没有兼容池：本机建房成为房主，池字段与有效期正确', () async {
      final prefs = await SharedPreferences.getInstance();
      final finder = _FakeFinder(const []);
      final joiner = _FakeJoiner(accepted: false);
      final repo = LocalRoomRepository(
        preferences: prefs,
        clock: () => _now,
        codeGenerator: () => '111111',
        nearbyFinderFactory: (_) => finder,
        nearbyJoiner: joiner,
      );
      final result = await repo.match(request);
      expect(result.isOwner, isTrue);
      expect(result.room.isPool, isTrue);
      expect(result.room.code, '111111');
      expect(result.room.startAt, _now);
      expect(result.room.matchUntil, _now.add(const Duration(minutes: 60)));
      expect(result.room.joinedCount, 1);
      expect(result.room.maxMembers, 4);
      expect(result.room.matchDistanceMinKm, 3);
      expect(result.room.matchPaceMaxS, 390);
      expect(await repo.isJoinedMember(result.room.id), isFalse);
      expect(joiner.joinCalls, 0);
      expect((await repo.listAll()).single.code, '111111');
    });

    test('附近有兼容池：直接加入成为成员并持久化，再匹配幂等复用', () async {
      final prefs = await SharedPreferences.getInstance();
      final nearby = _found(
        _room(
          code: '222222',
          id: 'pool-host',
          maxMembers: 4,
          matchUntil: _now.add(const Duration(minutes: 30)),
          dMin: 3,
          dMax: 8,
          pMin: 240,
          pMax: 360,
        ),
      );
      final finder = _FakeFinder([nearby]);
      final joiner = _FakeJoiner(accepted: true, joinedCount: 2);
      final repo = LocalRoomRepository(
        preferences: prefs,
        clock: () => _now,
        codeGenerator: () => '333333',
        nearbyFinderFactory: (_) => finder,
        nearbyJoiner: joiner,
      );

      final result = await repo.match(request);
      expect(result.isOwner, isFalse);
      expect(result.matched, isTrue);
      expect(result.room.id, 'pool-host');
      expect(result.room.joinedCount, 2);
      expect(joiner.joinCalls, 1);
      expect(await repo.isJoinedMember('pool-host'), isTrue);
      final stored = await repo.listAll();
      expect(stored.map((r) => r.id), ['pool-host']);
      expect((await repo.findByCode('222222'))?.joinedCount, 2);

      final again = await repo.match(request);
      expect(again.isOwner, isFalse);
      expect(again.room.id, 'pool-host');
      expect(joiner.joinCalls, 1, reason: '已是成员时复用本地记录不再请求房主');
    });

    test('退出房间：清掉房主房间 / 已加入 / 待审批记录，不残留在房间或匹配池列表', () async {
      final prefs = await SharedPreferences.getInstance();
      final joiner = _FakeJoiner(accepted: true, joinedCount: 2);
      final repo = LocalRoomRepository(
        preferences: prefs,
        clock: () => _now,
        idGenerator: () => 'room-owned',
        codeGenerator: () => '444444',
        nearbyFinderFactory: (_) => _FakeFinder(const []),
        nearbyJoiner: joiner,
        memberTokenGenerator: () => 'token-aaaa',
      );

      // 1) 房主房间：退出即删除。
      final owned = await repo.create(
        campusId: 'gzdx-dxc',
        spotId: 'track',
        spotName: '田径场',
        startAt: DateTime.utc(2026, 12, 17, 12),
        maxMembers: 4,
      );
      expect(await repo.listAll(), hasLength(1));
      await repo.leave(owned.id);
      expect(await repo.listAll(), isEmpty);
      expect(await repo.findByCode('444444'), isNull);

      // 2) 已加入的附近房间：退出即删除本机成员记录，并通知房主释放名额。
      final joinedTarget = _found(_room(code: '555555', id: 'lan_555555'));
      final joined = await repo.joinNearby(joinedTarget);
      expect(joined.ok, isTrue);
      expect(await repo.listAll(), hasLength(1));
      await repo.leave(joined.room!.id);
      expect(await repo.listAll(), isEmpty);
      expect(await repo.isJoinedMember(joined.room!.id), isFalse);
      expect(joiner.leaveCalls, 1);

      // 3) 待审批申请：取消后删除待审批记录并通知房主。
      final pendingJoiner = _FakeJoiner(accepted: false, reason: 'pending');
      final pendingRepo = LocalRoomRepository(
        preferences: prefs,
        clock: () => _now,
        nearbyFinderFactory: (_) => _FakeFinder(const []),
        nearbyJoiner: pendingJoiner,
        memberTokenGenerator: () => 'token-bbbb',
      );
      final pending = await pendingRepo.joinNearby(
        _found(_room(code: '666666', id: 'lan_666666')),
      );
      expect(pending.pending, isTrue);
      expect(prefs.getString(LocalRoomRepository.pendingRoomsKey), isNotNull);
      await pendingRepo.leave('lan_666666');
      expect(prefs.getString(LocalRoomRepository.pendingRoomsKey), '[]');
      expect(pendingJoiner.leaveCalls, 1);
      expect(await pendingRepo.listAll(), isEmpty);

      // 4) 同一房间码的房主房间与成员记录在退出时一并清掉（不残留旧记录）。
      final mixedRepo = LocalRoomRepository(
        preferences: prefs,
        clock: () => _now,
        idGenerator: () => 'room-mixed',
        codeGenerator: () => '777777',
        nearbyFinderFactory: (_) => _FakeFinder(const []),
        nearbyJoiner: pendingJoiner,
      );
      await mixedRepo.create(
        campusId: 'gzdx-dxc',
        spotId: 'track',
        spotName: '田径场',
        startAt: DateTime.utc(2026, 12, 17, 12),
        maxMembers: 4,
      );
      await prefs.setString(
        LocalRoomRepository.joinedRoomsKey,
        jsonEncode([
          {
            'room': _room(code: '777777', id: 'lan_777777').toJson(),
            'campus_name': _campusName,
            'source': 'lan',
            'token': 'token-cccc',
          },
        ]),
      );
      expect(await mixedRepo.listAll(), hasLength(2));
      await mixedRepo.leave('lan_777777');
      expect(await mixedRepo.listAll(), isEmpty);
      expect(await mixedRepo.findByCode('777777'), isNull);
    });

    test('不兼容的附近房间被跳过：不同校区 / 非池 / 已结束 / 已满 / 范围不重叠', () async {
      final candidates = <LanRoom>[
        _found(_room(code: '200001', id: 'a', campusId: 'other-campus')),
        _found(_room(code: '200002', id: 'b')),
        _found(
          _room(
            code: '200003',
            id: 'c',
            matchUntil: _now.subtract(const Duration(minutes: 1)),
            startAt: _now.subtract(const Duration(minutes: 30)),
            expiresAt: _now.add(const Duration(hours: 10)),
          ),
        ),
        _found(
          _room(
            code: '200004',
            id: 'd',
            joinedCount: 4,
            maxMembers: 4,
            matchUntil: _now.add(const Duration(minutes: 30)),
          ),
        ),
        _found(
          _room(
            code: '200005',
            id: 'e',
            matchUntil: _now.add(const Duration(minutes: 30)),
            dMin: 8,
          ),
        ),
        _found(
          _room(
            code: '200006',
            id: 'f',
            matchUntil: _now.add(const Duration(minutes: 30)),
            pMin: 420,
            pMax: 480,
          ),
        ),
      ];
      for (final item in candidates) {
        expect(
          LocalRoomRepository.isCompatiblePoolRoom(item.room, request, _now),
          isFalse,
          reason: 'code=${item.room.code}',
        );
      }
      expect(
        LocalRoomRepository.isCompatiblePoolRoom(
          _room(
            code: '200007',
            matchUntil: _now.add(const Duration(minutes: 30)),
          ),
          request,
          _now,
        ),
        isTrue,
      );

      final prefs = await SharedPreferences.getInstance();
      final joiner = _FakeJoiner(accepted: true);
      final repo = LocalRoomRepository(
        preferences: prefs,
        clock: () => _now,
        codeGenerator: () => '444444',
        nearbyFinderFactory: (_) => _FakeFinder(candidates),
        nearbyJoiner: joiner,
      );
      final result = await repo.match(request);
      expect(result.isOwner, isTrue);
      expect(result.room.code, '444444');
      expect(joiner.joinCalls, 0);
    });

    test('附近加入被拒（满员）时回落为本机建房', () async {
      final prefs = await SharedPreferences.getInstance();
      final nearby = _found(
        _room(
          code: '555555',
          id: 'pool-full',
          maxMembers: 3,
          matchUntil: _now.add(const Duration(minutes: 30)),
        ),
      );
      final joiner = _FakeJoiner(accepted: false, reason: 'full');
      final repo = LocalRoomRepository(
        preferences: prefs,
        clock: () => _now,
        codeGenerator: () => '666666',
        nearbyFinderFactory: (_) => _FakeFinder([nearby]),
        nearbyJoiner: joiner,
      );
      final result = await repo.match(request);
      expect(joiner.joinCalls, 1);
      expect(result.isOwner, isTrue);
      expect(result.room.code, '666666');
      expect(await repo.isJoinedMember('pool-full'), isFalse);
    });

    test('成员心跳续期更新人数；退出通知房主并删记录；房主退出删本机记录', () async {
      final prefs = await SharedPreferences.getInstance();
      final nearby = _found(
        _room(
          code: '777777',
          id: 'pool-live',
          maxMembers: 4,
          matchUntil: _now.add(const Duration(minutes: 30)),
        ),
      );
      final joiner = _FakeJoiner(accepted: true, joinedCount: 2);
      final repo = LocalRoomRepository(
        preferences: prefs,
        clock: () => _now,
        codeGenerator: () => '888888',
        nearbyFinderFactory: (_) => _FakeFinder([nearby]),
        nearbyJoiner: joiner,
      );
      final joined = await repo.match(request);
      expect(joined.isOwner, isFalse);
      final token = joiner.lastToken!;
      expect(token.isNotEmpty, isTrue);

      joiner.joinedCount = 4;
      final fresh = await repo.heartbeatMembership(joined.room);
      expect(fresh?.joinedCount, 4);
      expect((await repo.findByCode('777777'))?.joinedCount, 4);

      await repo.updateJoinedCount('pool-live', 3);
      expect((await repo.findByCode('777777'))?.joinedCount, 3);

      await repo.leave('pool-live');
      expect(joiner.leaveCalls, 1);
      expect(joiner.lastToken, token);
      expect(await repo.isJoinedMember('pool-live'), isFalse);
      expect(await repo.listAll(), isEmpty);

      // 房主创建池后退出：删除本机记录。
      final ownerRepo = LocalRoomRepository(
        preferences: prefs,
        clock: () => _now,
        codeGenerator: () => '999999',
        nearbyFinderFactory: (_) => _FakeFinder(const []),
        nearbyJoiner: _FakeJoiner(),
      );
      final owned = await ownerRepo.match(request);
      expect(owned.isOwner, isTrue);
      await ownerRepo.updateJoinedCount(owned.room.id, 2);
      expect((await ownerRepo.findByCode('999999'))?.joinedCount, 2);
      await expectLater(
        (ownerRepo as RoomEditable).update(
          roomId: owned.room.id,
          spotId: 'track',
          spotName: '田径场',
          startAt: owned.room.startAt,
          maxMembers: 1,
        ),
        throwsArgumentError,
      );
      final edited = await ownerRepo.update(
        roomId: owned.room.id,
        spotId: 'track',
        spotName: '田径场',
        startAt: owned.room.startAt,
        maxMembers: 3,
      );
      expect(edited.joinedCount, 2);
      expect(edited.isPool, isTrue);
      await ownerRepo.leave(owned.room.id);
      expect(await ownerRepo.findByCode('999999'), isNull);
      expect(await ownerRepo.listAll(), isEmpty);
    });
  });

  testWidgets('附近房间：查看详情后申请加入进入详情（成员语义 / 人数 / 退出）', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final nearby = _found(_room(code: '121212', id: 'pool-ui', maxMembers: 4));
    final joiner = _FakeJoiner(accepted: true, joinedCount: 2);
    final repo = LocalRoomRepository(
      preferences: prefs,
      clock: () => _now,
      nearbyFinderFactory: (_) => _FakeFinder([nearby]),
      nearbyJoiner: joiner,
    );
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: NearbyRoomsPage(
          finder: _FakeFinder([nearby]),
          repository: repo,
          clock: () => _now,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nearby-room-121212')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nearby-room-121212')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nearby-room-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('nearby-sheet-join')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nearby-sheet-join')));
    await tester.pumpAndSettle();

    expect(find.text('房间详情'), findsOneWidget);
    expect(joiner.joinCalls, 1);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('room-joined-count'))).data,
      '2 / 4 人',
    );
    expect(find.byKey(const ValueKey('match-notice')), findsOneWidget);
    expect(find.textContaining('已加入附近房间'), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-room-button')), findsNothing);
    expect(find.byKey(const ValueKey('toggle-lan-share')), findsNothing);
    expect(find.byKey(const ValueKey('match-member-note')), findsOneWidget);

    final leaveButton = find.byKey(const ValueKey('leave-room-button'));
    await tester.ensureVisible(leaveButton);
    await tester.tap(leaveButton);
    await tester.pumpAndSettle();
    expect(find.text('退出房间？'), findsOneWidget);
    await tester.tap(find.text('退出房间').last);
    await tester.pumpAndSettle();

    expect(joiner.leaveCalls, 1);
    expect(await repo.isJoinedMember('pool-ui'), isFalse);
    expect(find.text('附近房间'), findsOneWidget);
  });

  testWidgets('附近房间：加入被拒（满员）弹窗提示并留在列表', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final nearby = _found(_room(code: '131313', id: 'pool-full'));
    final joiner = _FakeJoiner(accepted: false, reason: 'full');
    final repo = LocalRoomRepository(
      preferences: prefs,
      clock: () => _now,
      nearbyFinderFactory: (_) => _FakeFinder([nearby]),
      nearbyJoiner: joiner,
    );
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: NearbyRoomsPage(
          finder: _FakeFinder([nearby]),
          repository: repo,
          clock: () => _now,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nearby-room-131313')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nearby-sheet-join')));
    await tester.pumpAndSettle();
    expect(find.text('加入房间失败'), findsOneWidget);
    expect(find.text('房间已满员，换一个附近房间试试。'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.text('附近房间'), findsOneWidget);
    expect(await repo.isJoinedMember('pool-full'), isFalse);
  });
}
