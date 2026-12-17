import 'dart:async';

import '../domain/lan_room_protocol.dart';
import 'lan_transport.dart';
import 'local_room_host.dart';

/// 在局域网回应发现 / 加入请求的共享端（房间详情页前台自动运行）。
abstract interface class LanRoomAnnouncer {
  Future<void> start();
  Future<void> stop();
}

class UdpLanRoomAnnouncer implements LanRoomAnnouncer {
  UdpLanRoomAnnouncer({
    required this.session,
    this.port = lanDiscoveryPort,
    this.transportFactory = UdpLanTransport.bind,
    this.clock,
  });

  final LocalRoomHostSession session;
  final int port;
  final LanTransportFactory transportFactory;
  final DateTime Function()? clock;

  LanTransport? _transport;
  StreamSubscription<LanDatagram>? _subscription;
  bool _running = false;

  @override
  Future<void> start() async {
    if (_running) return;
    session.startSweeping();
    final transport = await transportFactory(port);
    _transport = transport;
    _running = true;
    _subscription = transport.datagrams.listen((datagram) {
      if (!_running) return;
      try {
        final message = decodeLanMessage(datagram.bytes);
        switch (message) {
          case LanProbe():
            if (session.room.isExpiredAt((clock ?? DateTime.now)())) return;
            transport.send(
              session.offerPayload(),
              datagram.address,
              datagram.port,
            );
          case LanJoinRequest(:final token):
            final ack = session.handleJoin(token);
            transport.send(
              encodeLanJoinAck(
                code: ack.code,
                accepted: ack.accepted,
                reason: ack.reason,
                joinedCount: ack.joinedCount,
                maxMembers: ack.maxMembers,
              ),
              datagram.address,
              datagram.port,
            );
          case LanLeave(:final token):
            session.handleLeave(token);
          default:
            return;
        }
      } catch (_) {
        // 忽略单个坏包或发送失败，不影响后续请求。
      }
    });
  }

  @override
  Future<void> stop() async {
    _running = false;
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
    final transport = _transport;
    _transport = null;
    await transport?.close();
  }
}