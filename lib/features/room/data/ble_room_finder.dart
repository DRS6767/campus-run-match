import '../domain/ble_room_protocol.dart';
import 'ble_room_transport.dart';
import 'lan_room_finder.dart';

/// 蓝牙前台近场发现：扫描本应用广播，读取房间 offer，再按当前校区与过期时间过滤。
class BleNearbyRoomFinder implements NearbyRoomFinder {
  BleNearbyRoomFinder({
    required this.campusId,
    this.timeout = bleScanTimeout,
    BleRoomTransport Function()? transportFactory,
    DateTime Function()? clock,
  }) : _transportFactory = transportFactory ?? PlatformBleRoomTransport.new,
       _clock = clock ?? DateTime.now;

  final String campusId;
  final Duration timeout;
  final BleRoomTransport Function() _transportFactory;
  final DateTime Function() _clock;

  @override
  Future<List<LanRoom>> find() async {
    final transport = _transportFactory();
    final devices = await transport.scanOfferPayloads(timeout: timeout);
    final now = _clock();
    final results = <String, LanRoom>{};
    for (final device in devices) {
      final offer = decodeBleRoomOffer(device.payload);
      if (offer == null) continue;
      if (offer.room.campusId != campusId) continue;
      if (offer.room.isExpiredAt(now)) continue;
      results[offer.room.code] = LanRoom(
        room: offer.room,
        campusName: offer.campusName,
        source: NearbyRoomSource.ble,
        blePeripheralId: device.id,
        hostSummary: offer.hostSummary,
      );
    }
    final rooms = results.values.toList()
      ..sort((a, b) {
        final byStart = a.room.startAt.compareTo(b.room.startAt);
        return byStart != 0 ? byStart : a.room.code.compareTo(b.room.code);
      });
    return rooms;
  }
}