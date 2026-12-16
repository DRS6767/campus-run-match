import 'dart:async';

import '../domain/lan_room_protocol.dart';
import '../domain/run_room.dart';
import 'lan_transport.dart';

/// 在局域网回应发现请求的共享端（只在房间详情页前台、用户手动开启时运行）。
abstract interface class LanRoomAnnouncer {
  Future<void> start();
  Future<void> stop();
}

class UdpLanRoomAnnouncer implements LanRoomAnnouncer {
  UdpLanRoomAnnouncer({
    required this.room,
    required this.campusName,
    this.port = lanDiscoveryPort,
    this.transportFactory = UdpLanTransport.bind,
    this.clock,
  });

  final RunRoom room;
  final String campusName;
  final int port;
  final LanTransportFactory transportFactory;
  final DateTime Function()? clock;

  LanTransport? _transport;
  StreamSubscription<LanDatagram>? _subscription;
  bool _running = false;

  @override
  Future<void> start() async {
    if (_running) return;
    final transport = await transportFactory(port);
    _transport = transport;
    _running = true;
    _subscription = transport.datagrams.listen((datagram) {
      if (!_running) return;
      try {
        final message = decodeLanMessage(datagram.bytes);
        if (message is! LanProbe) return;
        if (room.isExpiredAt((clock ?? DateTime.now)())) return;
        transport.send(
          encodeLanOffer(room: room, campusName: campusName),
          datagram.address,
          datagram.port,
        );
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
