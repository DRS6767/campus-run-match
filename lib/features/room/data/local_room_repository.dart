import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../core/config/app_config.dart';
import '../domain/room_match.dart';
import '../domain/run_room.dart';
import 'ble_room_finder.dart';
import 'composite_nearby_room_finder.dart';
import 'lan_room_finder.dart';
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
        RoomMemberCountSync {
  LocalRoomRepository({
    SharedPreferences? preferences,
    String Function()? idGenerator,
    String Function()? codeGenerator,
    DateTime Function()? clock,
    String Function()? memberTokenGenerator,
    NearbyRoomFinder Function(String campusId)? nearbyFinderFactory,
    NearbyRoomJoiner? nearbyJoiner,
  }) : _idGenerator = idGenerator ?? (() => 'room_${const Uuid().v4()}'),
       _codeGenerator = codeGenerator ?? RoomCode.generate,
       _clock = clock ?? DateTime.now,
       _tokenGenerator = memberTokenGenerator ?? (() => const Uuid().v4()) {
    _preferences = preferences;
    _finderFactory =
        nearbyFinderFactory ??
        (campusId) => CompositeNearbyRoomFinder(
          lan: UdpNearbyRoomFinder(clock: _clock),
          ble: BleNearbyRoomFinder(campusId: campusId, clock: _clock),
        );
    _joiner =
        nearbyJoiner ??
        CompositeNearbyRoomJoiner(
          lan: LanRoomJoiner(),
          ble: BleRoomJoiner(),
        );
  }

  static const String roomsKey = 'rooms_v1';
  static const String joinedRoomsKey = 'joined_rooms_v1';
  static const String deviceIdKey = 'device_id_v1';

  static const int _maxCodeAttempts = 500;

  SharedPreferences? _preferences;
  final String Function() _idGenerator;
  final String Function() _codeGenerator;
  final DateTime Function() _clock;
  final String Function() _tokenGenerator;
  late final NearbyRoomFinder Function(String campusId) _finderFactory;
  late final NearbyRoomJoiner _joiner;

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
    return <RunRoom>[
      ...rooms,
      for (final record in joined) record.room,
    ];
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
      );
      joined[existingIndex] = merged;
      await _writeJoined(prefs, joined);
      return RoomJoinOutcome(ok: true, room: merged.room);
    }
    final token = _tokenGenerator();
    NearbyJoinResult result;
    try {
      result = await _joiner.join(target, token: token);
    } catch (_) {
      result = const NearbyJoinResult.rejected('unavailable');
    }
    if (!result.accepted) {
      return RoomJoinOutcome(ok: false, reason: result.reason ?? 'unavailable');
    }
    final joinedCount =
        result.joinedCount ?? (target.room.joinedCount + 1).clamp(1, target.room.maxMembers);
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
    );
    joined.add(record);
    await _writeJoined(prefs, joined);
    return RoomJoinOutcome(ok: true, room: room);
  }

  @override
  Future<RunRoom?> heartbeatMembership(RunRoom room) async {
    final prefs = await _prefs();
    final joined = await _readJoined(prefs);
    final index = joined.indexWhere((record) => record.room.id == room.id);
    if (index < 0) return null;
    final record = joined[index];
    try {
      final result = await _joiner.join(record.target, token: record.token);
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

  @override
  Future<void> leave(String roomId) async {
    final prefs = await _prefs();
    final rooms = await _readRooms(prefs);
    final before = rooms.length;
    rooms.removeWhere((room) => room.id == roomId);
    if (rooms.length != before) {
      await _writeRooms(prefs, rooms);
      return;
    }
    final joined = await _readJoined(prefs);
    final index = joined.indexWhere((record) => record.room.id == roomId);
    if (index < 0) return;
    final record = joined.removeAt(index);
    await _writeJoined(prefs, joined);
    // 尽力通知房主释放名额；通知失败不影响本地退出（房主租约到期后自动清理）。
    try {
      await _joiner.leave(record.target, token: record.token);
    } catch (_) {}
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

  Future<RunRoom> _createPoolRoom(RoomMatchRequest request, DateTime now) async {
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
  });

  final RunRoom room;
  final String campusName;
  final NearbyRoomSource source;
  final String token;
  final String? hostAddress;
  final int? hostPort;
  final String? bleId;

  LanRoom get target => LanRoom(
    room: room,
    campusName: campusName,
    source: source,
    hostAddress: hostAddress == null ? null : InternetAddress.tryParse(hostAddress!),
    hostPort: hostPort,
    blePeripheralId: bleId,
  );

  _JoinedRecord copyWith({
    RunRoom? room,
    String? campusName,
    NearbyRoomSource? source,
    String? token,
    String? hostAddress,
    int? hostPort,
    String? bleId,
  }) => _JoinedRecord(
    room: room ?? this.room,
    campusName: campusName ?? this.campusName,
    source: source ?? this.source,
    token: token ?? this.token,
    hostAddress: hostAddress ?? this.hostAddress,
    hostPort: hostPort ?? this.hostPort,
    bleId: bleId ?? this.bleId,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'room': room.toJson(),
    'campus_name': campusName,
    'source': source.name,
    'token': token,
    if (hostAddress != null) 'host_address': hostAddress,
    if (hostPort != null) 'host_port': hostPort,
    if (bleId != null) 'ble_id': bleId,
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
    final source = sourceRaw == 'ble' ? NearbyRoomSource.ble : NearbyRoomSource.lan;
    final hostAddress = json['host_address'];
    final hostPort = json['host_port'];
    final bleId = json['ble_id'];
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
    );
  }
}