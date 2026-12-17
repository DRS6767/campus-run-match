import 'run_room.dart';

/// 自动匹配池的匹配条件（范围为空表示不限）。
class RoomMatchRequest {
  const RoomMatchRequest({
    required this.campusId,
    required this.spotId,
    required this.spotName,
    required this.timeWindowMinutes,
    required this.maxMembers,
    this.distanceMinKm,
    this.distanceMaxKm,
    this.paceMinS,
    this.paceMaxS,
    this.note,
  });

  final String campusId;
  final String spotId;
  final String spotName;

  /// 从现在起多少分钟内可以出发。
  final int timeWindowMinutes;
  final int maxMembers;
  final double? distanceMinKm;
  final double? distanceMaxKm;

  /// 配速范围（秒 / 公里，数值越小越快）。
  final int? paceMinS;
  final int? paceMaxS;
  final String? note;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'campus_id': campusId,
    'spot_id': spotId,
    'spot_name': spotName,
    'time_window_minutes': timeWindowMinutes,
    'max_members': maxMembers,
    if (distanceMinKm != null) 'distance_min_km': distanceMinKm,
    if (distanceMaxKm != null) 'distance_max_km': distanceMaxKm,
    if (paceMinS != null) 'pace_min_s': paceMinS,
    if (paceMaxS != null) 'pace_max_s': paceMaxS,
    if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
  };
}

/// 匹配结果：进入已有房间（member）或新建了池房间（owner）。
class RoomMatchResult {
  const RoomMatchResult({
    required this.room,
    required this.matched,
    required this.isOwner,
    required this.token,
  });

  final RunRoom room;

  /// true 表示直接加入了别人的池房间；false 表示由本机创建了新池。
  final bool matched;
  final bool isOwner;

  /// 房主令牌（[isOwner]）或匹配成员令牌（! [isOwner]）。
  final String token;
}
