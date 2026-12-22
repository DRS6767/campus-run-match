import 'dart:convert';
import 'dart:typed_data';

import 'run_room.dart';

/// 世界频道（本地多跳广播）协议：
/// 同一局域网的设备启动 App 即自动加入，通过 UDP 广播 + 中继转发互通；
/// 每台设备既收发消息，也在跳数允许时替其它设备转发，形成多跳自组网。
const String worldChannelAppId = 'campus_run_match';
const int worldChannelProtocolVersion = 1;
const int worldChannelPort = 45455;

/// 最多中继 3 次（跳数 0 直达，1/2/3 表示经过几台设备转发）。
const int worldMaxRelays = 3;
const int worldPacketMaxBytes = 1400;
const int worldTextMaxChars = 240;
const int worldHistoryLimit = 80;
const int worldSyncPacketLimit = 36;
const Duration worldHistoryTtl = Duration(minutes: 20);
const Duration worldPresenceTtl = Duration(seconds: 9);

final RegExp _idPattern = RegExp(r'^[A-Za-z0-9_-]{6,64}$');
final RegExp _codePattern = RegExp(r'^\d{6}$');

bool isValidWorldId(String raw) => _idPattern.hasMatch(raw);

enum WorldPacketKind {
  presence('presence'),
  chat('chat'),
  room('room'),
  join('join'),
  joinAck('join_ack'),
  leave('leave');

  const WorldPacketKind(this.wire);
  final String wire;

  static WorldPacketKind? fromWire(Object? value) {
    for (final kind in values) {
      if (kind.wire == value) return kind;
    }
    return null;
  }
}

/// 世界频道里发布的房间卡片摘要（可跨设备中继，点按即向房主申请加入）。
class WorldRoomInvite {
  const WorldRoomInvite({
    required this.code,
    required this.campusId,
    required this.campusName,
    required this.spotId,
    required this.spotName,
    required this.startAt,
    required this.expiresAt,
    required this.maxMembers,
    this.joinedCount = 1,
    this.note,
    this.paceText,
    this.distanceKm,
    this.hostName,
    this.hostSummary = const <String, String>{},
    this.hostAddress,
    this.hostPort,
  });

  final String code;
  final String campusId;
  final String campusName;
  final String spotId;
  final String spotName;
  final DateTime startAt;
  final DateTime expiresAt;
  final int maxMembers;
  final int joinedCount;
  final String? note;
  final String? paceText;
  final double? distanceKm;
  final String? hostName;
  final Map<String, String> hostSummary;

  /// 房主在同一局域网时的直连端点（仅用于加入后的房间聊天 / 心跳）。
  final String? hostAddress;
  final int? hostPort;

  bool isExpiredAt(DateTime now) => !now.toUtc().isBefore(expiresAt.toUtc());

  String get displayTitle {
    final trimmed = note?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return '$spotName约跑';
  }

  RunRoom toRoom({int? joinedCount, String? hostDeviceId}) {
    final count = (joinedCount ?? this.joinedCount).clamp(1, maxMembers);
    final created = startAt.subtract(const Duration(minutes: 1));
    return RunRoom(
      id: 'world_$code',
      code: code,
      campusId: campusId,
      spotId: spotId,
      spotName: spotName,
      startAt: startAt.toUtc(),
      distanceKm: distanceKm,
      paceText: paceText,
      maxMembers: maxMembers,
      note: note,
      hostDeviceId: hostDeviceId ?? 'lan',
      createdAt: created.toUtc(),
      expiresAt: expiresAt.toUtc(),
      joinedCount: count,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'code': code,
    'campus_id': campusId,
    'campus_name': campusName,
    'spot_id': spotId,
    'spot_name': spotName,
    'start_at': startAt.toUtc().toIso8601String(),
    'expires_at': expiresAt.toUtc().toIso8601String(),
    'max_members': maxMembers,
    'joined_count': joinedCount,
    if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
    if (paceText != null && paceText!.trim().isNotEmpty)
      'pace': paceText!.trim(),
    if (distanceKm != null && distanceKm!.isFinite && distanceKm! > 0)
      'distance_km': distanceKm,
    if (hostName != null && hostName!.trim().isNotEmpty)
      'host_name': hostName!.trim(),
    if (hostSummary.isNotEmpty) 'host_summary': hostSummary,
    if (hostAddress != null && hostAddress!.trim().isNotEmpty)
      'host_address': hostAddress!.trim(),
    if (hostPort != null && hostPort! > 0) 'host_port': hostPort,
  };

  static WorldRoomInvite? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    String? str(String key) {
      final value = raw[key];
      if (value is! String) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    final code = str('code');
    final campusId = str('campus_id');
    final campusName = str('campus_name');
    final spotId = str('spot_id');
    final spotName = str('spot_name');
    final startRaw = str('start_at');
    final expiresRaw = str('expires_at');
    if (code == null || !_codePattern.hasMatch(code)) return null;
    if (campusId == null ||
        campusName == null ||
        spotId == null ||
        spotName == null ||
        startRaw == null ||
        expiresRaw == null) {
      return null;
    }
    final startAt = DateTime.tryParse(startRaw);
    final expiresAt = DateTime.tryParse(expiresRaw);
    if (startAt == null || expiresAt == null) return null;
    final maxRaw = raw['max_members'];
    final joinedRaw = raw['joined_count'];
    if (maxRaw is! int || maxRaw < 2 || maxRaw > 20) return null;
    final joined = joinedRaw is int ? joinedRaw.clamp(1, maxRaw) : 1;
    final distanceRaw = raw['distance_km'];
    final distance =
        distanceRaw is num && distanceRaw.isFinite && distanceRaw > 0
        ? distanceRaw.toDouble()
        : null;
    final summary = <String, String>{};
    final summaryRaw = raw['host_summary'];
    if (summaryRaw is Map<String, dynamic>) {
      summaryRaw.forEach((key, value) {
        if (value is String && value.trim().isNotEmpty) {
          summary[key] = value.trim();
        }
      });
    }
    final portRaw = raw['host_port'];
    return WorldRoomInvite(
      code: code,
      campusId: campusId,
      campusName: campusName,
      spotId: spotId,
      spotName: spotName,
      startAt: startAt.toUtc(),
      expiresAt: expiresAt.toUtc(),
      maxMembers: maxRaw,
      joinedCount: joined,
      note: str('note'),
      paceText: str('pace'),
      distanceKm: distance,
      hostName: str('host_name'),
      hostSummary: Map<String, String>.unmodifiable(summary),
      hostAddress: str('host_address'),
      hostPort: portRaw is int && portRaw > 0 && portRaw <= 65535
          ? portRaw
          : null,
    );
  }
}

/// 世界频道广播包：消息、房间卡片、在线心跳、加入申请 / 审批 / 离开共用。
class WorldPacket {
  const WorldPacket({
    required this.id,
    required this.fromId,
    required this.from,
    required this.kind,
    required this.at,
    this.hop = 0,
    this.text = '',
    this.toId,
    this.invite,
    this.code,
    this.token,
    this.profile = const <String, String>{},
    this.accepted,
    this.reason,
    this.joinedCount,
    this.maxMembers,
  });

  final String id;
  final String fromId;
  final String from;
  final WorldPacketKind kind;
  final DateTime at;
  final int hop;

  /// 聊天正文（chat）。
  final String text;

  /// 定向接收方设备 ID（joinAck 发给申请人；其它设备只中继不消费）。
  final String? toId;

  /// 房间卡片 / 审批回执携带的房间摘要。
  final WorldRoomInvite? invite;

  /// 加入申请 / 回执 / 离开对应的房间码与成员 token。
  final String? code;
  final String? token;
  final Map<String, String> profile;

  /// joinAck 结果。
  final bool? accepted;
  final String? reason;
  final int? joinedCount;
  final int? maxMembers;

  bool get isTargeted => toId != null;

  WorldPacket relayed() => withHop(hop + 1);

  WorldPacket withHop(int nextHop) => WorldPacket(
    id: id,
    fromId: fromId,
    from: from,
    kind: kind,
    at: at,
    hop: nextHop,
    text: text,
    toId: toId,
    invite: invite,
    code: code,
    token: token,
    profile: profile,
    accepted: accepted,
    reason: reason,
    joinedCount: joinedCount,
    maxMembers: maxMembers,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'app': worldChannelAppId,
    'v': worldChannelProtocolVersion,
    't': 'world',
    'k': kind.wire,
    'id': id,
    'fid': fromId,
    'f': from,
    'at': at.toUtc().toIso8601String(),
    'h': hop,
    if (text.isNotEmpty) 'x': text,
    if (toId != null) 'to': toId,
    if (invite != null) 'r': invite!.toJson(),
    if (code != null) 'c': code,
    if (token != null) 'tk': token,
    if (profile.isNotEmpty) 'p': profile,
    if (accepted != null) 'ok': accepted,
    if (reason != null) 'rs': reason,
    if (joinedCount != null) 'jc': joinedCount,
    if (maxMembers != null) 'mc': maxMembers,
  };

  static WorldPacket? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    if (raw['app'] != worldChannelAppId ||
        raw['v'] != worldChannelProtocolVersion ||
        raw['t'] != 'world') {
      return null;
    }
    final kind = WorldPacketKind.fromWire(raw['k']);
    if (kind == null) return null;
    final id = raw['id'];
    final fromId = raw['fid'];
    final from = raw['f'];
    final atRaw = raw['at'];
    final hopRaw = raw['h'];
    if (id is! String || !isValidWorldId(id)) return null;
    if (fromId is! String || !isValidWorldId(fromId)) return null;
    if (from is! String || from.trim().isEmpty) return null;
    if (atRaw is! String) return null;
    final at = DateTime.tryParse(atRaw);
    if (at == null) return null;
    if (hopRaw is! int || hopRaw < 0 || hopRaw > worldMaxRelays) return null;
    final textRaw = raw['x'];
    final text = textRaw is String ? textRaw.trim() : '';
    if (text.runes.length > worldTextMaxChars) return null;
    final toRaw = raw['to'];
    final toId = toRaw is String && isValidWorldId(toRaw) ? toRaw : null;
    final codeRaw = raw['c'];
    final code = codeRaw is String && _codePattern.hasMatch(codeRaw)
        ? codeRaw
        : null;
    final tokenRaw = raw['tk'];
    final token = tokenRaw is String && isValidLanTokenLike(tokenRaw)
        ? tokenRaw
        : null;
    final profile = <String, String>{};
    final profileRaw = raw['p'];
    if (profileRaw is Map<String, dynamic>) {
      profileRaw.forEach((key, value) {
        if (value is String && value.trim().isNotEmpty) {
          profile[key] = value.trim();
        }
      });
    }
    final acceptedRaw = raw['ok'];
    final reasonRaw = raw['rs'];
    final joinedRaw = raw['jc'];
    final maxRaw = raw['mc'];
    final invite = raw['r'] == null ? null : WorldRoomInvite.fromJson(raw['r']);
    if ((kind == WorldPacketKind.chat || kind == WorldPacketKind.room) &&
            text.isEmpty ||
        kind == WorldPacketKind.room && invite == null) {
      return null;
    }
    if ((kind == WorldPacketKind.join ||
            kind == WorldPacketKind.joinAck ||
            kind == WorldPacketKind.leave) &&
        code == null) {
      return null;
    }
    if ((kind == WorldPacketKind.join || kind == WorldPacketKind.leave) &&
        token == null) {
      return null;
    }
    if (kind == WorldPacketKind.joinAck &&
        (acceptedRaw is! bool || toId == null || token == null)) {
      return null;
    }
    return WorldPacket(
      id: id,
      fromId: fromId,
      from: from.trim(),
      kind: kind,
      at: at.toUtc(),
      hop: hopRaw,
      text: text,
      toId: toId,
      invite: invite,
      code: code,
      token: token,
      profile: Map<String, String>.unmodifiable(profile),
      accepted: acceptedRaw is bool ? acceptedRaw : null,
      reason: reasonRaw is String && reasonRaw.trim().isNotEmpty
          ? reasonRaw.trim()
          : null,
      joinedCount: joinedRaw is int && joinedRaw > 0 ? joinedRaw : null,
      maxMembers: maxRaw is int && maxRaw >= 2 && maxRaw <= 20 ? maxRaw : null,
    );
  }
}

/// 与 `room_chat.dart` 的 token 规则保持一致（不引入循环依赖）。
bool isValidLanTokenLike(String raw) =>
    RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(raw);

/// 世界频道消息（供界面展示与同步历史）。
class WorldChannelMessage {
  const WorldChannelMessage({
    required this.packetId,
    required this.fromId,
    required this.fromName,
    required this.at,
    required this.mine,
    required this.hop,
    this.text = '',
    this.invite,
  });

  final String packetId;
  final String fromId;
  final String fromName;
  final DateTime at;
  final bool mine;
  final int hop;
  final String text;
  final WorldRoomInvite? invite;

  bool get isRoomInvite => invite != null;
}

/// 加入申请 / 审批回执结果。
class WorldJoinAck {
  const WorldJoinAck({
    required this.code,
    required this.token,
    required this.accepted,
    this.reason,
    this.joinedCount,
    this.maxMembers,
    this.invite,
  });

  final String code;
  final String token;
  final bool accepted;

  /// pending / rejected / full / expired / invalid / not_found。
  final String? reason;
  final int? joinedCount;
  final int? maxMembers;
  final WorldRoomInvite? invite;

  bool get pending => !accepted && reason == 'pending';
}

/// 世界频道发送 / 发布结果。
class WorldPostResult {
  const WorldPostResult.ok([this.hint]) : ok = true;
  const WorldPostResult.failure(this.hint) : ok = false;

  final bool ok;
  final String? hint;
}

Uint8List encodeWorldPacket(WorldPacket packet) {
  if (packet.text.runes.length > worldTextMaxChars) {
    throw const FormatException('world text too long');
  }
  if (packet.hop < 0 || packet.hop > worldMaxRelays) {
    throw const FormatException('world hop out of range');
  }
  final encoded = utf8.encode(jsonEncode(packet.toJson()));
  if (encoded.length > worldPacketMaxBytes) {
    throw const FormatException('world packet too large');
  }
  return Uint8List.fromList(encoded);
}

WorldPacket? decodeWorldPacket(List<int> bytes) {
  if (bytes.isEmpty || bytes.length > worldPacketMaxBytes) return null;
  try {
    final decoded = jsonDecode(utf8.decode(bytes));
    return WorldPacket.fromJson(decoded);
  } catch (_) {
    return null;
  }
}
