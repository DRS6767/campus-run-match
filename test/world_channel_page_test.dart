import 'dart:async';
import 'dart:io';

import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/room/data/lan_room_finder.dart';
import 'package:campus_run_match/features/room/data/lan_transport.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/data/world_channel_service.dart';
import 'package:campus_run_match/features/room/domain/world_channel.dart';
import 'package:campus_run_match/features/room/presentation/room_detail_page.dart';
import 'package:campus_run_match/features/room/presentation/world_channel_page.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

class _WorldRepo
    implements RoomRepository, RoomJoinedSessionAware, RoomWorldJoinStore {
  JoinedRoomSession? session;

  @override
  Future<RoomJoinOutcome> recordWorldJoin({
    required WorldRoomInvite invite,
    required String token,
    required int joinedCount,
  }) async {
    final room = invite.toRoom(joinedCount: joinedCount);
    final target = LanRoom(
      room: room,
      campusName: invite.campusName,
      source: NearbyRoomSource.world,
      hostAddress: invite.hostAddress == null
          ? null
          : InternetAddress.tryParse(invite.hostAddress!),
      hostPort: invite.hostPort,
      hostSummary: invite.hostSummary,
    );
    session = JoinedRoomSession(
      code: invite.code,
      token: token,
      target: target,
      profileSummary: const <String, String>{'nickname': '阿升'},
    );
    return RoomJoinOutcome(
      ok: true,
      room: room,
      hostSummary: invite.hostSummary,
    );
  }

  @override
  Future<JoinedRoomSession?> joinedSessionFor(String roomId) async {
    final current = session;
    if (current == null) return null;
    if (current.code == roomId || 'world_${current.code}' == roomId) {
      return current;
    }
    return null;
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
  Future<List<RunRoom>> listAll() async => const <RunRoom>[];

  @override
  Future<void> leave(String roomId) async {}

  @override
  Future<void> clear() async {}
}

class _TestTransport implements LanTransport {
  final StreamController<LanDatagram> _controller =
      StreamController<LanDatagram>.broadcast();
  final List<List<int>> sent = <List<int>>[];
  void Function(WorldPacket packet)? onSent;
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
    sent.add(List<int>.of(bytes));
    final packet = decodeWorldPacket(bytes);
    if (packet != null) onSent?.call(packet);
  }

  void deliver(List<int> bytes) {
    if (_closed || _controller.isClosed) return;
    _controller.add(
      LanDatagram(
        bytes: bytes,
        address: InternetAddress.loopbackIPv4,
        port: 45455,
      ),
    );
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _controller.close();
  }
}

final DateTime _now = DateTime.utc(2026, 12, 22, 10);

RunRoom _room() => RunRoom(
  id: 'room_123456',
  code: '123456',
  campusId: 'gzhu',
  spotId: 'library',
  spotName: '图书馆',
  startAt: _now.add(const Duration(hours: 1)),
  maxMembers: 4,
  hostDeviceId: 'host',
  createdAt: _now,
  expiresAt: _now.add(const Duration(hours: 3)),
  note: '轻松跑 5 公里',
);

WorldRoomInvite _invite({
  String code = '123456',
  bool expired = false,
  int joinedCount = 1,
}) {
  final room = _room();
  return WorldRoomInvite(
    code: code,
    campusId: room.campusId,
    campusName: '广州大学 · 大学城校区',
    spotId: room.spotId,
    spotName: room.spotName,
    startAt: room.startAt,
    expiresAt: expired
        ? _now.subtract(const Duration(minutes: 1))
        : room.expiresAt,
    maxMembers: room.maxMembers,
    joinedCount: joinedCount,
    note: room.note,
    hostName: '阿升',
  );
}

Future<WorldChannelService> _pumpPage(
  WidgetTester tester,
  _TestTransport transport, {
  RoomRepository? repository,
}) async {
  var seq = 0;
  final service = WorldChannelService(
    clock: () => _now,
    transportFactory: (port) async => transport,
    profileProvider: () async => const <String, String>{'nickname': '阿升'},
    idGenerator: () => 'self_packet_${seq++}',
    presenceInterval: const Duration(minutes: 1),
    sweepInterval: const Duration(minutes: 1),
    relayDelay: const Duration(milliseconds: 1),
    membershipRefreshInterval: const Duration(minutes: 5),
  );
  await service.start();
  await tester.pumpWidget(
    CupertinoApp(
      theme: AppTheme.light(),
      home: WorldChannelPage(
        worldChannel: service,
        repository: repository,
        clock: () => _now,
        joinPollInterval: const Duration(milliseconds: 10),
      ),
    ),
  );
  await tester.pump();
  return service;
}

void main() {
  testWidgets('world channel shows status, sends text and renders room cards', (
    tester,
  ) async {
    final transport = _TestTransport();
    final service = await _pumpPage(tester, transport);
    expect(find.byKey(const ValueKey('world-channel-status')), findsOneWidget);
    expect(find.byKey(const ValueKey('world-channel-empty')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('world-input')),
      '今晚图书馆约跑',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('world-send')));
    await tester.pump();

    expect(find.text('今晚图书馆约跑'), findsOneWidget);
    final chatPackets = transport.sent
        .map(decodeWorldPacket)
        .whereType<WorldPacket>()
        .where((p) => p.kind == WorldPacketKind.chat)
        .toList();
    expect(chatPackets, hasLength(1));
    expect(chatPackets.single.text, '今晚图书馆约跑');
    expect(chatPackets.single.from, '阿升');

    final peer = WorldPacket(
      id: 'peer_packet_room_1',
      fromId: 'peerBBBB',
      from: '隔壁跑友',
      kind: WorldPacketKind.room,
      at: _now,
      text: '轻松跑 5 公里',
      invite: _invite(),
    );
    transport.deliver(encodeWorldPacket(peer));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 5));

    expect(
      find.byKey(const ValueKey('world-room-card-123456')),
      findsOneWidget,
    );
    expect(find.text('轻松跑 5 公里'), findsWidgets);
    expect(find.text('广州大学 · 大学城校区 · 图书馆'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('world-room-card-123456')));
    await tester.pump();
    expect(find.byKey(const ValueKey('world-toast')), findsOneWidget);
    expect(find.text('当前房间仓库不支持世界频道加入'), findsOneWidget);

    service.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('expired room card is disabled and marked expired', (
    tester,
  ) async {
    final transport = _TestTransport();
    final service = await _pumpPage(tester, transport);
    final peer = WorldPacket(
      id: 'peer_packet_room_2',
      fromId: 'peerCCCC',
      from: '跑友',
      kind: WorldPacketKind.room,
      at: _now,
      text: '过期房间',
      invite: _invite(code: '654321', expired: true),
    );
    transport.deliver(encodeWorldPacket(peer));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 5));

    final card = find.byKey(const ValueKey('world-room-card-654321'));
    expect(card, findsOneWidget);
    expect(find.text('已过期'), findsOneWidget);
    await tester.tap(card);
    await tester.pump();
    expect(find.byKey(const ValueKey('world-toast')), findsNothing);

    service.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('room card join waits for host approval and opens joined room', (
    tester,
  ) async {
    final transport = _TestTransport();
    final repository = _WorldRepo();
    var joinRequests = 0;
    var ackSeq = 0;
    String? applicantToken;
    transport.onSent = (packet) {
      if (packet.kind != WorldPacketKind.join || packet.code != '123456') {
        return;
      }
      joinRequests += 1;
      applicantToken ??= packet.token;
      final accepted = joinRequests >= 2;
      final ack = WorldPacket(
        id: 'peer_packet_ack_${ackSeq++}',
        fromId: 'peerHost',
        from: '房主',
        kind: WorldPacketKind.joinAck,
        at: _now,
        toId: packet.fromId,
        code: '123456',
        token: packet.token,
        accepted: accepted,
        reason: accepted ? null : 'pending',
        joinedCount: accepted ? 2 : 1,
        maxMembers: 4,
        invite: _invite(joinedCount: accepted ? 2 : 1),
      );
      Future<void>.microtask(() => transport.deliver(encodeWorldPacket(ack)));
    };
    final service = await _pumpPage(tester, transport, repository: repository);
    transport.deliver(
      encodeWorldPacket(
        WorldPacket(
          id: 'peer_packet_room_join',
          fromId: 'peerHost',
          from: '房主',
          kind: WorldPacketKind.room,
          at: _now,
          text: '轻松跑 5 公里',
          invite: _invite(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 5));

    await tester.tap(find.byKey(const ValueKey('world-room-join-123456')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 5));
    await tester.pump();
    expect(find.byKey(const ValueKey('world-joining-banner')), findsOneWidget);
    expect(joinRequests, 1);
    expect(repository.session, isNull);

    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 5));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(joinRequests, greaterThanOrEqualTo(2));
    expect(repository.session, isNotNull);
    expect(repository.session!.token, applicantToken);
    expect(repository.session!.target.room.joinedCount, 2);
    expect(find.byType(RoomDetailPage), findsOneWidget);
    expect(find.textContaining('轻松跑 5 公里'), findsWidgets);

    service.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
