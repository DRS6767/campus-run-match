import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../core/config/app_config.dart';
import '../../profile/data/profile_store.dart';
import '../domain/lan_room_protocol.dart';
import '../domain/room_match.dart';
import '../domain/run_room.dart';
import '../domain/world_channel.dart';
import 'ble_room_finder.dart';
import 'composite_nearby_room_finder.dart';
import 'lan_room_finder.dart';
import 'mdns_discovery.dart';
import 'nearby_room_joiner.dart';
import 'quick_match_draft_store.dart';
import 'room_arrival_store.dart';
import 'room_draft_store.dart';
import 'room_repository.dart';

/// 纯本地房间仓库：
/// - `rooms_v1`：本机创建的房间（房主）；
/// - `joined_rooms_v1`：通过附近（Wi-Fi UDP / 蓝牙 BLE）加入的房间成员记录；
/// - `device_id_v1`：匿名设备 ID（不采集真实设备 ID）。
class LocalRoomRepository
    implements
        RoomRepository,
        RoomEditable,
        RoomMatchmaker,
        RoomMembershipAware,
        RoomNearbyJoinable,
        RoomJoinApprovalAware,
        RoomJoinedSessionAware,
        RoomMemberCountSync,
        RoomWorldJoinStore {
  LocalRoomRepository({
    SharedPreferences? preferences,
    String Function()? idGenerator,
    String Function()? codeGenerator,
    DateTime Function()? clock,
    String Function()? memberTokenGenerator,
    NearbyRoomFinder Function(String campusId)? nearbyFinderFactory,
    NearbyRoomJoiner? nearbyJoiner,
    Future<Map<String, String>> Function()? profileSummaryProvider,
  }) : _idGenerator = idGenerator ?? (() => 'room_${const Uuid().v4()}'),
       _codeGenerator = codeGenerator ?? RoomCode.generate,
       _clock = clock ?? DateTime.now,
       _tokenGenerator = memberTokenGenerator ?? (() => const Uuid().v4()),
       _profileSummaryProvider =
           profileSummaryProvider ?? const ProfileStore().visibleSummary {
    _preferences = preferences;
    _finderFactory =
        nearbyFinderFactory ??
        (campusId) => CompositeNearbyRoomFinder(
          lan: UdpNearbyRoomFinder(clock: _clock),
          mdns: MdnsNearbyRoomFinder(clock: _clock),
          ble: BleNearbyRoomFinder(campusId: campusId, clock: _clock),
        );
    _joiner =
        nearbyJoiner ??
        CompositeNearbyRoomJoiner(lan: LanRoomJoiner(), ble: BleRoomJoiner());
  }

  static const String roomsKey = 'rooms_v1';
  static const String joinedRoomsKey = 'joined_rooms_v1';
  static const String pendingRoomsKey = 'pending_joins_v1';
  static const String deviceIdKey = 'device_id_v1';

  static const int _maxCodeAttempts = 500;

  SharedPreferences? _preferences;
  final String Function() _idGenerator;
  final String Function() _codeGenerator;
  final DateTime Function() _clock;
  final String Function() _tokenGenerator;
  late final NearbyRoomFinder Function(String campusId) _finderFactory;
  late final NearbyRoomJoiner _joiner;
  final Future<Map<String, String>> Function() _profileSummaryProvider;

  Future<SharedPreferences> _prefs() async =>
      _preferences ??= await SharedPreferences.getInstance();

  DateTime get _now => _clock().toUtc();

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
    if (campusId.trim().isEmpty ||
        spotId.trim().isEmpty ||
        spotName.trim().isEmpty) {
      throw ArgumentError('campusId / spotId / spotName 不能为空');
    }
    if (maxMembers < 2 || maxMembers > 20) {
      throw ArgumentError.value(maxMembers, 'maxMembers', '必须在 2–20 之间');
    }
    if (distanceKm != null && (!distanceKm.isFinite || distanceKm <= 0)) {
      throw ArgumentError.value(distanceKm, 'distanceKm', '必须大于 0');
    }

    final prefs = await _prefs();
    final rooms = await _readRooms(prefs);
    final code = await _nextCode(prefs, rooms);
    final now = _now;
    final room = RunRoom(
      id: _idGenerator(),
      code: code,
      campusId: campusId.trim(),
      spotId: spotId.trim(),
      spotName: spotName.trim(),
      startAt: startAt.toUtc(),
      distanceKm: distanceKm,
      paceText: _optionalText(paceText),
      maxMembers: maxMembers,
      note: _optionalText(note),
      hostDeviceId: await _deviceId(prefs),
      createdAt: now,
      expiresAt: now.add(AppConfig.roomTtl),
    );
    rooms.add(room);
    await _writeRooms(prefs, rooms);
    return room;
  }

  Future<String> _nextCode(SharedPreferences prefs, List<RunRoom> rooms) async {
    final joined = await _readJoined(prefs);
    final usedCodes = <String>{
      for (final room in rooms) room.code,
      for (final record in joined) record.room.code,
    };
    for (var i = 0; i < _maxCodeAttempts; i++) {
      final candidate = RoomCode.normalize(_codeGenerator());
      if (!RoomCode.isValid(candidate)) {
        throw StateError('房间码生成器返回了非法房间码: $candidate');
      }
      if (usedCodes.add(candidate)) return candidate;
    }
    throw StateError('房间码生成失败，请重试');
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
    if (spotId.trim().isEmpty || spotName.trim().isEmpty) {
      throw ArgumentError('spotId / spotName 不能为空');
    }
    if (maxMembers < 2 || maxMembers > 20) {
      throw ArgumentError.value(maxMembers, 'maxMembers', '必须在 2–20 之间');
    }
    if (distanceKm != null && (!distanceKm.isFinite || distanceKm <= 0)) {
      throw ArgumentError.value(distanceKm, 'distanceKm', '必须大于 0');
    }

    final prefs = await _prefs();
    final rooms = await _readRooms(prefs);
    final index = rooms.indexWhere((room) => room.id == roomId);
    if (index < 0) {
      throw const RoomUpdateException(RoomUpdateError.notFound);
    }
    final existing = rooms[index];
    if (maxMembers < existing.joinedCount) {
      throw ArgumentError.value(
        maxMembers,
        'maxMembers',
        '不能低于已加入人数 ${existing.joinedCount}',
      );
    }
    final updated = existing.copyWith(
      spotId: spotId.trim(),
      spotName: spotName.trim(),
      startAt: startAt.toUtc(),
      distanceKm: distanceKm,
      paceText: _optionalText(paceText),
      maxMembers: maxMembers,
      note: _optionalText(note),
    );
    rooms[index] = updated;
    await _writeRooms(prefs, rooms);
    return updated;
  }

  @override
  Future<RunRoom?> findByCode(String code) async {
    final normalized = RoomCode.normalize(code);
    if (!RoomCode.isValid(normalized)) return null;
    final prefs = await _prefs();
    final rooms = await _readRooms(prefs);
    for (final room in rooms) {
      if (room.code == normalized) return room;
    }
    final joined = await _readJoined(prefs);
    for (final record in joined) {
      if (record.room.code == normalized) return record.room;
    }
    return null;
  }

  @override
  Future<List<RunRoom>> listAll() async {
    final prefs = await _prefs();
    final rooms = await _readRooms(prefs);
    final joined = await _readJoined(prefs);
    return <RunRoom>[...rooms, for (final record in joined) record.room];
  }

  @override
  Future<bool> isJoinedMember(String roomId) async {
    final joined = await _readJoined(await _prefs());
    return joined.any((record) => record.room.id == roomId);
  }

  @override
  Future<void> updateJoinedCount(String roomId, int joinedCount) async {
    final prefs = await _prefs();
    final rooms = await _readRooms(prefs);
    final index = rooms.indexWhere((room) => room.id == roomId);
    if (index >= 0) {
      final room = rooms[index];
      final clamped = joinedCount.clamp(1, room.maxMembers);
      if (clamped != room.joinedCount) {
        rooms[index] = room.copyWith(joinedCount: clamped);
        await _writeRooms(prefs, rooms);
      }
      return;
    }
    final joined = await _readJoined(prefs);
    final joinedIndex = joined.indexWhere((r) => r.room.id == roomId);
    if (joinedIndex >= 0) {
      final record = joined[joinedIndex];
      final clamped = joinedCount.clamp(1, record.room.maxMembers);
      if (clamped != record.room.joinedCount) {
        joined[joinedIndex] = record.copyWith(
          room: record.room.copyWith(joinedCount: clamped),
        );
        await _writeJoined(prefs, joined);
      }
    }
  }

  /// 世界频道（多跳）房主同意后，保存成员记录并清掉同房间待审批残留。
  @override
  Future<RoomJoinOutcome> recordWorldJoin({
    required WorldRoomInvite invite,
    required String token,
    required int joinedCount,
  }) async {
    if (!RoomCode.isValid(invite.code) || !isValidLanToken(token)) {
      return const RoomJoinOutcome(ok: false, reason: 'invalid');
    }
    final prefs = await _prefs();
    final joined = await _readJoined(prefs);
    final pending = await _readPending(prefs);
    final pendingChanged = pending.any((r) => r.room.code == invite.code);
    if (pendingChanged) {
      pending.removeWhere((r) => r.room.code == invite.code);
      await _writePending(prefs, pending);
    }
    joined.removeWhere((r) => r.room.code == invite.code);
    final count = joinedCount.clamp(1, invite.maxMembers);
    final room = invite.toRoom(joinedCount: count);
    final target = LanRoom(
      room: room,
      campusName: invite.campusName,
      source: NearbyRoomSource.world,
      hostAddress: invite.hostAddress == null
          ? null
          : InternetAddress.tryParse(invite.hostAddress!),
      hostPort: invite.hostPort,
      hostSummary: invite.hostSummary,
    );
    joined.add(
      _JoinedRecord(
        room: room,
        campusName: invite.campusName,
        source: NearbyRoomSource.world,
        token: token,
        hostAddress: target.hostAddress?.address,
        hostPort: target.hostPort,
        hostSummary: invite.hostSummary,
      ),
    );
    await _writeJoined(prefs, joined);
    return RoomJoinOutcome(
      ok: true,
      room: room,
      hostSummary: invite.hostSummary,
    );
  }

  @override
  Future<RoomJoinOutcome> joinNearby(LanRoom target) async {
    final prefs = await _prefs();
    final joined = await _readJoined(prefs);
    final existingIndex = joined.indexWhere(
      (record) => record.room.code == target.room.code,
    );
    if (existingIndex >= 0) {
      // 已是成员：直接复用本地记录，并把最新发现信息合并进来。
      final existing = joined[existingIndex];
      final merged = existing.copyWith(
        room: target.room.copyWith(joinedCount: existing.room.joinedCount),
        campusName: target.campusName,
        hostAddress: target.hostAddress?.address ?? existing.hostAddress,
        hostPort: target.hostPort ?? existing.hostPort,
        bleId: target.blePeripheralId ?? existing.bleId,
        hostSummary: target.hostSummary.isNotEmpty
            ? target.hostSummary
            : existing.hostSummary,
      );
      joined[existingIndex] = merged;
      await _writeJoined(prefs, joined);
      return RoomJoinOutcome(ok: true, room: merged.room);
    }

    final profile = await _profileSummary();
    final pending = await _readPending(prefs);
    final pendingIndex = pending.indexWhere(
      (record) => record.room.code == target.room.code,
    );
    // 已提交过申请：复用同一 token 轮询审批结果，不重复占位。
    final token = pendingIndex >= 0
        ? pending[pendingIndex].token
        : _tokenGenerator();
    NearbyJoinResult result;
    try {
      result = await _joiner.join(target, token: token, profile: profile);
    } catch (_) {
      result = const NearbyJoinResult.rejected('unavailable');
    }
    if (pendingIndex >= 0) {
      if (result.accepted) {
        final old = pending.removeAt(pendingIndex);
        return _promotePending(prefs, old, result, target, joined);
      }
      if (result.pending) {
        return RoomJoinOutcome(
          ok: false,
          pending: true,
          reason: 'pending',
          room: target.room,
          hostSummary: target.hostSummary,
        );
      }
      // 拒绝 / 过期 / 房主解散：清掉待审批记录，返回明确原因。
      pending.removeAt(pendingIndex);
      await _writePending(prefs, pending);
      return RoomJoinOutcome(
        ok: false,
        reason: result.reason ?? 'unavailable',
        hostSummary: target.hostSummary,
      );
    }
    if (result.pending) {
      pending.add(
        _JoinedRecord(
          room: target.room,
          campusName: target.campusName,
          source: target.source,
          token: token,
          hostAddress: target.hostAddress?.address,
          hostPort: target.hostPort,
          bleId: target.blePeripheralId,
          hostSummary: target.hostSummary,
        ),
      );
      await _writePending(prefs, pending);
      return RoomJoinOutcome(
        ok: false,
        pending: true,
        reason: 'pending',
        room: target.room,
        hostSummary: target.hostSummary,
      );
    }
    if (!result.accepted) {
      return RoomJoinOutcome(ok: false, reason: result.reason ?? 'unavailable');
    }
    final joinedCount =
        result.joinedCount ??
        (target.room.joinedCount + 1).clamp(1, target.room.maxMembers);
    final room = target.room.copyWith(
      joinedCount: joinedCount.clamp(1, target.room.maxMembers),
    );
    final record = _JoinedRecord(
      room: room,
      campusName: target.campusName,
      source: target.source,
      token: token,
      hostAddress: target.hostAddress?.address,
      hostPort: target.hostPort,
      bleId: target.blePeripheralId,
      hostSummary: target.hostSummary,
    );
    joined.add(record);
    await _writeJoined(prefs, joined);
    return RoomJoinOutcome(
      ok: true,
      room: room,
      hostSummary: target.hostSummary,
    );
  }

  Future<RoomJoinOutcome> _promotePending(
    SharedPreferences prefs,
    _JoinedRecord record,
    NearbyJoinResult result,
    LanRoom target,
    List<_JoinedRecord> joined,
  ) async {
    final pending = await _readPending(prefs);
    pending.removeWhere((item) => item.room.code == record.room.code);
    await _writePending(prefs, pending);
    joined.removeWhere((item) => item.room.code == record.room.code);
    final joinedCount =
        result.joinedCount ??
        (record.room.joinedCount + 1).clamp(1, record.room.maxMembers);
    final room = record.room.copyWith(
      joinedCount: joinedCount.clamp(1, record.room.maxMembers),
    );
    final updated = record.copyWith(
      room: room,
      campusName: target.campusName,
      source: target.source,
      hostAddress: target.hostAddress?.address ?? record.hostAddress,
      hostPort: target.hostPort ?? record.hostPort,
      bleId: target.blePeripheralId ?? record.bleId,
      hostSummary: target.hostSummary.isNotEmpty
          ? target.hostSummary
          : record.hostSummary,
    );
    joined.add(updated);
    await _writeJoined(prefs, joined);
    return RoomJoinOutcome(
      ok: true,
      room: room,
      hostSummary: updated.hostSummary,
    );
  }

  @override
  Future<JoinPollResult> pollPendingJoin(RunRoom room) async {
    final prefs = await _prefs();
    final pending = await _readPending(prefs);
    final index = pending.indexWhere(
      (record) => record.room.id == room.id || record.room.code == room.code,
    );
    if (index < 0) {
      final joined = await _readJoined(prefs);
      for (final record in joined) {
        if (record.room.id == room.id || record.room.code == room.code) {
          return JoinPollResult(
            status: 'approved',
            room: record.room,
            hostSummary: record.hostSummary,
          );
        }
      }
      return const JoinPollResult(status: 'unavailable');
    }
    final record = pending[index];
    final target = _targetWith(record, hostSummary: record.hostSummary);
    final profile = await _profileSummary();
    NearbyJoinResult result;
    try {
      result = await _joiner.join(
        target,
        token: record.token,
        profile: profile,
      );
    } catch (_) {
      result = const NearbyJoinResult.rejected('unavailable');
    }
    if (result.accepted) {
      final joined = await _readJoined(prefs);
      final outcome = await _promotePending(
        prefs,
        record,
        result,
        target,
        joined,
      );
      return JoinPollResult(
        status: 'approved',
        room: outcome.room,
        hostSummary: outcome.hostSummary,
      );
    }
    if (result.pending) {
      return const JoinPollResult(status: 'pending');
    }
    final reason = result.reason ?? 'unavailable';
    if (reason == 'unavailable') {
      return const JoinPollResult(status: 'unavailable');
    }
    pending.removeAt(index);
    await _writePending(prefs, pending);
    return JoinPollResult(
      status: reason == 'expired' ? 'expired' : 'rejected',
      hostSummary: record.hostSummary,
    );
  }

  LanRoom _targetWith(
    _JoinedRecord record, {
    Map<String, String> hostSummary = const <String, String>{},
  }) => LanRoom(
    room: record.room,
    campusName: record.campusName,
    source: record.source,
    hostAddress: record.hostAddress == null
        ? null
        : InternetAddress.tryParse(record.hostAddress!),
    hostPort: record.hostPort,
    blePeripheralId: record.bleId,
    hostSummary: hostSummary.isNotEmpty ? hostSummary : record.hostSummary,
  );

  @override
  Future<JoinedRoomSession?> joinedSessionFor(String roomId) async {
    final prefs = await _prefs();
    final joined = await _readJoined(prefs);
    for (final record in joined) {
      if (record.room.id != roomId && record.room.code != roomId) continue;
      return JoinedRoomSession(
        code: record.room.code,
        token: record.token,
        target: record.target,
        profileSummary: await _profileSummary(),
      );
    }
    return null;
  }

  @override
  Future<RunRoom?> heartbeatMembership(RunRoom room) async {
    final prefs = await _prefs();
    final joined = await _readJoined(prefs);
    final index = joined.indexWhere((record) => record.room.id == room.id);
    if (index < 0) return null;
    final record = joined[index];
    final profile = await _profileSummary();
    try {
      final result = await _joiner.join(
        record.target,
        token: record.token,
        profile: profile,
      );
      if (!result.accepted) {
        // 房主明确表示房间不存在 / 已过期：返回 null 让界面保持只读展示。
        return null;
      }
      final count = (result.joinedCount ?? record.room.joinedCount).clamp(
        1,
        record.room.maxMembers,
      );
      final fresh = record.room.copyWith(joinedCount: count);
      joined[index] = record.copyWith(room: fresh);
      await _writeJoined(prefs, joined);
      return fresh;
    } catch (_) {
      return null;
    }
  }

  /// 退出 / 解散房间：一次清掉该房间在本机的全部匹配记录（房主房间、已加入成员记录、
  /// 待审批申请），按房间 id 或房间码命中，避免残留在匹配池或「当前房间」列表里。
  @override
  Future<void> leave(String roomId) async {
    final prefs = await _prefs();
    final rooms = await _readRooms(prefs);
    final joined = await _readJoined(prefs);
    final pending = await _readPending(prefs);

    final removedCodes = <String>{};
    final notified = <_JoinedRecord>[];

    // 先按房间 id / 房间码找出待清理的成员与待审批记录，收集对应房间码；
    // 这样即使传入的是 `lan_<房间码>`，同码的本机房主记录也能一起清掉。
    final keptJoined = <_JoinedRecord>[];
    for (final record in joined) {
      if (record.room.id == roomId || record.room.code == roomId) {
        removedCodes.add(record.room.code);
        notified.add(record);
      } else {
        keptJoined.add(record);
      }
    }
    final keptPending = <_JoinedRecord>[];
    for (final record in pending) {
      if (record.room.id == roomId || record.room.code == roomId) {
        removedCodes.add(record.room.code);
        notified.add(record);
      } else {
        keptPending.add(record);
      }
    }
    final keptRooms = <RunRoom>[];
    for (final room in rooms) {
      if (room.id == roomId ||
          room.code == roomId ||
          removedCodes.contains(room.code)) {
        removedCodes.add(room.code);
      } else {
        keptRooms.add(room);
      }
    }

    if (keptRooms.length != rooms.length) {
      await _writeRooms(prefs, keptRooms);
    }
    if (keptJoined.length != joined.length) {
      await _writeJoined(prefs, keptJoined);
    }
    if (keptPending.length != pending.length) {
      await _writePending(prefs, keptPending);
    }
    // 到场确认等只在本机、按房间码存的记录也一并清掉。
    for (final code in removedCodes) {
      await prefs.remove(SharedPreferencesRoomArrivalStore.keyFor(code));
    }
    // 尽力通知房主释放名额 / 申请占位；通知失败不影响本地退出（房主租约到期后自动清理）。
    for (final record in notified) {
      try {
        await _joiner.leave(record.target, token: record.token);
      } catch (_) {}
    }
  }

  @override
  Future<RoomMatchResult> match(RoomMatchRequest request) async {
    if (request.maxMembers < 2 || request.maxMembers > 20) {
      throw const RoomMatchException(RoomMatchError.invalidRequest);
    }
    if (request.timeWindowMinutes <= 0) {
      throw const RoomMatchException(RoomMatchError.invalidRequest);
    }
    final now = _now;
    List<LanRoom> nearby = const [];
    try {
      nearby = await _finderFactory(request.campusId).find();
    } catch (_) {
      nearby = const [];
    }
    final candidates =
        nearby
            .where((item) => isCompatiblePoolRoom(item.room, request, now))
            .toList()
          ..sort((a, b) {
            final byCreated = a.room.createdAt.compareTo(b.room.createdAt);
            return byCreated != 0
                ? byCreated
                : a.room.code.compareTo(b.room.code);
          });
    for (final candidate in candidates) {
      final outcome = await joinNearby(candidate);
      if (outcome.ok && outcome.room != null) {
        return RoomMatchResult(
          room: outcome.room!,
          matched: true,
          isOwner: false,
          hostSummary: outcome.hostSummary,
        );
      }
      if (outcome.pending) {
        // 附近已有匹配池：等待房主审批，不再另建新池。
        return RoomMatchResult(
          room: outcome.room ?? candidate.room,
          matched: true,
          isOwner: false,
          pending: true,
          hostSummary: outcome.hostSummary,
        );
      }
    }
    final room = await _createPoolRoom(request, now);
    return RoomMatchResult(room: room, matched: false, isOwner: true);
  }

  /// 判定附近房间是否与本次快速匹配请求兼容（同校区、未过期、池仍开放、
  /// 未满员，且时间窗 / 距离范围 / 配速范围有交集）。
  static bool isCompatiblePoolRoom(
    RunRoom room,
    RoomMatchRequest request,
    DateTime now,
  ) {
    if (room.campusId != request.campusId) return false;
    if (room.isExpiredAt(now)) return false;
    if (!room.isPool || room.matchUntil == null) return false;
    if (!room.matchUntil!.isAfter(now)) return false;
    if (room.joinedCount >= room.maxMembers) return false;
    final latestStart = now.add(Duration(minutes: request.timeWindowMinutes));
    if (room.startAt.isAfter(latestStart)) return false;
    if (!_rangesOverlap(
      request.distanceMinKm,
      request.distanceMaxKm,
      room.matchDistanceMinKm,
      room.matchDistanceMaxKm,
    )) {
      return false;
    }
    if (!_rangesOverlap(
      request.paceMinS?.toDouble(),
      request.paceMaxS?.toDouble(),
      room.matchPaceMinS?.toDouble(),
      room.matchPaceMaxS?.toDouble(),
    )) {
      return false;
    }
    return true;
  }

  /// 两个区间（null 表示该侧无界）是否有交集。
  static bool _rangesOverlap(
    double? aMin,
    double? aMax,
    double? bMin,
    double? bMax,
  ) {
    if (aMin != null && bMax != null && aMin > bMax) return false;
    if (bMin != null && aMax != null && bMin > aMax) return false;
    return true;
  }

  Future<RunRoom> _createPoolRoom(
    RoomMatchRequest request,
    DateTime now,
  ) async {
    final prefs = await _prefs();
    final rooms = await _readRooms(prefs);
    final code = await _nextCode(prefs, rooms);
    final matchUntil = now.add(Duration(minutes: request.timeWindowMinutes));
    final expiresAt = now.add(AppConfig.roomTtl);
    final room = RunRoom(
      id: _idGenerator(),
      code: code,
      campusId: request.campusId.trim(),
      spotId: request.spotId.trim(),
      spotName: request.spotName.trim(),
      startAt: now,
      maxMembers: request.maxMembers,
      note: _optionalText(request.note),
      hostDeviceId: await _deviceId(prefs),
      createdAt: now,
      expiresAt: expiresAt.isAfter(matchUntil) ? expiresAt : matchUntil,
      matchUntil: matchUntil,
      matchDistanceMinKm: request.distanceMinKm,
      matchDistanceMaxKm: request.distanceMaxKm,
      matchPaceMinS: request.paceMinS,
      matchPaceMaxS: request.paceMaxS,
    );
    rooms.add(room);
    await _writeRooms(prefs, rooms);
    return room;
  }

  @override
  Future<void> clear() async {
    final prefs = await _prefs();
    await prefs.remove(roomsKey);
    await prefs.remove(joinedRoomsKey);
    await prefs.remove(pendingRoomsKey);
    await prefs.remove(deviceIdKey);
    await SharedPreferencesRoomArrivalStore.clearIn(prefs);
    await SharedPreferencesRoomDraftStore.clearIn(prefs);
    await SharedPreferencesQuickMatchDraftStore.clearIn(prefs);
  }

  Future<String> _deviceId(SharedPreferences prefs) async {
    final existing = prefs.getString(deviceIdKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final fresh = const Uuid().v4();
    await prefs.setString(deviceIdKey, fresh);
    return fresh;
  }

  Future<List<RunRoom>> _readRooms(SharedPreferences prefs) async {
    final raw = prefs.getString(roomsKey);
    if (raw == null || raw.isEmpty) return <RunRoom>[];
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return <RunRoom>[];
    }
    if (decoded is! List) return <RunRoom>[];
    final rooms = <RunRoom>[];
    for (final item in decoded) {
      if (item is! Map<String, dynamic>) continue;
      try {
        rooms.add(RunRoom.fromJson(item));
      } catch (_) {
        // 跳过损坏条目。
      }
    }
    return rooms;
  }

  Future<void> _writeRooms(SharedPreferences prefs, List<RunRoom> rooms) async {
    final encoded = jsonEncode([for (final room in rooms) room.toJson()]);
    await prefs.setString(roomsKey, encoded);
  }

  Future<List<_JoinedRecord>> _readJoined(SharedPreferences prefs) async {
    final raw = prefs.getString(joinedRoomsKey);
    if (raw == null || raw.isEmpty) return <_JoinedRecord>[];
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return <_JoinedRecord>[];
    }
    if (decoded is! List) return <_JoinedRecord>[];
    final records = <_JoinedRecord>[];
    for (final item in decoded) {
      if (item is! Map<String, dynamic>) continue;
      try {
        records.add(_JoinedRecord.fromJson(item));
      } catch (_) {
        // 跳过损坏条目。
      }
    }
    return records;
  }

  Future<Map<String, String>> _profileSummary() async {
    try {
      return await _profileSummaryProvider();
    } catch (_) {
      return const <String, String>{};
    }
  }

  Future<List<_JoinedRecord>> _readPending(SharedPreferences prefs) async {
    final raw = prefs.getString(pendingRoomsKey);
    if (raw == null || raw.isEmpty) return <_JoinedRecord>[];
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return <_JoinedRecord>[];
    }
    if (decoded is! List) return <_JoinedRecord>[];
    final records = <_JoinedRecord>[];
    for (final item in decoded) {
      if (item is! Map<String, dynamic>) continue;
      try {
        records.add(_JoinedRecord.fromJson(item));
      } catch (_) {
        // 跳过损坏条目。
      }
    }
    return records;
  }

  Future<void> _writePending(
    SharedPreferences prefs,
    List<_JoinedRecord> records,
  ) async {
    final encoded = jsonEncode([for (final record in records) record.toJson()]);
    await prefs.setString(pendingRoomsKey, encoded);
  }

  Future<void> _writeJoined(
    SharedPreferences prefs,
    List<_JoinedRecord> records,
  ) async {
    final encoded = jsonEncode([for (final record in records) record.toJson()]);
    await prefs.setString(joinedRoomsKey, encoded);
  }

  static String? _optionalText(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

class _JoinedRecord {
  const _JoinedRecord({
    required this.room,
    required this.campusName,
    required this.source,
    required this.token,
    this.hostAddress,
    this.hostPort,
    this.bleId,
    this.hostSummary = const <String, String>{},
  });

  final RunRoom room;
  final String campusName;
  final NearbyRoomSource source;
  final String token;
  final String? hostAddress;
  final int? hostPort;
  final String? bleId;
  final Map<String, String> hostSummary;

  LanRoom get target => LanRoom(
    room: room,
    campusName: campusName,
    source: source,
    hostAddress: hostAddress == null
        ? null
        : InternetAddress.tryParse(hostAddress!),
    hostPort: hostPort,
    blePeripheralId: bleId,
    hostSummary: hostSummary,
  );

  _JoinedRecord copyWith({
    RunRoom? room,
    String? campusName,
    NearbyRoomSource? source,
    String? token,
    String? hostAddress,
    int? hostPort,
    String? bleId,
    Map<String, String>? hostSummary,
  }) => _JoinedRecord(
    room: room ?? this.room,
    campusName: campusName ?? this.campusName,
    source: source ?? this.source,
    token: token ?? this.token,
    hostAddress: hostAddress ?? this.hostAddress,
    hostPort: hostPort ?? this.hostPort,
    bleId: bleId ?? this.bleId,
    hostSummary: hostSummary ?? this.hostSummary,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'room': room.toJson(),
    'campus_name': campusName,
    'source': source.name,
    'token': token,
    if (hostAddress != null) 'host_address': hostAddress,
    if (hostPort != null) 'host_port': hostPort,
    if (bleId != null) 'ble_id': bleId,
    if (hostSummary.isNotEmpty) 'host_summary': hostSummary,
  };

  factory _JoinedRecord.fromJson(Map<String, dynamic> json) {
    final roomRaw = json['room'];
    if (roomRaw is! Map<String, dynamic>) {
      throw const FormatException('joined room 缺少 room');
    }
    final campusName = json['campus_name'];
    final token = json['token'];
    if (campusName is! String || campusName.trim().isEmpty) {
      throw const FormatException('joined room 缺少 campus_name');
    }
    if (token is! String || token.isEmpty) {
      throw const FormatException('joined room 缺少 token');
    }
    final sourceRaw = json['source'];
    final source = switch (sourceRaw) {
      'ble' => NearbyRoomSource.ble,
      'mdns' => NearbyRoomSource.mdns,
      'world' => NearbyRoomSource.world,
      _ => NearbyRoomSource.lan,
    };
    final hostAddress = json['host_address'];
    final hostPort = json['host_port'];
    final bleId = json['ble_id'];
    final hostSummaryRaw = json['host_summary'];
    final hostSummary = <String, String>{};
    if (hostSummaryRaw is Map<String, dynamic>) {
      hostSummaryRaw.forEach((key, value) {
        if (value is String && value.trim().isNotEmpty) {
          hostSummary[key] = value.trim();
        }
      });
    }
    return _JoinedRecord(
      room: RunRoom.fromJson(roomRaw),
      campusName: campusName,
      source: source,
      token: token,
      hostAddress: hostAddress is String && hostAddress.isNotEmpty
          ? hostAddress
          : null,
      hostPort: hostPort is int && hostPort > 0 ? hostPort : null,
      bleId: bleId is String && bleId.isNotEmpty ? bleId : null,
      hostSummary: hostSummary,
    );
  }
}
