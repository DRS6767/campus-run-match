import 'dart:convert';

import 'room_chat.dart';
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
  const LanOffer({
    required this.room,
    required this.campusName,
    this.hostSummary = const <String, String>{},
    this.hostAddress,
    this.hostPort,
  });

  final RunRoom room;
  final String campusName;

  /// 可选：二维码 / 分享直连用的房主局域网 IPv4 与 UDP 端口（不含设备 ID）。
  final String? hostAddress;
  final int? hostPort;

  /// 房主授权展示的资料摘要（只含房主选择「展示」的字段）。
  final Map<String, String> hostSummary;
}

/// 附近设备请求加入（重复发送同一 token 视为心跳续期 / 轮询审批结果）。
class LanJoinRequest extends LanMessage {
  const LanJoinRequest({
    required this.code,
    required this.token,
    this.profile = const <String, String>{},
    this.chat = const <String>[],
  });

  final String code;
  final String token;

  /// 申请人授权展示的资料摘要（只含选择「展示」的字段）。
  final Map<String, String> profile;

  /// 蓝牙通道下随 join 轮询携带的聊天分片（base64 编码的聊天帧）。
  final List<String> chat;
}

/// 房主对 join / leave 的确认。
class LanJoinAck extends LanMessage {
  const LanJoinAck({
    required this.code,
    required this.accepted,
    required this.joinedCount,
    required this.maxMembers,
    this.reason,
    this.chat = const <String>[],
  });

  final String code;
  final bool accepted;

  /// 原因：pending / rejected / full / expired / not_found / invalid。
  final String? reason;
  final int joinedCount;
  final int maxMembers;

  /// 蓝牙通道下房主回传的聊天分片（base64 编码的聊天帧）。
  final List<String> chat;
}

/// 聊天分片（局域网 UDP 直连）。
class LanChatFrame extends LanMessage {
  const LanChatFrame(this.frame);

  final ChatFrame frame;
}

/// 成员通知房主自己的聊天监听端点（局域网 UDP 直连）。
class LanChatRegister extends LanMessage {
  const LanChatRegister({required this.code, required this.token});

  final String code;
  final String token;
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

List<int> encodeLanOffer({
  required RunRoom room,
  required String campusName,
  Map<String, String>? summary,
  String? hostAddress,
  int? hostPort,
}) =>
    utf8.encode(
      jsonEncode(<String, dynamic>{
        'app': lanAppId,
        'v': lanProtocolVersion,
        'type': 'offer',
        'campus_name': campusName,
        if (hostAddress != null && hostAddress.trim().isNotEmpty) 'host': hostAddress.trim(),
        if (hostPort != null && hostPort > 0 && hostPort <= 65535) 'port': hostPort,
        if (summary != null && summary.isNotEmpty) 'host_summary': summary,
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

List<int> encodeLanJoin({
  required String code,
  required String token,
  Map<String, String>? profile,
  List<String>? chat,
}) => utf8.encode(
  jsonEncode(<String, dynamic>{
    'app': lanAppId,
    'v': lanProtocolVersion,
    'type': 'join',
    'code': RoomCode.normalize(code),
    'token': token,
    if (profile != null && profile.isNotEmpty) 'profile': profile,
    if (chat != null && chat.isNotEmpty) 'chat': chat,
  }),
);

List<int> encodeLanChatRegister({
  required String code,
  required String token,
}) => utf8.encode(
  jsonEncode(<String, dynamic>{
    'app': lanAppId,
    'v': lanProtocolVersion,
    'type': 'chat_register',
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
  List<String>? chat,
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
    if (chat != null && chat.isNotEmpty) 'chat': chat,
  }),
);

const Set<String> _summaryKeys = <String>{
  'username',
  'university',
  'college',
  'major',
  'class_name',
  'nickname',
  'qq',
  'wechat',
};

Map<String, String> _decodeSummary(Object? raw) {
  if (raw is! Map<String, dynamic>) return const <String, String>{};
  final result = <String, String>{};
  for (final entry in raw.entries) {
    if (!_summaryKeys.contains(entry.key)) continue;
    final value = entry.value;
    if (value is! String) continue;
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed.length > 60) continue;
    result[entry.key] = trimmed;
  }
  return result;
}

List<String> _decodeBase64List(Object? raw) {
  if (raw is! List) return const <String>[];
  final result = <String>[];
  for (final item in raw) {
    if (item is! String || item.isEmpty || item.length > 1200) continue;
    result.add(item);
    if (result.length >= 6) break;
  }
  return result;
}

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
  if (type == 'chat') {
    final frame = decodeChatFrame(bytes);
    return frame == null ? null : LanChatFrame(frame);
  }
  if (type == 'chat_register') {
    final code = decoded['code'];
    final token = decoded['token'];
    if (code is! String || token is! String) return null;
    final normalized = RoomCode.normalize(code);
    if (!RoomCode.isValid(normalized) || !isValidLanToken(token)) return null;
    return LanChatRegister(code: normalized, token: token);
  }
  if (type == 'join') {
    final code = decoded['code'];
    final token = decoded['token'];
    if (code is! String || token is! String) return null;
    final normalized = RoomCode.normalize(code);
    if (!RoomCode.isValid(normalized) || !isValidLanToken(token)) return null;
    return LanJoinRequest(
      code: normalized,
      token: token,
      profile: _decodeSummary(decoded['profile']),
      chat: _decodeBase64List(decoded['chat']),
    );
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
          !const {
            'pending',
            'rejected',
            'full',
            'expired',
            'not_found',
            'invalid',
          }.contains(reason)) {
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
      chat: _decodeBase64List(decoded['chat']),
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
  final hostRaw = decoded['host'];
  final portRaw = decoded['port'];
  String? hostAddress;
  if (hostRaw is String && hostRaw.trim().isNotEmpty && hostRaw.trim().length <= 45) {
    hostAddress = hostRaw.trim();
  }
  int? hostPort;
  if (hostAddress != null && portRaw is int && portRaw > 0 && portRaw <= 65535) {
    hostPort = portRaw;
  }
  return LanOffer(
    room: room,
    campusName: campusName,
    hostSummary: _decodeSummary(decoded['host_summary']),
    hostAddress: hostAddress,
    hostPort: hostPort,
  );
}