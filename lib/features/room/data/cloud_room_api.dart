import 'dart:convert';

import '../../../core/config/app_config.dart';
import '../domain/room_match.dart';
import '../domain/run_room.dart';
import 'cloud_room_transport.dart';
import 'room_repository.dart';

class CloudRoomException implements Exception {
  const CloudRoomException(this.message);

  final String message;

  @override
  String toString() => 'CloudRoomException($message)';
}

class CloudRoomCreateResult {
  const CloudRoomCreateResult({required this.room, required this.ownerToken});

  final RunRoom room;

  /// 只给房主保存的一次性令牌（用于退出时删除云端房间），服务端只存哈希。
  final String ownerToken;
}

/// 轻云房间 API 客户端（Cloudflare Workers + D1，接口见 cloudflare/README.md）。
class CloudRoomApi {
  CloudRoomApi({required String baseUrl, CloudRoomTransport? transport})
    : _baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), ''),
      _transport = transport ?? const IoCloudRoomTransport() {
    if (_baseUrl.isEmpty) {
      throw ArgumentError.value(baseUrl, 'baseUrl', '不能为空');
    }
  }

  final String _baseUrl;
  final CloudRoomTransport _transport;

  Uri _roomsUri([String suffix = '']) => Uri.parse('$_baseUrl/v1/rooms$suffix');

  static const Map<String, String> _jsonHeaders = <String, String>{
    'content-type': 'application/json; charset=utf-8',
  };

  static Map<String, dynamic> _roomPayload({
    required String campusId,
    required String spotId,
    required String spotName,
    required DateTime startAt,
    required int maxMembers,
    double? distanceKm,
    String? paceText,
    String? note,
  }) => <String, dynamic>{
    'campus_id': campusId,
    'spot_id': spotId,
    'spot_name': spotName,
    'start_at': startAt.toUtc().toIso8601String(),
    'max_members': maxMembers,
    'distance_km': ?distanceKm,
    if (paceText != null && paceText.trim().isNotEmpty)
      'pace_text': paceText.trim(),
    if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
  };

  Future<CloudRoomCreateResult> create({
    required String campusId,
    required String spotId,
    required String spotName,
    required DateTime startAt,
    required int maxMembers,
    double? distanceKm,
    String? paceText,
    String? note,
  }) async {
    final payload = _roomPayload(
      campusId: campusId,
      spotId: spotId,
      spotName: spotName,
      startAt: startAt,
      maxMembers: maxMembers,
      distanceKm: distanceKm,
      paceText: paceText,
      note: note,
    );

    final CloudRoomResponse response;
    try {
      response = await _transport
          .send(
            method: 'POST',
            uri: _roomsUri(),
            headers: _jsonHeaders,
            body: jsonEncode(payload),
          )
          .timeout(AppConfig.cloudRoomTimeout);
    } catch (_) {
      throw const CloudRoomException('network');
    }

    if (response.statusCode == 429) {
      throw const RoomRateLimitedException();
    }
    if (response.statusCode != 201) {
      throw CloudRoomException('server_${response.statusCode}');
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('响应不是对象');
      }
      final rawRoom = decoded['room'];
      final token = decoded['owner_token'];
      if (rawRoom is! Map<String, dynamic> ||
          token is! String ||
          token.trim().isEmpty) {
        throw const FormatException('响应缺少 room 或 owner_token');
      }
      return CloudRoomCreateResult(
        room: _parseRoom(rawRoom),
        ownerToken: token.trim(),
      );
    } on FormatException catch (error) {
      throw CloudRoomException('invalid_response: ${error.message}');
    }
  }

  Future<RunRoom?> findByCode(String code) async {
    final CloudRoomResponse response;
    try {
      response = await _transport
          .send(
            method: 'GET',
            uri: _roomsUri('/${Uri.encodeComponent(code)}'),
            headers: const <String, String>{},
          )
          .timeout(AppConfig.cloudRoomTimeout);
    } catch (_) {
      throw const RoomLookupException(RoomLookupError.network);
    }

    if (response.statusCode == 404) return null;
    if (response.statusCode == 410) {
      throw const RoomLookupException(RoomLookupError.expired);
    }
    if (response.statusCode == 429) {
      throw const RoomLookupException(RoomLookupError.rateLimited);
    }
    if (response.statusCode != 200) {
      throw const RoomLookupException(RoomLookupError.network);
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('响应不是对象');
      }
      final rawRoom = decoded['room'];
      if (rawRoom is! Map<String, dynamic>) {
        throw const FormatException('响应缺少 room');
      }
      return _parseRoom(rawRoom);
    } on FormatException {
      throw const RoomLookupException(RoomLookupError.invalidResponse);
    }
  }

  Future<RunRoom> update({
    required String code,
    required String ownerToken,
    required String campusId,
    required String spotId,
    required String spotName,
    required DateTime startAt,
    required int maxMembers,
    double? distanceKm,
    String? paceText,
    String? note,
  }) async {
    final payload = _roomPayload(
      campusId: campusId,
      spotId: spotId,
      spotName: spotName,
      startAt: startAt,
      maxMembers: maxMembers,
      distanceKm: distanceKm,
      paceText: paceText,
      note: note,
    );
    final CloudRoomResponse response;
    try {
      response = await _transport
          .send(
            method: 'PUT',
            uri: _roomsUri('/${Uri.encodeComponent(code)}'),
            headers: <String, String>{
              ..._jsonHeaders,
              'authorization': 'Bearer $ownerToken',
            },
            body: jsonEncode(payload),
          )
          .timeout(AppConfig.cloudRoomTimeout);
    } catch (_) {
      throw const RoomUpdateException(RoomUpdateError.network);
    }

    if (response.statusCode == 429) {
      throw const RoomRateLimitedException();
    }
    if (response.statusCode == 404) {
      throw const RoomUpdateException(RoomUpdateError.notFound);
    }
    if (response.statusCode == 410) {
      throw const RoomUpdateException(RoomUpdateError.expired);
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const RoomUpdateException(RoomUpdateError.forbidden);
    }
    if (response.statusCode != 200) {
      throw RoomUpdateException(
        RoomUpdateError.invalidResponse,
        'server_${response.statusCode}',
      );
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('响应不是对象');
      }
      final rawRoom = decoded['room'];
      if (rawRoom is! Map<String, dynamic>) {
        throw const FormatException('响应缺少 room');
      }
      return _parseRoom(rawRoom);
    } on FormatException catch (error) {
      throw RoomUpdateException(RoomUpdateError.invalidResponse, error.message);
    }
  }

  Future<void> delete({
    required String code,
    required String ownerToken,
  }) async {
    final CloudRoomResponse response;
    try {
      response = await _transport
          .send(
            method: 'DELETE',
            uri: _roomsUri('/${Uri.encodeComponent(code)}'),
            headers: <String, String>{'authorization': 'Bearer $ownerToken'},
          )
          .timeout(AppConfig.cloudRoomTimeout);
    } catch (_) {
      throw const CloudRoomException('network');
    }

    if (response.statusCode == 429) {
      throw const RoomRateLimitedException();
    }
    // 404 表示云端已经不存在（可能已到期清理），视为退出成功。
    if (response.statusCode == 204 ||
        response.statusCode == 200 ||
        response.statusCode == 404) {
      return;
    }
    throw CloudRoomException('server_${response.statusCode}');
  }

  /// 自动匹配池：同校区 / 时间窗重叠 / 距离与配速范围重叠 / 未满员的最早池
  /// 会直接加入；没有合适的池则新建一间（返回房主令牌）。
  Future<RoomMatchResult> match(RoomMatchRequest request) async {
    final CloudRoomResponse response;
    try {
      response = await _transport
          .send(
            method: 'POST',
            uri: Uri.parse('$_baseUrl/v1/match'),
            headers: _jsonHeaders,
            body: jsonEncode(request.toJson()),
          )
          .timeout(AppConfig.cloudRoomTimeout);
    } catch (_) {
      throw const RoomMatchException(RoomMatchError.network);
    }

    if (response.statusCode == 429) {
      throw const RoomRateLimitedException();
    }
    if (response.statusCode == 400) {
      throw const RoomMatchException(RoomMatchError.invalidRequest);
    }
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw RoomMatchException(
        RoomMatchError.invalidResponse,
        'server_${response.statusCode}',
      );
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('响应不是对象');
      }
      final rawRoom = decoded['room'];
      final matched = decoded['matched'];
      final role = decoded['role'];
      if (rawRoom is! Map<String, dynamic> || matched is! bool) {
        throw const FormatException('响应缺少 room 或 matched');
      }
      final isOwner = role == 'owner';
      if (!isOwner && role != 'member') {
        throw const FormatException('响应 role 非法');
      }
      final token = decoded[isOwner ? 'owner_token' : 'member_token'];
      if (token is! String || token.trim().isEmpty) {
        throw const FormatException('响应缺少令牌');
      }
      return RoomMatchResult(
        room: _parseRoom(rawRoom),
        matched: matched,
        isOwner: isOwner,
        token: token.trim(),
      );
    } on FormatException catch (error) {
      throw RoomMatchException(
        RoomMatchError.invalidResponse,
        'invalid_response: ${error.message}',
      );
    }
  }

  /// 匹配成员退出：只释放名额，不删除房间；404 视为已退出。
  Future<void> leaveMember({
    required String code,
    required String memberToken,
  }) async {
    final CloudRoomResponse response;
    try {
      response = await _transport
          .send(
            method: 'DELETE',
            uri: _roomsUri('/${Uri.encodeComponent(code)}/members'),
            headers: <String, String>{'authorization': 'Bearer $memberToken'},
          )
          .timeout(AppConfig.cloudRoomTimeout);
    } catch (_) {
      throw const CloudRoomException('network');
    }

    if (response.statusCode == 429) {
      throw const RoomRateLimitedException();
    }
    if (response.statusCode == 204 ||
        response.statusCode == 200 ||
        response.statusCode == 404) {
      return;
    }
    throw CloudRoomException('server_${response.statusCode}');
  }

  RunRoom _parseRoom(Map<String, dynamic> raw) {
    final normalized = Map<String, dynamic>.from(raw)
      ..['schema_version'] = RunRoom.schemaVersion
      ..['host_device_id'] = 'cloud'
      ..remove('is_cloud');
    return RunRoom.fromJson(normalized).asCloudRoom();
  }
}
