import 'dart:math';

import 'package:flutter/foundation.dart';

/// 6 位数字房间码（本地演示 / 轻云房间共用）。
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

/// 约跑房间（蓝图 §4.4 schema；v1.0 只存本机，v1.1 轻云房间存云端）。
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
    this.isCloud = false,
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

  /// 本机房间是匿名设备 ID；轻云房间固定为 `cloud`（不采集真实设备 ID）。
  final String hostDeviceId;
  final DateTime createdAt;
  final DateTime expiresAt;

  /// 是否来自轻云房间（Cloudflare Workers + D1）。
  final bool isCloud;

  /// 到期时刻起即过期：now >= expiresAt。
  bool isExpiredAt(DateTime now) => !now.toUtc().isBefore(expiresAt.toUtc());

  /// 转成轻云房间（hostDeviceId 固定占位，不上传真实设备 ID）。
  RunRoom asCloudRoom() => RunRoom(
    id: id,
    code: code,
    campusId: campusId,
    spotId: spotId,
    spotName: spotName,
    startAt: startAt,
    distanceKm: distanceKm,
    paceText: paceText,
    maxMembers: maxMembers,
    note: note,
    hostDeviceId: 'cloud',
    createdAt: createdAt,
    expiresAt: expiresAt,
    isCloud: true,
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
    if (isCloud) 'is_cloud': true,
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

    return RunRoom(
      id: id,
      code: code,
      campusId: requiredString('campus_id'),
      spotId: requiredString('spot_id'),
      spotName: requiredString('spot_name'),
      startAt: requiredTime('start_at'),
      distanceKm: distanceKm,
      paceText: optionalString('pace_text'),
      maxMembers: maxMembers,
      note: optionalString('note'),
      hostDeviceId: requiredString('host_device_id'),
      createdAt: createdAt,
      expiresAt: expiresAt,
      isCloud: json['is_cloud'] == true,
    );
  }
}
