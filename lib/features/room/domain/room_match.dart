import 'run_room.dart';

/// 快速匹配可选的出发时间窗（分钟）。
const List<int> quickMatchTimeWindows = <int>[30, 60, 120];

/// 快速匹配可选的单次距离范围（km；null 表示不限）。
const List<({double? min, double? max})> quickMatchDistanceRanges =
    <({double? min, double? max})>[
      (min: null, max: null),
      (min: 3, max: 5),
      (min: 5, max: 8),
      (min: 8, max: null),
    ];

/// 快速匹配可选的配速范围（秒 / 公里；null 表示不限）。
const List<({int? min, int? max})> quickMatchPaceRanges =
    <({int? min, int? max})>[
      (min: null, max: null),
      (min: 300, max: 390),
      (min: 390, max: 480),
      (min: 480, max: null),
    ];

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

/// 匹配结果：先加入附近兼容的本地池房间（member），没有再本机建房（owner）。
class RoomMatchResult {
  const RoomMatchResult({
    required this.room,
    required this.matched,
    required this.isOwner,
    this.token = '',
    this.pending = false,
    this.hostSummary = const <String, String>{},
  });

  final RunRoom room;

  /// true 表示直接加入了附近别人的池房间；false 表示由本机创建了新池。
  final bool matched;
  final bool isOwner;

  /// 预留字段（纯本地局域网 / 蓝牙模式不再需要云端令牌，固定为空串）。
  final String token;

  /// true 表示已向附近匹配池发出加入申请、正在等待房主审批。
  final bool pending;

  /// 房主授权展示的资料摘要（用于申请前 / 待审批时展示）。
  final Map<String, String> hostSummary;
}
