import '../domain/room_match.dart';
import '../domain/run_room.dart';

/// 查房失败原因（本地仓库不会抛这个，只有轻云查房等场景会用到）。
enum RoomLookupError { expired, rateLimited, network, invalidResponse }

class RoomLookupException implements Exception {
  const RoomLookupException(this.kind, [this.message]);

  final RoomLookupError kind;
  final String? message;

  @override
  String toString() => 'RoomLookupException($kind, $message)';
}

/// 轻云写操作（创建 / 编辑 / 退出）被服务端匿名限流（HTTP 429）。
class RoomRateLimitedException implements Exception {
  const RoomRateLimitedException([this.message]);

  final String? message;

  @override
  String toString() => 'RoomRateLimitedException($message)';
}

/// 编辑房间失败原因。
enum RoomUpdateError { notFound, expired, forbidden, network, invalidResponse }

class RoomUpdateException implements Exception {
  const RoomUpdateException(this.kind, [this.message]);

  final RoomUpdateError kind;
  final String? message;

  @override
  String toString() => 'RoomUpdateException($kind, $message)';
}

/// 房间仓库接口：本机与轻云共用。
abstract interface class RoomRepository {
  Future<RunRoom> create({
    required String campusId,
    required String spotId,
    required String spotName,
    required DateTime startAt,
    required int maxMembers,
    double? distanceKm,
    String? paceText,
    String? note,
  });

  /// 按 6 位房间码找房间（过期与否由调用方用 [RunRoom.isExpiredAt] 判断）。
  Future<RunRoom?> findByCode(String code);

  Future<List<RunRoom>> listAll();

  /// 退出房间：本机房间删除本机记录；轻云房主房间删除云端并清缓存。
  Future<void> leave(String roomId);

  /// 清除本地数据：删掉房间缓存、匿名设备 ID 与令牌等。
  Future<void> clear();
}

/// 仓库是否启用了轻云房间（UI 用来提示可跨网络查房）。
abstract interface class CloudRoomAware {
  bool get cloudEnabled;
}

/// 房间是否由本机拥有（本机创建 / 轻云房主）；加入别人的房间返回 false。
abstract interface class RoomOwnershipAware {
  Future<bool> isOwnedLocally(String roomId);
}

/// 支持房主编辑房间公开信息（本机房间与轻云房主房间）。
abstract interface class RoomEditable {
  Future<RunRoom> update({
    required String roomId,
    required String spotId,
    required String spotName,
    required DateTime startAt,
    required int maxMembers,
    double? distanceKm,
    String? paceText,
    String? note,
  });
}

/// 自动匹配失败原因。
enum RoomMatchError { disabled, invalidRequest, network, invalidResponse }

class RoomMatchException implements Exception {
  const RoomMatchException(this.kind, [this.message]);

  final RoomMatchError kind;
  final String? message;

  @override
  String toString() => 'RoomMatchException($kind, $message)';
}

/// 自动匹配池：第一个匹配的人建房，后面范围兼容的人自动进同一间。
abstract interface class RoomMatchmaker {
  Future<RoomMatchResult> match(RoomMatchRequest request);
}

/// 当前设备是否通过自动匹配加入了某个房间（持成员令牌）。
abstract interface class RoomMembershipAware {
  Future<bool> isJoinedMember(String roomId);
}

/// 刷新轻云匹配池房间失败原因。
enum RoomRefreshError {
  disabled,
  notFound,
  expired,
  rateLimited,
  network,
  invalidResponse,
}

class RoomRefreshException implements Exception {
  const RoomRefreshException(this.kind, [this.message]);

  final RoomRefreshError kind;
  final String? message;

  @override
  String toString() => 'RoomRefreshException($kind, $message)';
}

/// 重新从云端拉取匹配池房间的最新人数 / 公开信息，并更新本机缓存。
abstract interface class RoomRefreshable {
  Future<RunRoom> refresh(RunRoom room);
}
