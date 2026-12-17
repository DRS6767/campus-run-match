import 'dart:math';

import 'package:flutter/foundation.dart';

/// 6 位数字房间码（本机房间 / 附近共享房间共用）。
abstract final class RoomCode {
  static const int length = 6;

  static final RegExp _pattern = RegExp(r'^\d{6}$');

  /// 去掉空白，方便用户输入时带空格。
  static String normalize(String raw) => raw.replaceAll(RegExp(r'\s+'), '');

  static bool isValid(String raw) => _pattern.hasMatch(normalize(raw));

  static String generate([Random? random]) {
    final rng = random ?? Random.secure();
    final buffer = StringBuffer();
    for (var i = 0; i < length; i++) {
      buffer.write(rng.nextInt(10));
    }
    return buffer.toString();
  }
}

/// 约跑房间（蓝图 §4.4 schema；纯本地 + 局域网 / 蓝牙附近共享）。
@immutable
class RunRoom {
  const RunRoom({
    required this.id,
    required this.code,
    required this.campusId,
    required this.spotId,
    required this.spotName,
    required this.startAt,
    required this.maxMembers,
    required this.hostDeviceId,
    required this.createdAt,
    required this.expiresAt,
    this.distanceKm,
    this.paceText,
    this.note,
    this.joinedCount = 1,
    this.matchUntil,
    this.matchDistanceMinKm,
    this.matchDistanceMaxKm,
    this.matchPaceMinS,
    this.matchPaceMaxS,
  });

  static const int schemaVersion = 1;

  final String id;
  final String code;
  final String campusId;
  final String spotId;
  final String spotName;
  final DateTime startAt;
  final double? distanceKm;
  final String? paceText;
  final int maxMembers;
  final String? note;

  /// 本机房间是匿名设备 ID；附近发现房间固定为 `lan`（不采集真实设备 ID）。
  final String hostDeviceId;
  final DateTime createdAt;
  final DateTime expiresAt;

  /// 当前已加入人数（含房主）；普通房间默认 1，附近加入后由房主确认。
  final int joinedCount;

  /// 自动匹配池房间的出发时间范围上限；普通房间为 null。
  final DateTime? matchUntil;
  final double? matchDistanceMinKm;
  final double? matchDistanceMaxKm;

  /// 配速范围（秒 / 公里，数值越小越快）；null 表示不限。
  final int? matchPaceMinS;
  final int? matchPaceMaxS;

  /// 是否自动匹配池房间。
  bool get isPool => matchUntil != null;

  /// 到期时刻起即过期：now >= expiresAt。
  bool isExpiredAt(DateTime now) => !now.toUtc().isBefore(expiresAt.toUtc());

  RunRoom copyWith({
    String? id,
    String? code,
    String? campusId,
    String? spotId,
    String? spotName,
    DateTime? startAt,
    double? distanceKm,
    String? paceText,
    int? maxMembers,
    String? note,
    String? hostDeviceId,
    DateTime? createdAt,
    DateTime? expiresAt,
    int? joinedCount,
    DateTime? matchUntil,
    double? matchDistanceMinKm,
    double? matchDistanceMaxKm,
    int? matchPaceMinS,
    int? matchPaceMaxS,
  }) => RunRoom(
    id: id ?? this.id,
    code: code ?? this.code,
    campusId: campusId ?? this.campusId,
    spotId: spotId ?? this.spotId,
    spotName: spotName ?? this.spotName,
    startAt: startAt ?? this.startAt,
    distanceKm: distanceKm ?? this.distanceKm,
    paceText: paceText ?? this.paceText,
    maxMembers: maxMembers ?? this.maxMembers,
    note: note ?? this.note,
    hostDeviceId: hostDeviceId ?? this.hostDeviceId,
    createdAt: createdAt ?? this.createdAt,
    expiresAt: expiresAt ?? this.expiresAt,
    joinedCount: joinedCount ?? this.joinedCount,
    matchUntil: matchUntil ?? this.matchUntil,
    matchDistanceMinKm: matchDistanceMinKm ?? this.matchDistanceMinKm,
    matchDistanceMaxKm: matchDistanceMaxKm ?? this.matchDistanceMaxKm,
    matchPaceMinS: matchPaceMinS ?? this.matchPaceMinS,
    matchPaceMaxS: matchPaceMaxS ?? this.matchPaceMaxS,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'schema_version': schemaVersion,
    'id': id,
    'code': code,
    'campus_id': campusId,
    'spot_id': spotId,
    'spot_name': spotName,
    'start_at': startAt.toUtc().toIso8601String(),
    'distance_km': distanceKm,
    'pace_text': paceText,
    'max_members': maxMembers,
    'note': note,
    'host_device_id': hostDeviceId,
    'created_at': createdAt.toUtc().toIso8601String(),
    'expires_at': expiresAt.toUtc().toIso8601String(),
    if (joinedCount != 1) 'joined_count': joinedCount,
    if (matchUntil != null)
      'match_until': matchUntil!.toUtc().toIso8601String(),
    if (matchDistanceMinKm != null) 'match_distance_min_km': matchDistanceMinKm,
    if (matchDistanceMaxKm != null) 'match_distance_max_km': matchDistanceMaxKm,
    if (matchPaceMinS != null) 'match_pace_min_s': matchPaceMinS,
    if (matchPaceMaxS != null) 'match_pace_max_s': matchPaceMaxS,
  };

  factory RunRoom.fromJson(Map<String, dynamic> json) {
    final version = json['schema_version'];
    if (version is! int || version != schemaVersion) {
      throw FormatException('不支持的 schema_version: $version');
    }

    String requiredString(String key) {
      final value = json[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('run room 缺少 $key');
      }
      return value;
    }

    String? optionalString(String key) {
      final value = json[key];
      if (value == null) return null;
      if (value is! String) {
        throw FormatException('run room $key 类型不对');
      }
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    DateTime requiredTime(String key) {
      final raw = json[key];
      if (raw is! String) {
        throw FormatException('run room 缺少 $key');
      }
      try {
        return DateTime.parse(raw);
      } on FormatException {
        throw FormatException('run room $key 不是合法时间');
      }
    }

    final id = requiredString('id');
    final code = RoomCode.normalize(requiredString('code'));
    if (!RoomCode.isValid(code)) {
      throw FormatException('run room 房间码非法: $code');
    }

    final maxMembers = json['max_members'];
    if (maxMembers is! int || maxMembers < 2 || maxMembers > 20) {
      throw const FormatException('max_members 必须是 2–20 的整数');
    }

    final distance = json['distance_km'];
    double? distanceKm;
    if (distance != null) {
      if (distance is! num || !distance.isFinite || distance <= 0) {
        throw const FormatException('distance_km 非法');
      }
      distanceKm = distance.toDouble();
    }

    final createdAt = requiredTime('created_at');
    final expiresAt = requiredTime('expires_at');
    if (!expiresAt.isAfter(createdAt)) {
      throw const FormatException('expires_at 必须晚于 created_at');
    }

    final startAt = requiredTime('start_at');
    final joinedRaw = json['joined_count'];
    int joinedCount = 1;
    if (joinedRaw != null) {
      if (joinedRaw is! int || joinedRaw < 1) {
        throw const FormatException('joined_count 必须是正整数');
      }
      joinedCount = joinedRaw;
    }
    DateTime? matchUntil;
    final matchUntilRaw = json['match_until'];
    if (matchUntilRaw != null) {
      if (matchUntilRaw is! String) {
        throw const FormatException('match_until 不是合法时间');
      }
      try {
        matchUntil = DateTime.parse(matchUntilRaw);
      } on FormatException {
        throw const FormatException('match_until 不是合法时间');
      }
      if (!matchUntil.isAfter(startAt)) {
        throw const FormatException('match_until 必须晚于 start_at');
      }
    }
    double? optionalDistanceRange(String key) {
      final raw = json[key];
      if (raw == null) return null;
      if (raw is! num || !raw.isFinite || raw <= 0 || raw > 200) {
        throw FormatException('$key 非法');
      }
      return raw.toDouble();
    }

    final matchDistanceMinKm = optionalDistanceRange('match_distance_min_km');
    final matchDistanceMaxKm = optionalDistanceRange('match_distance_max_km');
    if (matchDistanceMinKm != null &&
        matchDistanceMaxKm != null &&
        matchDistanceMinKm > matchDistanceMaxKm) {
      throw const FormatException('match_distance_min_km 不能大于最大值');
    }
    int? optionalPaceRange(String key) {
      final raw = json[key];
      if (raw == null) return null;
      if (raw is! int || raw < 60 || raw > 3600) {
        throw FormatException('$key 非法');
      }
      return raw;
    }

    final matchPaceMinS = optionalPaceRange('match_pace_min_s');
    final matchPaceMaxS = optionalPaceRange('match_pace_max_s');
    if (matchPaceMinS != null &&
        matchPaceMaxS != null &&
        matchPaceMinS > matchPaceMaxS) {
      throw const FormatException('match_pace_min_s 不能大于最大值');
    }

    return RunRoom(
      id: id,
      code: code,
      campusId: requiredString('campus_id'),
      spotId: requiredString('spot_id'),
      spotName: requiredString('spot_name'),
      startAt: startAt,
      distanceKm: distanceKm,
      paceText: optionalString('pace_text'),
      maxMembers: maxMembers,
      note: optionalString('note'),
      hostDeviceId: requiredString('host_device_id'),
      createdAt: createdAt,
      expiresAt: expiresAt,
      joinedCount: joinedCount,
      matchUntil: matchUntil,
      matchDistanceMinKm: matchDistanceMinKm,
      matchDistanceMaxKm: matchDistanceMaxKm,
      matchPaceMinS: matchPaceMinS,
      matchPaceMaxS: matchPaceMaxS,
    );
  }
}