import 'dart:convert';

import 'run_room.dart';

/// 局域网房间发现 / 加入协议：同一 Wi-Fi / 热点内 UDP 广播一个 probe，
/// 正在共享房间的设备单播回 offer（只带房间信息，不带设备 ID）；
/// 附近设备再单播 join 请求加入房间，房主回 join_ack 确认人数；leave 退出。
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

/// 附近设备请求加入（重复发送同一 token 视为心跳续期，不重复计数）。
class LanJoinRequest extends LanMessage {
  const LanJoinRequest({required this.code, required this.token});

  final String code;
  final String token;
}

/// 房主对 join / leave 的确认。
class LanJoinAck extends LanMessage {
  const LanJoinAck({
    required this.code,
    required this.accepted,
    required this.joinedCount,
    required this.maxMembers,
    this.reason,
  });

  final String code;
  final bool accepted;

  /// 拒绝原因：full / expired / not_found / invalid。
  final String? reason;
  final int joinedCount;
  final int maxMembers;
}

/// 成员主动退出房间（只释放名额，不删除房主房间）。
class LanLeave extends LanMessage {
  const LanLeave({required this.code, required this.token});

  final String code;
  final String token;
}

final RegExp _tokenPattern = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

bool isValidLanToken(String raw) => _tokenPattern.hasMatch(raw);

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
          if (room.joinedCount != 1) 'joined_count': room.joinedCount,
          if (room.matchUntil != null)
            'match_until': room.matchUntil!.toUtc().toIso8601String(),
          if (room.matchDistanceMinKm != null)
            'match_distance_min_km': room.matchDistanceMinKm,
          if (room.matchDistanceMaxKm != null)
            'match_distance_max_km': room.matchDistanceMaxKm,
          if (room.matchPaceMinS != null)
            'match_pace_min_s': room.matchPaceMinS,
          if (room.matchPaceMaxS != null)
            'match_pace_max_s': room.matchPaceMaxS,
        },
      }),
    );

List<int> encodeLanJoin({required String code, required String token}) =>
    utf8.encode(
      jsonEncode(<String, dynamic>{
        'app': lanAppId,
        'v': lanProtocolVersion,
        'type': 'join',
        'code': RoomCode.normalize(code),
        'token': token,
      }),
    );

List<int> encodeLanLeave({required String code, required String token}) =>
    utf8.encode(
      jsonEncode(<String, dynamic>{
        'app': lanAppId,
        'v': lanProtocolVersion,
        'type': 'leave',
        'code': RoomCode.normalize(code),
        'token': token,
      }),
    );

List<int> encodeLanJoinAck({
  required String code,
  required bool accepted,
  required int joinedCount,
  required int maxMembers,
  String? reason,
}) => utf8.encode(
  jsonEncode(<String, dynamic>{
    'app': lanAppId,
    'v': lanProtocolVersion,
    'type': 'join_ack',
    'code': RoomCode.normalize(code),
    'ok': accepted,
    'reason': ?reason,
    'joined_count': joinedCount,
    'max_members': maxMembers,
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
  if (type == 'join') {
    final code = decoded['code'];
    final token = decoded['token'];
    if (code is! String || token is! String) return null;
    final normalized = RoomCode.normalize(code);
    if (!RoomCode.isValid(normalized) || !isValidLanToken(token)) return null;
    return LanJoinRequest(code: normalized, token: token);
  }
  if (type == 'leave') {
    final code = decoded['code'];
    final token = decoded['token'];
    if (code is! String || token is! String) return null;
    final normalized = RoomCode.normalize(code);
    if (!RoomCode.isValid(normalized) || !isValidLanToken(token)) return null;
    return LanLeave(code: normalized, token: token);
  }
  if (type == 'join_ack') {
    final code = decoded['code'];
    final ok = decoded['ok'];
    final joinedCount = decoded['joined_count'];
    final maxMembers = decoded['max_members'];
    final reason = decoded['reason'];
    if (code is! String ||
        ok is! bool ||
        joinedCount is! int ||
        joinedCount < 1 ||
        maxMembers is! int ||
        maxMembers < 2 ||
        maxMembers > 20) {
      return null;
    }
    final normalized = RoomCode.normalize(code);
    if (!RoomCode.isValid(normalized)) return null;
    String? reasonText;
    if (reason != null) {
      if (reason is! String ||
          !const {'full', 'expired', 'not_found', 'invalid'}.contains(reason)) {
        return null;
      }
      reasonText = reason;
    }
    return LanJoinAck(
      code: normalized,
      accepted: ok,
      reason: reasonText,
      joinedCount: joinedCount,
      maxMembers: maxMembers,
    );
  }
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

  DateTime? parseDate(Object? raw) {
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

  final startAt = parseDate(roomRaw['start_at']);
  final createdAt = parseDate(roomRaw['created_at']);
  final expiresAt = parseDate(roomRaw['expires_at']);
  if (startAt == null || createdAt == null || expiresAt == null) return null;
  if (!expiresAt.isAfter(createdAt)) return null;

  final joinedRaw = roomRaw['joined_count'];
  int joinedCount = 1;
  if (joinedRaw != null) {
    if (joinedRaw is! int || joinedRaw < 1) return null;
    joinedCount = joinedRaw;
  }

  DateTime? matchUntil;
  final matchUntilRaw = roomRaw['match_until'];
  if (matchUntilRaw != null) {
    matchUntil = parseDate(matchUntilRaw);
    if (matchUntil == null || !matchUntil.isAfter(startAt)) return null;
  }

  double? distanceRange(Object? raw) {
    if (raw == null) return null;
    if (raw is! num || !raw.isFinite || raw <= 0 || raw > 200) return null;
    return raw.toDouble();
  }

  final hasMinDist = roomRaw.containsKey('match_distance_min_km');
  final hasMaxDist = roomRaw.containsKey('match_distance_max_km');
  final matchDistanceMinKm = distanceRange(roomRaw['match_distance_min_km']);
  final matchDistanceMaxKm = distanceRange(roomRaw['match_distance_max_km']);
  if ((hasMinDist && roomRaw['match_distance_min_km'] != null &&
          matchDistanceMinKm == null) ||
      (hasMaxDist && roomRaw['match_distance_max_km'] != null &&
          matchDistanceMaxKm == null)) {
    return null;
  }
  if (matchDistanceMinKm != null &&
      matchDistanceMaxKm != null &&
      matchDistanceMinKm > matchDistanceMaxKm) {
    return null;
  }

  int? paceRange(Object? raw) {
    if (raw == null) return null;
    if (raw is! int || raw < 60 || raw > 3600) return null;
    return raw;
  }

  final paceMinHas = roomRaw.containsKey('match_pace_min_s');
  final paceMaxHas = roomRaw.containsKey('match_pace_max_s');
  final matchPaceMinS = paceRange(roomRaw['match_pace_min_s']);
  final matchPaceMaxS = paceRange(roomRaw['match_pace_max_s']);
  if ((paceMinHas && roomRaw['match_pace_min_s'] != null &&
          matchPaceMinS == null) ||
      (paceMaxHas && roomRaw['match_pace_max_s'] != null &&
          matchPaceMaxS == null)) {
    return null;
  }
  if (matchPaceMinS != null &&
      matchPaceMaxS != null &&
      matchPaceMinS > matchPaceMaxS) {
    return null;
  }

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
    joinedCount: joinedCount,
    matchUntil: matchUntil,
    matchDistanceMinKm: matchDistanceMinKm,
    matchDistanceMaxKm: matchDistanceMaxKm,
    matchPaceMinS: matchPaceMinS,
    matchPaceMaxS: matchPaceMaxS,
  );
  return LanOffer(room: room, campusName: campusName);
}