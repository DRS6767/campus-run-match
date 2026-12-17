import 'run_room.dart';

/// 当前校区未过期的本地房间，按出发时间从早到晚排序。
List<RunRoom> activeRoomsForCampus({
  required List<RunRoom> rooms,
  required String campusId,
  required DateTime now,
}) {
  return rooms
      .where((room) => room.campusId == campusId && !room.isExpiredAt(now))
      .toList()
    ..sort((a, b) {
      final byStart = a.startAt.compareTo(b.startAt);
      return byStart != 0 ? byStart : a.createdAt.compareTo(b.createdAt);
    });
}
