import '../domain/room_match.dart';
import '../domain/run_room.dart';
import 'cloud_room_api.dart';
import 'cloud_room_cache.dart';
import 'local_room_repository.dart';
import 'room_repository.dart';

/// 本地 + 轻云房间仓库：
/// - 创建：启用了轻云就写云端，否则保持纯本机；
/// - 查房：先查本机房间，再查本机缓存的房主云房间，最后查云端；
/// - 退出：云房主房间会请求云端删除并清缓存；本机房间仍只删本机记录；
/// - 清除数据：只清本机缓存 / 匿名设备 ID / 令牌，云端房间最迟 24h 自动清理。
class HybridRoomRepository
    implements
        RoomRepository,
        CloudRoomAware,
        RoomOwnershipAware,
        RoomEditable,
        RoomMatchmaker,
        RoomMembershipAware,
        RoomRefreshable {
  HybridRoomRepository({
    required this.local,
    this.cloud,
    CloudRoomCache? cache,
    CloudMembershipCache? membershipCache,
  }) : _cache = cache ?? CloudRoomCache(),
       _memberships = membershipCache ?? CloudMembershipCache();

  final LocalRoomRepository local;
  final CloudRoomApi? cloud;

  final CloudRoomCache _cache;
  final CloudMembershipCache _memberships;

  @override
  bool get cloudEnabled => cloud != null;

  @override
  Future<RunRoom> create({
    required String campusId,
    required String spotId,
    required String spotName,
    required DateTime startAt,
    required int maxMembers,
    double? distanceKm,
    String? paceText,
    String? note,
  }) async {
    final cloudApi = cloud;
    if (cloudApi == null) {
      return local.create(
        campusId: campusId,
        spotId: spotId,
        spotName: spotName,
        startAt: startAt,
        maxMembers: maxMembers,
        distanceKm: distanceKm,
        paceText: paceText,
        note: note,
      );
    }
    final result = await cloudApi.create(
      campusId: campusId,
      spotId: spotId,
      spotName: spotName,
      startAt: startAt,
      maxMembers: maxMembers,
      distanceKm: distanceKm,
      paceText: paceText,
      note: note,
    );
    await _cache.save(
      CloudCachedRoom(room: result.room, ownerToken: result.ownerToken),
    );
    return result.room;
  }

  @override
  Future<RunRoom?> findByCode(String code) async {
    final normalized = RoomCode.normalize(code);
    final localRoom = await local.findByCode(normalized);
    if (localRoom != null) return localRoom;

    for (final entry in await _cache.readAll()) {
      if (entry.room.code == normalized) return entry.room;
    }
    for (final entry in await _memberships.readAll()) {
      if (entry.room.code == normalized) return entry.room;
    }

    final cloudApi = cloud;
    if (cloudApi == null) return null;
    return cloudApi.findByCode(normalized);
  }

  @override
  Future<List<RunRoom>> listAll() async {
    final localRooms = await local.listAll();
    final seen = <String>{for (final room in localRooms) room.id};
    final cached = await _cache.readAll();
    final memberships = await _memberships.readAll();
    return <RunRoom>[
      ...localRooms,
      for (final entry in cached)
        if (seen.add(entry.room.id)) entry.room,
      for (final entry in memberships)
        if (seen.add(entry.room.id)) entry.room,
    ];
  }

  @override
  Future<bool> isJoinedMember(String roomId) async {
    if (await _cache.findByRoomId(roomId) != null) return false;
    return await _memberships.findByRoomId(roomId) != null;
  }

  @override
  Future<RoomMatchResult> match(RoomMatchRequest request) async {
    final cloudApi = cloud;
    if (cloudApi == null) {
      throw const RoomMatchException(RoomMatchError.disabled);
    }
    final result = await cloudApi.match(request);
    if (result.isOwner) {
      await _cache.save(
        CloudCachedRoom(room: result.room, ownerToken: result.token),
      );
    } else {
      await _memberships.save(
        CloudMemberRoom(room: result.room, memberToken: result.token),
      );
    }
    return result;
  }

  @override
  Future<bool> isOwnedLocally(String roomId) async {
    if (await _cache.findByRoomId(roomId) != null) return true;
    final localRooms = await local.listAll();
    return localRooms.any((room) => room.id == roomId);
  }

  @override
  Future<RunRoom> refresh(RunRoom room) async {
    final cloudApi = cloud;
    if (cloudApi == null) {
      throw const RoomRefreshException(RoomRefreshError.disabled);
    }
    final RunRoom? fresh;
    try {
      fresh = await cloudApi.findByCode(room.code);
    } on RoomLookupException catch (error) {
      throw RoomRefreshException(switch (error.kind) {
        RoomLookupError.expired => RoomRefreshError.expired,
        RoomLookupError.rateLimited => RoomRefreshError.rateLimited,
        RoomLookupError.network => RoomRefreshError.network,
        RoomLookupError.invalidResponse => RoomRefreshError.invalidResponse,
      });
    }
    if (fresh == null) {
      // 云端 404：房间已被房主删除或清理，本机缓存 / 成员记录也一并清掉。
      await _cache.removeById(room.id);
      await _memberships.removeById(room.id);
      throw const RoomRefreshException(RoomRefreshError.notFound);
    }
    final cached = await _cache.findByRoomId(room.id);
    if (cached != null) {
      await _cache.save(
        CloudCachedRoom(room: fresh, ownerToken: cached.ownerToken),
      );
    }
    final membership = await _memberships.findByRoomId(room.id);
    if (membership != null) {
      await _memberships.save(
        CloudMemberRoom(room: fresh, memberToken: membership.memberToken),
      );
    }
    return fresh;
  }

  @override
  Future<RunRoom> update({
    required String roomId,
    required String spotId,
    required String spotName,
    required DateTime startAt,
    required int maxMembers,
    double? distanceKm,
    String? paceText,
    String? note,
  }) async {
    final cached = await _cache.findByRoomId(roomId);
    if (cached != null) {
      final cloudApi = cloud;
      if (cloudApi == null) {
        throw const RoomUpdateException(RoomUpdateError.network);
      }
      final updated = await cloudApi.update(
        code: cached.room.code,
        ownerToken: cached.ownerToken,
        campusId: cached.room.campusId,
        spotId: spotId,
        spotName: spotName,
        startAt: startAt,
        maxMembers: maxMembers,
        distanceKm: distanceKm,
        paceText: paceText,
        note: note,
      );
      await _cache.save(
        CloudCachedRoom(room: updated, ownerToken: cached.ownerToken),
      );
      return updated;
    }
    return local.update(
      roomId: roomId,
      spotId: spotId,
      spotName: spotName,
      startAt: startAt,
      maxMembers: maxMembers,
      distanceKm: distanceKm,
      paceText: paceText,
      note: note,
    );
  }

  @override
  Future<void> leave(String roomId) async {
    final cached = await _cache.findByRoomId(roomId);
    if (cached != null) {
      final cloudApi = cloud;
      if (cloudApi != null) {
        await cloudApi.delete(
          code: cached.room.code,
          ownerToken: cached.ownerToken,
        );
      }
      await _cache.removeById(roomId);
      return;
    }
    final membership = await _memberships.findByRoomId(roomId);
    if (membership != null) {
      final cloudApi = cloud;
      if (cloudApi != null) {
        await cloudApi.leaveMember(
          code: membership.room.code,
          memberToken: membership.memberToken,
        );
      }
      await _memberships.removeById(roomId);
      return;
    }
    await local.leave(roomId);
  }

  @override
  Future<void> clear() async {
    await local.clear();
    await _cache.clear();
    await _memberships.clear();
  }
}
