import 'dart:async';
import 'dart:io';

import '../domain/lan_room_protocol.dart';
import '../domain/run_room.dart';
import 'lan_transport.dart';

enum NearbyRoomSource { lan, ble }

/// 附近发现的房间（附校区名与发现方式，便于直接展示）。
class LanRoom {
  const LanRoom({
    required this.room,
    required this.campusName,
    this.source = NearbyRoomSource.lan,
  });

  final RunRoom room;
  final String campusName;
  final NearbyRoomSource source;
}

abstract interface class NearbyRoomFinder {
  Future<List<LanRoom>> find();
}

/// UDP 广播探测：从临时端口发 probe，收集同一 Wi-Fi / 热点内回的 offer。
class UdpNearbyRoomFinder implements NearbyRoomFinder {
  UdpNearbyRoomFinder({
    this.port = lanDiscoveryPort,
    this.timeout = const Duration(milliseconds: 2500),
    this.transportFactory = UdpLanTransport.bind,
    this.clock,
  });

  static final InternetAddress _broadcast = InternetAddress('255.255.255.255');

  final int port;
  final Duration timeout;
  final LanTransportFactory transportFactory;
  final DateTime Function()? clock;

  @override
  Future<List<LanRoom>> find() async {
    final transport = await transportFactory(0);
    final results = <String, LanRoom>{};
    StreamSubscription<LanDatagram>? subscription;
    try {
      transport.setBroadcastEnabled(true);
      subscription = transport.datagrams.listen((datagram) {
        final message = decodeLanMessage(datagram.bytes);
        if (message is! LanOffer) return;
        if (message.room.isExpiredAt((clock ?? DateTime.now)())) return;
        results[message.room.code] = LanRoom(
          room: message.room,
          campusName: message.campusName,
        );
      }, onError: (_) {});
      transport.send(encodeLanProbe(), _broadcast, port);
      await Future<void>.delayed(timeout);
    } finally {
      await subscription?.cancel();
      await transport.close();
    }
    final rooms = results.values.toList()
      ..sort((a, b) {
        final byStart = a.room.startAt.compareTo(b.room.startAt);
        return byStart != 0 ? byStart : a.room.code.compareTo(b.room.code);
      });
    return rooms;
  }
}
