import '../domain/ble_room_protocol.dart';
import '../domain/run_room.dart';
import 'ble_room_transport.dart';

/// 蓝牙前台广播端（只在房间详情页前台、用户手动开启时运行）。
abstract interface class BleRoomAnnouncer {
  Future<void> start();
  Future<void> stop();
}

class BluetoothBleRoomAnnouncer implements BleRoomAnnouncer {
  BluetoothBleRoomAnnouncer({
    required this.room,
    required this.campusName,
    BleRoomTransport Function()? transportFactory,
  }) : _transportFactory = transportFactory ?? PlatformBleRoomTransport.new;

  final RunRoom room;
  final String campusName;
  final BleRoomTransport Function() _transportFactory;

  BleRoomTransport? _transport;

  @override
  Future<void> start() async {
    if (_transport != null) return;
    final payload = encodeBleRoomOffer(room: room, campusName: campusName);
    final transport = _transportFactory();
    _transport = transport;
    try {
      await transport.startAdvertising(payload: payload);
    } catch (_) {
      _transport = null;
      try {
        await transport.stopAdvertising();
      } catch (_) {}
      rethrow;
    }
  }

  @override
  Future<void> stop() async {
    final transport = _transport;
    _transport = null;
    if (transport == null) return;
    await transport.stopAdvertising();
  }
}
