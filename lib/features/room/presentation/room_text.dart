import '../domain/run_room.dart';

/// 本地时区「2026年12月17日 20:30」。
String formatRoomDateTime(DateTime time) {
  final local = time.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}年${local.month}月${local.day}日 '
      '${two(local.hour)}:${two(local.minute)}';
}

/// 距离（可选）：3.0 km / 3.5 km。
String formatRoomDistance(double km) {
  if (km == km.roundToDouble()) return km.toStringAsFixed(1);
  final fixed = km.toStringAsFixed(2);
  return fixed
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

/// 房间详情的「距离 · 配速」一行；都没填时显示「未设置」，不编造数字。
String roomDistancePaceText(RunRoom room) {
  final parts = <String>[];
  if (room.distanceKm != null) {
    parts.add('${formatRoomDistance(room.distanceKm!)} km');
  }
  if (room.paceText != null) {
    parts.add('配速 ${room.paceText}');
  }
  return parts.isEmpty ? '未设置' : parts.join(' · ');
}
