import 'dart:async';
import 'dart:io';

import 'package:campus_run_match/features/room/data/lan_transport.dart';
import 'package:campus_run_match/features/room/data/local_room_host.dart';
import 'package:campus_run_match/features/room/data/local_room_repository.dart';
import 'package:campus_run_match/features/room/data/world_channel_service.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:campus_run_match/features/room/domain/world_channel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeWorldNet {
  final Map<String, _FakeWorldTransport> nodes =
      <String, _FakeWorldTransport>{};
  final Map<String, Set<String>> _links = <String, Set<String>>{};

  _FakeWorldTransport node(String id) {
    final existing = nodes[id];
    if (existing != null) return existing;
    final node = _FakeWorldTransport(this, id);
    nodes[id] = node;
    _links[id] = <String>{};
    return node;
  }

  void link(String a, String b) {
    node(a);
    node(b);
    _links[a]!.add(b);
    _links[b]!.add(a);
  }

  void broadcast(String from, List<int> bytes) {
    for (final target in List<String>.of(_links[from] ?? const <String>{})) {
      nodes[target]?.deliver(
        LanDatagram(
          bytes: bytes,
          address: InternetAddress.loopbackIPv4,
          port: 45455,
        ),
      );
    }
  }
}

class _FakeWorldTransport implements LanTransport {
  _FakeWorldTransport(this._net, this.id)
    : _controller = StreamController<LanDatagram>.broadcast();

  final _FakeWorldNet _net;
  final String id;
  final StreamController<LanDatagram> _controller;
  bool _closed = false;

  @override
  int get boundPort => 45455;

  @override
  Stream<LanDatagram> get datagrams => _controller.stream;

  @override
  void setBroadcastEnabled(bool enabled) {}

  @override
  void send(List<int> bytes, InternetAddress address, int port) {
    if (_closed) return;
    _net.broadcast(id, bytes);
  }

  void deliver(LanDatagram datagram) {
    if (_closed) return;
    Future<void>.microtask(() {
      if (!_closed && !_controller.isClosed) _controller.add(datagram);
    });
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _controller.close();
  }
}

class _Harness {
  _Harness(this.net, this.nodeId);

  final _FakeWorldNet net;
  final String nodeId;
  int _idSeq = 0;

  late WorldChannelService service;

  WorldChannelService build({
    String name = '跑友',
    Duration requestTimeout = const Duration(milliseconds: 500),
    Duration relayDelay = const Duration(milliseconds: 1),
    Duration presenceInterval = const Duration(milliseconds: 80),
  }) {
    service = WorldChannelService(
      transportFactory: (port) async => net.node(nodeId),
      profileProvider: () async => <String, String>{'nickname': name},
      idGenerator: () => '${nodeId}_packet_${_idSeq++}',
      requestTimeout: requestTimeout,
      relayDelay: relayDelay,
      presenceInterval: presenceInterval,
      sweepInterval: const Duration(milliseconds: 120),
      membershipRefreshInterval: const Duration(seconds: 20),
    );
    return service;
  }
}

Future<void> _wait([int ms = 120]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

RunRoom _sampleRoom({
  String code = '123456',
  int joinedCount = 1,
  DateTime? now,
}) {
  final base = now ?? DateTime.now();
  return RunRoom(
    id: 'room_$code',
    code: code,
    campusId: 'gzhu',
    spotId: 'spot_1',
    spotName: '图书馆',
    startAt: base.add(const Duration(hours: 1)),
    maxMembers: 4,
    hostDeviceId: 'host',
    createdAt: base,
    expiresAt: base.add(const Duration(hours: 2)),
    joinedCount: joinedCount,
    note: '轻松跑 5 公里',
  );
}

void main() {
  test('world protocol roundtrip and validation', () {
    final invite = WorldRoomInvite(
      code: '123456',
      campusId: 'gzhu',
      campusName: '广州大学',
      spotId: 'spot_1',
      spotName: '图书馆',
      startAt: DateTime.utc(2026, 12, 22, 10),
      expiresAt: DateTime.utc(2026, 12, 22, 12),
      maxMembers: 4,
      joinedCount: 2,
      note: '轻松跑',
      hostName: '阿升',
      hostAddress: '192.168.1.8',
      hostPort: 45454,
    );
    final packet = WorldPacket(
      id: 'msg_123456',
      fromId: 'peer_123456',
      from: '阿升',
      kind: WorldPacketKind.room,
      at: DateTime.utc(2026, 12, 22, 9),
      text: invite.displayTitle,
      invite: invite,
    );
    final decoded = decodeWorldPacket(encodeWorldPacket(packet));
    expect(decoded, isNotNull);
    expect(decoded!.kind, WorldPacketKind.room);
    expect(decoded.invite?.code, '123456');
    expect(decoded.invite?.displayTitle, '轻松跑');
    expect(decoded.from, '阿升');

    final relayed = decoded.relayed();
    expect(relayed.hop, 1);
    expect(decodeWorldPacket([1, 2, 3]), isNull);
    expect(decodeWorldPacket(<int>[]), isNull);

    final chat = WorldPacket(
      id: 'msg_abcdef',
      fromId: 'peer_abcdef',
      from: '跑友',
      kind: WorldPacketKind.chat,
      at: DateTime.utc(2026, 12, 22, 9),
      text: 'hi',
    );
    expect(decodeWorldPacket(encodeWorldPacket(chat))?.text, 'hi');
    final tooLong = WorldPacket(
      id: 'msg_long01',
      fromId: 'peer_long01',
      from: '跑友',
      kind: WorldPacketKind.chat,
      at: DateTime.utc(2026, 12, 22, 9),
      text: '字' * (worldTextMaxChars + 1),
    );
    expect(() => encodeWorldPacket(tooLong), throwsFormatException);
  });

  test(
    'auto joins world channel and relays messages across 3-hop chain',
    () async {
      final net = _FakeWorldNet();
      final a = _Harness(net, 'peerAAAA').build(name: 'A');
      final b = _Harness(net, 'peerBBBB').build(name: 'B');
      final c = _Harness(net, 'peerCCCC').build(name: 'C');
      net.link('peerAAAA', 'peerBBBB');
      net.link('peerBBBB', 'peerCCCC');
      await a.start();
      await b.start();
      await c.start();
      await _wait(180);

      // A 与 C 不直接相连，但通过 B 的存在包互相发现并计入在线人数。
      expect(a.isRunning, isTrue);
      expect(c.onlineCount, 3);
      expect(c.relayedPeerCount, greaterThanOrEqualTo(1));
      expect(a.messages, isEmpty);

      final sent = a.sendChat('今晚图书馆约跑');
      expect(sent.ok, isTrue);
      await _wait(150);

      final receivedC = c.messages.where((m) => m.text == '今晚图书馆约跑').toList();
      expect(receivedC, hasLength(1));
      expect(receivedC.single.fromName, 'A');
      expect(receivedC.single.hop, greaterThanOrEqualTo(1));
      expect(receivedC.single.mine, isFalse);
      expect(a.messages.where((m) => m.text == '今晚图书馆约跑'), hasLength(1));

      final late = _Harness(net, 'peerDDDD').build(name: 'D');
      net.link('peerCCCC', 'peerDDDD');
      await late.start();
      await _wait(220);
      expect(late.messages.any((m) => m.text == '今晚图书馆约跑'), isTrue);
      expect(late.onlineCount, 4);

      expect(a.sendChat('   ').ok, isFalse);
      expect(a.sendChat('字' * (worldTextMaxChars + 1)).ok, isFalse);

      a.dispose();
      b.dispose();
      c.dispose();
      late.dispose();
    },
  );

  test('room card travels multi-hop and join requires host approval', () async {
    final net = _FakeWorldNet();
    final host = _Harness(net, 'hostAAAA').build(name: '房主');
    final relay = _Harness(net, 'relayBBB').build(name: '中继');
    final applicant = _Harness(net, 'guestCCC').build(name: '申请人');
    net.link('hostAAAA', 'relayBBB');
    net.link('relayBBB', 'guestCCC');
    await host.start();
    await relay.start();
    await applicant.start();
    await _wait(120);

    final room = _sampleRoom();
    final session = LocalRoomHostSession(
      room: room,
      campusName: '广州大学',
      requireApproval: true,
      hostSummary: const <String, String>{'nickname': '房主'},
    );
    host.attachHost(
      session,
      campusName: '广州大学',
      hostAddress: '192.168.1.20',
      hostPort: 45454,
    );
    expect(
      host
          .publishRoom(
            room: room,
            campusName: '广州大学',
            hostName: '房主',
            hostAddress: '192.168.1.20',
            hostPort: 45454,
          )
          .ok,
      isTrue,
    );
    await _wait(160);

    final inviteMessage = applicant.messages.firstWhere(
      (m) => m.isRoomInvite && m.invite!.code == room.code,
    );
    final invite = inviteMessage.invite!;
    expect(invite.campusName, '广州大学');
    expect(invite.spotName, '图书馆');
    expect(invite.note, '轻松跑 5 公里');

    const token = 'token_12345678';
    final pending = await applicant.requestJoin(invite: invite, token: token);
    expect(pending, isNotNull);
    expect(pending!.pending, isTrue);
    expect(session.pendingApplicants.map((a) => a.token), contains(token));

    expect(session.approve(token), isTrue);
    final approved = await applicant.requestJoin(invite: invite, token: token);
    expect(approved, isNotNull);
    expect(approved!.accepted, isTrue);
    expect(approved.joinedCount, 2);
    expect(approved.invite?.joinedCount, 2);
    expect(session.isMember(token), isTrue);
    expect(session.memberCount, 2);
    expect(applicant.hasMembership(room.code), isTrue);

    applicant.releaseMembership(room.code);
    await _wait(120);
    expect(session.isMember(token), isFalse);
    expect(session.memberCount, 1);

    host.dispose();
    relay.dispose();
    applicant.dispose();
  });

  test('host rejection and offline return explicit join results', () async {
    final net = _FakeWorldNet();
    final host = _Harness(
      net,
      'hostAAAA',
    ).build(name: '房主', requestTimeout: const Duration(milliseconds: 180));
    final applicant = _Harness(
      net,
      'guestCCC',
    ).build(name: '申请人', requestTimeout: const Duration(milliseconds: 180));
    net.link('hostAAAA', 'guestCCC');
    await host.start();
    await applicant.start();
    await _wait(100);
    final room = _sampleRoom(code: '654321');
    final session = LocalRoomHostSession(
      room: room,
      campusName: '广州大学',
      requireApproval: true,
    );
    host.attachHost(session, campusName: '广州大学');
    host.publishRoom(room: room, campusName: '广州大学');
    await _wait(100);
    final invite = applicant.messages
        .firstWhere((m) => m.isRoomInvite && m.invite!.code == room.code)
        .invite!;
    const token = 'token_reject_1';
    final pending = await applicant.requestJoin(invite: invite, token: token);
    expect(pending?.pending, isTrue);
    expect(session.reject(token), isTrue);
    final rejected = await applicant.requestJoin(invite: invite, token: token);
    expect(rejected?.accepted, isFalse);
    expect(rejected?.reason, 'rejected');
    expect(applicant.hasMembership(room.code), isFalse);

    host.detachHost(room.code);
    final offlineInvite = WorldRoomInvite(
      code: '999999',
      campusId: room.campusId,
      campusName: '广州大学',
      spotId: room.spotId,
      spotName: room.spotName,
      startAt: room.startAt,
      expiresAt: room.expiresAt,
      maxMembers: 4,
    );
    final offline = await applicant.requestJoin(
      invite: offlineInvite,
      token: 'token_offline_1',
    );
    expect(offline, isNull);

    host.dispose();
    applicant.dispose();
  });

  test('recordWorldJoin persists joined room and leave clears it', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final repository = LocalRoomRepository(
      preferences: prefs,
      profileSummaryProvider: () async => <String, String>{'nickname': '申请人'},
    );
    final room = _sampleRoom(code: '246810');
    final invite = WorldRoomInvite(
      code: room.code,
      campusId: room.campusId,
      campusName: '广州大学',
      spotId: room.spotId,
      spotName: room.spotName,
      startAt: room.startAt,
      expiresAt: room.expiresAt,
      maxMembers: room.maxMembers,
      joinedCount: 1,
      note: room.note,
      hostName: '房主',
      hostSummary: const <String, String>{'nickname': '房主'},
      hostAddress: '192.168.1.20',
      hostPort: 45454,
    );
    final outcome = await repository.recordWorldJoin(
      invite: invite,
      token: 'token_world_01',
      joinedCount: 2,
    );
    expect(outcome.ok, isTrue);
    expect(outcome.room?.joinedCount, 2);
    expect(outcome.room?.code, '246810');

    final session = await repository.joinedSessionFor(outcome.room!.id);
    expect(session, isNotNull);
    expect(session!.token, 'token_world_01');
    expect(session.target.hostAddress?.address, '192.168.1.20');
    expect(session.target.hostPort, 45454);
    expect(await repository.isJoinedMember(outcome.room!.id), isTrue);

    await repository.leave(outcome.room!.id);
    expect(await repository.joinedSessionFor(outcome.room!.id), isNull);
  });
}
