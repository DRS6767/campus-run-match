import 'package:flutter/foundation.dart';

/// 本机记住的「已确认校区」（shared_preferences 键：`selected_campus_v1`）。
@immutable
class CampusSelection {
  const CampusSelection({
    required this.campusId,
    required this.confirmedAt,
    this.manual = true,
  });

  final String campusId;
  final DateTime confirmedAt;

  /// 只记录来自用户点按的确认；matcher 永不写入。
  final bool manual;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'campusId': campusId,
    'confirmedAt': confirmedAt.toUtc().toIso8601String(),
    'manual': manual,
  };

  /// 数据不合法时返回 null（当没有确认过处理，不崩）。
  static CampusSelection? fromJson(Map<String, dynamic> json) {
    final campusId = json['campusId'];
    final confirmedAtRaw = json['confirmedAt'];
    if (campusId is! String || campusId.isEmpty) return null;
    if (confirmedAtRaw is! String) return null;
    final confirmedAt = DateTime.tryParse(confirmedAtRaw);
    if (confirmedAt == null) return null;
    final manual = json['manual'];
    return CampusSelection(
      campusId: campusId,
      confirmedAt: confirmedAt,
      manual: manual is bool ? manual : true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CampusSelection &&
      other.campusId == campusId &&
      other.confirmedAt == confirmedAt &&
      other.manual == manual;

  @override
  int get hashCode => Object.hash(campusId, confirmedAt, manual);
}