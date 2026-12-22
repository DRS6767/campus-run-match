import '../domain/room_match.dart';
import '../domain/run_room.dart';
import '../domain/world_channel.dart';
import 'lan_room_finder.dart';

/// 编辑房间失败原因。
enum RoomUpdateError { notFound, expired, forbidden, network, invalidResponse }

class RoomUpdateException implements Exception {
  const RoomUpdateException(this.kind, [this.message]);

  final RoomUpdateError kind;
  final String? message;

  @override
  String toString() => 'RoomUpdateException($kind, $message)';
}

/// 房间仓库接口：纯本地房间（本机创建 + 附近加入的成员记录）。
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

  /// 退出房间：本机房主删除本机记录；附近加入的成员释放名额并删除成员记录。
  Future<void> leave(String roomId);

  /// 清除本地数据：删掉房间记录、成员记录与匿名设备 ID 等。
  Future<void> clear();
}

/// 支持房主编辑房间公开信息。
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

/// 自动匹配池：先找附近兼容的本地房间直接加入；没有就本机建房并自动广播。
abstract interface class RoomMatchmaker {
  Future<RoomMatchResult> match(RoomMatchRequest request);
}

/// 当前设备是否以成员身份加入了某个房间。
abstract interface class RoomMembershipAware {
  Future<bool> isJoinedMember(String roomId);
}

/// 一键加入附近发现房间的结果。
class RoomJoinOutcome {
  const RoomJoinOutcome({
    required this.ok,
    this.room,
    this.reason,
    this.pending = false,
    this.hostSummary = const <String, String>{},
  });

  final bool ok;

  /// 加入成功后的房间快照（人数为房主确认后的最新值）；待审批时为房间快照。
  final RunRoom? room;

  /// 失败原因：pending / rejected / full / expired / not_found / unavailable / invalid。
  final String? reason;

  /// true 表示已申请加入、正在等待房主审批。
  final bool pending;

  /// 房主授权展示的资料摘要。
  final Map<String, String> hostSummary;
}

/// 轮询待审批申请的结果。
class JoinPollResult {
  const JoinPollResult({
    required this.status,
    this.room,
    this.hostSummary = const <String, String>{},
  });

  /// pending / approved / rejected / expired / unavailable。
  final String status;
  final RunRoom? room;
  final Map<String, String> hostSummary;
}

/// 世界频道加入成功后，把成员记录保存到本地仓库（供房间详情 / 聊天 / 心跳复用）。
abstract interface class RoomWorldJoinStore {
  Future<RoomJoinOutcome> recordWorldJoin({
    required WorldRoomInvite invite,
    required String token,
    required int joinedCount,
  });
}

/// 加入附近发现的房间（通知房主 + 本地保存成员记录）。
abstract interface class RoomNearbyJoinable {
  Future<RoomJoinOutcome> joinNearby(LanRoom target);
}

/// 待审批申请轮询：同意后转为成员、拒绝 / 过期给出提示。
abstract interface class RoomJoinApprovalAware {
  Future<JoinPollResult> pollPendingJoin(RunRoom room);
}

/// 已加入房间的本地会话信息（含聊天室直连端点与成员 token）。
class JoinedRoomSession {
  const JoinedRoomSession({
    required this.code,
    required this.token,
    required this.target,
    required this.profileSummary,
  });

  final String code;
  final String token;
  final LanRoom target;
  final Map<String, String> profileSummary;
}

/// 查询已加入房间的本地会话（用于局域网 / 蓝牙聊天室直连）。
abstract interface class RoomJoinedSessionAware {
  Future<JoinedRoomSession?> joinedSessionFor(String roomId);
}

/// 房主侧成员人数同步 & 成员侧续期心跳。
abstract interface class RoomMemberCountSync {
  Future<void> updateJoinedCount(String roomId, int joinedCount);

  /// 成员在房间详情页前台定期续期；返回最新房间快照，失败返回 null。
  Future<RunRoom?> heartbeatMembership(RunRoom room);
}
