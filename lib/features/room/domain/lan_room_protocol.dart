import 'dart:convert';

import 'run_room.dart';

/// 局域网房间发现协议：同一 Wi-Fi / 热点内 UDP 广播一个 probe，
/// 正在共享房间的设备单播回 offer（只带房间信息，不带设备 ID）。
const String lanAppId = 'campus_run_match';
const int lanProtocolVersion = 1;
const int lanDiscoveryPort = 45454;
const int lanMaxDatagramBytes = 2048;

sealed class LanMessage {
  const LanMessage();
}

class LanProbe extends LanMessage {
  const LanProbe();
}

class LanOffer extends LanMessage {
  const LanOffer({required this.room, required this.campusName});

  final RunRoom room;
  final String campusName;
}

List<int> encodeLanProbe() => utf8.encode(
  jsonEncode(<String, dynamic>{
    'app': lanAppId,
    'v': lanProtocolVersion,
    'type': 'probe',
  }),
);

List<int> encodeLanOffer({required RunRoom room, required String campusName}) =>
    utf8.encode(
      jsonEncode(<String, dynamic>{
        'app': lanAppId,
        'v': lanProtocolVersion,
        'type': 'offer',
        'campus_name': campusName,
        'room': <String, dynamic>{
          'code': room.code,
          'campus_id': room.campusId,
          'spot_id': room.spotId,
          'spot_name': room.spotName,
          'start_at': room.startAt.toUtc().toIso8601String(),
          'distance_km': room.distanceKm,
          'pace_text': room.paceText,
          'max_members': room.maxMembers,
          'note': room.note,
          'created_at': room.createdAt.toUtc().toIso8601String(),
          'expires_at': room.expiresAt.toUtc().toIso8601String(),
        },
      }),
    );

/// 解析收到的 UDP 数据；非法、超长、版本不符或字段缺失一律返回 null。
LanMessage? decodeLanMessage(List<int> bytes) {
  if (bytes.isEmpty || bytes.length > lanMaxDatagramBytes) return null;
  final Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(bytes));
  } catch (_) {
    return null;
  }
  if (decoded is! Map<String, dynamic>) return null;
  if (decoded['app'] != lanAppId) return null;
  final version = decoded['v'];
  if (version is! int || version != lanProtocolVersion) return null;

  final type = decoded['type'];
  if (type == 'probe') return const LanProbe();
  if (type != 'offer') return null;

  final campusNameRaw = decoded['campus_name'];
  final roomRaw = decoded['room'];
  if (campusNameRaw is! String || roomRaw is! Map<String, dynamic>) {
    return null;
  }
  final campusName = campusNameRaw.trim();
  if (campusName.isEmpty || campusName.length > 120) return null;

  String? requiredString(String key, {int maxLength = 120}) {
    final value = roomRaw[key];
    if (value is! String) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed.length > maxLength) return null;
    return trimmed;
  }

  String? optionalString(String key, {int maxLength = 300}) {
    final value = roomRaw[key];
    if (value == null) return null;
    if (value is! String) return '';
    final trimmed = value.trim();
    if (trimmed.length > maxLength) return '';
    return trimmed;
  }

  DateTime? parseTime(String key) {
    final raw = roomRaw[key];
    if (raw is! String) return null;
    try {
      return DateTime.parse(raw);
    } on FormatException {
      return null;
    }
  }

  final code = RoomCode.normalize(requiredString('code') ?? '');
  if (!RoomCode.isValid(code)) return null;
  final campusId = requiredString('campus_id');
  final spotId = requiredString('spot_id');
  final spotName = requiredString('spot_name');
  if (campusId == null || spotId == null || spotName == null) return null;

  final maxMembers = roomRaw['max_members'];
  if (maxMembers is! int || maxMembers < 2 || maxMembers > 20) return null;

  final distanceRaw = roomRaw['distance_km'];
  double? distanceKm;
  if (distanceRaw != null) {
    if (distanceRaw is! num || !distanceRaw.isFinite || distanceRaw <= 0) {
      return null;
    }
    distanceKm = distanceRaw.toDouble();
  }

  final paceText = optionalString('pace_text');
  final note = optionalString('note');
  if (paceText == '' || note == '') return null;

  final startAt = parseTime('start_at');
  final createdAt = parseTime('created_at');
  final expiresAt = parseTime('expires_at');
  if (startAt == null || createdAt == null || expiresAt == null) return null;
  if (!expiresAt.isAfter(createdAt)) return null;

  final room = RunRoom(
    id: 'lan_$code',
    code: code,
    campusId: campusId,
    spotId: spotId,
    spotName: spotName,
    startAt: startAt,
    distanceKm: distanceKm,
    paceText: paceText,
    maxMembers: maxMembers,
    note: note,
    hostDeviceId: 'lan',
    createdAt: createdAt,
    expiresAt: expiresAt,
  );
  return LanOffer(room: room, campusName: campusName);
}
