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

/// 房间详情的「出发时间」：普通房间是具体时间；匹配池房间显示时间窗。
String formatRoomStartLabel(RunRoom room) {
  final until = room.matchUntil;
  if (until == null) return formatRoomDateTime(room.startAt);
  final start = room.startAt.toLocal();
  final end = until.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  String hm(DateTime time) => '${two(time.hour)}:${two(time.minute)}';
  if (start.year == end.year &&
      start.month == end.month &&
      start.day == end.day) {
    return '${start.year}年${start.month}月${start.day}日 '
        '${hm(start)}–${hm(end)}';
  }
  return '${formatRoomDateTime(room.startAt)} – ${formatRoomDateTime(until)}';
}

/// 匹配池距离范围（null 表示不限）。
String formatRoomDistanceRange(double? minKm, double? maxKm) {
  if (minKm == null && maxKm == null) return '不限';
  if (minKm != null && maxKm != null) {
    return '${formatRoomDistance(minKm)}–${formatRoomDistance(maxKm)} km';
  }
  if (minKm != null) return '${formatRoomDistance(minKm)} km 以上';
  return '${formatRoomDistance(maxKm!)} km 以内';
}

String _formatPaceSeconds(int seconds) {
  final minutes = seconds ~/ 60;
  final rest = (seconds % 60).toString().padLeft(2, '0');
  return "$minutes'$rest\"";
}

/// 匹配池配速范围（秒 / 公里；null 表示不限）。
String formatRoomPaceRange(int? minS, int? maxS) {
  if (minS == null && maxS == null) return '不限';
  if (minS != null && maxS != null) {
    return '${_formatPaceSeconds(minS)}–${_formatPaceSeconds(maxS)}';
  }
  if (minS != null) return '${_formatPaceSeconds(minS)} 以上';
  return '${_formatPaceSeconds(maxS!)} 以内';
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
  if (parts.isEmpty) return room.isPool ? '按匹配范围' : '未设置';
  return parts.join(' · ');
}
