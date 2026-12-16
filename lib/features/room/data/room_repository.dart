import '../domain/run_room.dart';

/// 房间仓库接口：v1.0 用本机实现；v1.1 可直接换成云端实现。
abstract interface class RoomRepository {
  Future<RunRoom> create({
    required String campusId,
    required String spotId,
    required String spotName,
    required DateTime startAt,
    required int maxMembers,
    double? distanceKm,
    String? paceText,
    String? note,
  });

  /// 按 6 位房间码找本机保存的房间（过期与否由调用方用 [RunRoom.isExpiredAt] 判断）。
  Future<RunRoom?> findByCode(String code);

  Future<List<RunRoom>> listAll();

  /// 退出房间：删除本机保存的这条房间记录。
  Future<void> leave(String roomId);

  /// 清除本地数据：删掉房间记录与匿名设备 ID。
  Future<void> clear();
}
