import 'dart:async';
import 'dart:io';

import '../domain/lan_room_protocol.dart';
import '../domain/run_room.dart';
import 'lan_transport.dart';

enum NearbyRoomSource { lan, mdns, ble, world }

/// 附近发现的房间（附校区名、发现方式与回连端点，便于一键加入）。
class LanRoom {
  const LanRoom({
    required this.room,
    required this.campusName,
    this.source = NearbyRoomSource.lan,
    this.hostAddress,
    this.hostPort,
    this.blePeripheralId,
    this.hostSummary = const <String, String>{},
  });

  final RunRoom room;
  final String campusName;
  final NearbyRoomSource source;

  /// 房主授权展示的资料摘要（只含房主选择「展示」的字段）。
  final Map<String, String> hostSummary;

  /// 局域网房主地址与端口（join / leave 单播用）。
  final InternetAddress? hostAddress;
  final int? hostPort;

  /// 蓝牙房主的广播标识（加入时重新扫描匹配后写入 join 特征）。
  final String? blePeripheralId;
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
          source: NearbyRoomSource.lan,
          hostAddress: datagram.address,
          hostPort: datagram.port,
          hostSummary: message.hostSummary,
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
