import 'lan_room_finder.dart';

/// 同时搜索局域网（UDP）、mDNS 与蓝牙（BLE）附近房间；
/// 任一路成功即可展示结果，同一房间多通道只保留一个，并优先可直连的通道（UDP > mDNS > BLE）。
class CompositeNearbyRoomFinder implements NearbyRoomFinder {
  CompositeNearbyRoomFinder({
    required this.lan,
    required this.ble,
    this.mdns,
  });

  final NearbyRoomFinder lan;
  final NearbyRoomFinder ble;
  final NearbyRoomFinder? mdns;

  static int _rank(LanRoom room) {
    if (room.source == NearbyRoomSource.lan &&
        room.hostAddress != null &&
        room.hostPort != null) {
      return 0;
    }
    if (room.source == NearbyRoomSource.mdns &&
        room.hostAddress != null &&
        room.hostPort != null) {
      return 1;
    }
    return 2;
  }

  Future<List<LanRoom>?> _safeFind(NearbyRoomFinder finder) async {
    try {
      return await finder.find();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<LanRoom>> find() async {
    final results = await Future.wait([
      _safeFind(lan),
      if (mdns != null) _safeFind(mdns!),
      _safeFind(ble),
    ]);
    if (results.every((list) => list == null)) {
      throw StateError('局域网、mDNS 与蓝牙搜索均失败');
    }
    final merged = <String, LanRoom>{};
    for (final list in results) {
      if (list == null) continue;
      for (final item in list) {
        final existing = merged[item.room.code];
        if (existing == null || _rank(item) < _rank(existing)) {
          merged[item.room.code] = item;
        }
      }
    }
    return merged.values.toList()..sort((a, b) {
      final byStart = a.room.startAt.compareTo(b.room.startAt);
      return byStart != 0 ? byStart : a.room.code.compareTo(b.room.code);
    });
  }
}
