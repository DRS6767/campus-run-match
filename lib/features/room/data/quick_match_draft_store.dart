import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/room_match.dart';

/// 上次快速匹配选择的偏好（只在本机，用于下次预填）。
@immutable
class QuickMatchDraft {
  const QuickMatchDraft({
    this.spotId,
    this.timeWindowMinutes = 60,
    this.maxMembers = 4,
    this.distanceMinKm,
    this.distanceMaxKm,
    this.paceMinS,
    this.paceMaxS,
  });

  final String? spotId;
  final int timeWindowMinutes;
  final int maxMembers;
  final double? distanceMinKm;
  final double? distanceMaxKm;
  final int? paceMinS;
  final int? paceMaxS;

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (spotId != null) 'spot_id': spotId,
    'time_window_minutes': timeWindowMinutes,
    'max_members': maxMembers,
    if (distanceMinKm != null) 'distance_min_km': distanceMinKm,
    if (distanceMaxKm != null) 'distance_max_km': distanceMaxKm,
    if (paceMinS != null) 'pace_min_s': paceMinS,
    if (paceMaxS != null) 'pace_max_s': paceMaxS,
  };

  /// 宽松校验：非法字段回退默认值，范围必须命中预设选项，否则按不限处理。
  static QuickMatchDraft? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final spot = raw['spot_id'];
    final timeRaw = raw['time_window_minutes'];
    final maxRaw = raw['max_members'];
    final time = timeRaw is int && quickMatchTimeWindows.contains(timeRaw)
        ? timeRaw
        : 60;
    final max = maxRaw is int && maxRaw >= 2 && maxRaw <= 20 ? maxRaw : 4;

    final dMinRaw = raw['distance_min_km'];
    final dMaxRaw = raw['distance_max_km'];
    final dMin = dMinRaw is num && dMinRaw.isFinite ? dMinRaw.toDouble() : null;
    final dMax = dMaxRaw is num && dMaxRaw.isFinite ? dMaxRaw.toDouble() : null;
    final distance = quickMatchDistanceRanges.firstWhere(
      (range) => range.min == dMin && range.max == dMax,
      orElse: () => quickMatchDistanceRanges.first,
    );

    final pMinRaw = raw['pace_min_s'];
    final pMaxRaw = raw['pace_max_s'];
    final pace = quickMatchPaceRanges.firstWhere(
      (range) => range.min == pMinRaw && range.max == pMaxRaw,
      orElse: () => quickMatchPaceRanges.first,
    );

    return QuickMatchDraft(
      spotId: spot is String && spot.trim().isNotEmpty ? spot.trim() : null,
      timeWindowMinutes: time,
      maxMembers: max,
      distanceMinKm: distance.min,
      distanceMaxKm: distance.max,
      paceMinS: pace.min,
      paceMaxS: pace.max,
    );
  }
}

abstract interface class QuickMatchDraftStore {
  Future<QuickMatchDraft?> read();
  Future<void> save(QuickMatchDraft draft);
  Future<void> clear();
}

/// SharedPreferences 实现：键名 `quick_match_draft_v1`。
class SharedPreferencesQuickMatchDraftStore implements QuickMatchDraftStore {
  const SharedPreferencesQuickMatchDraftStore();

  static const String storageKey = 'quick_match_draft_v1';

  static Future<void> clearIn(SharedPreferences prefs) =>
      prefs.remove(storageKey);

  @override
  Future<QuickMatchDraft?> read() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    return QuickMatchDraft.fromJson(decoded);
  }

  @override
  Future<void> save(QuickMatchDraft draft) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, jsonEncode(draft.toJson()));
  }

  @override
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await clearIn(prefs);
  }
}
