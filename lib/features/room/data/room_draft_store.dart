import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 上次创建房间时填写的表单内容（只在本机，用于下次预填）。
@immutable
class RoomDraft {
  const RoomDraft({
    this.spotId,
    this.maxMembers = 4,
    this.distanceKm,
    this.paceText,
    this.note,
  });

  final String? spotId;
  final int maxMembers;
  final double? distanceKm;
  final String? paceText;
  final String? note;

  Map<String, dynamic> toJson() => {
    if (spotId != null) 'spot_id': spotId,
    'max_members': maxMembers,
    if (distanceKm != null) 'distance_km': distanceKm,
    if (paceText != null) 'pace_text': paceText,
    if (note != null) 'note': note,
  };

  /// 对字段做宽松校验：非法字段丢弃，房间草稿本身仍可用。
  static RoomDraft? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final spot = raw['spot_id'];
    final max = raw['max_members'];
    final distance = raw['distance_km'];
    final pace = raw['pace_text'];
    final note = raw['note'];
    return RoomDraft(
      spotId: spot is String && spot.isNotEmpty ? spot : null,
      maxMembers: max is int && max >= 2 && max <= 20 ? max : 4,
      distanceKm: distance is num && distance.isFinite && distance > 0
          ? distance.toDouble()
          : null,
      paceText: _text(pace),
      note: _text(note),
    );
  }

  static String? _text(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

abstract interface class RoomDraftStore {
  Future<RoomDraft?> read();
  Future<void> save(RoomDraft draft);
  Future<void> clear();
}

/// SharedPreferences 实现：键名 `room_draft_v1`。
class SharedPreferencesRoomDraftStore implements RoomDraftStore {
  const SharedPreferencesRoomDraftStore();

  static const String storageKey = 'room_draft_v1';

  static Future<void> clearIn(SharedPreferences prefs) =>
      prefs.remove(storageKey);

  @override
  Future<RoomDraft?> read() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    return RoomDraft.fromJson(decoded);
  }

  @override
  Future<void> save(RoomDraft draft) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, jsonEncode(draft.toJson()));
  }

  @override
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await clearIn(prefs);
  }
}
