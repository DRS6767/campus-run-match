import 'lan_room_finder.dart';

/// 同时搜索局域网（UDP）与蓝牙（BLE）附近房间，任意一路成功即可展示结果。
class CompositeNearbyRoomFinder implements NearbyRoomFinder {
  CompositeNearbyRoomFinder({required this.lan, required this.ble});

  final NearbyRoomFinder lan;
  final NearbyRoomFinder ble;

  Future<List<LanRoom>?> _safeFind(NearbyRoomFinder finder) async {
    try {
      return await finder.find();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<LanRoom>> find() async {
    final results = await Future.wait([_safeFind(lan), _safeFind(ble)]);
    if (results.every((list) => list == null)) {
      throw StateError('局域网与蓝牙搜索均失败');
    }
    final merged = <String, LanRoom>{};
    for (final list in results) {
      if (list == null) continue;
      for (final item in list) {
        merged.putIfAbsent(item.room.code, () => item);
      }
    }
    return merged.values.toList()..sort((a, b) {
      final byStart = a.room.startAt.compareTo(b.room.startAt);
      return byStart != 0 ? byStart : a.room.code.compareTo(b.room.code);
    });
  }
}
