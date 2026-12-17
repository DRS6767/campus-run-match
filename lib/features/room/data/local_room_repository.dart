import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../core/config/app_config.dart';
import '../domain/run_room.dart';
import 'room_arrival_store.dart';
import 'room_draft_store.dart';
import 'quick_match_draft_store.dart';
import 'room_repository.dart';

/// 纯本地房间仓库：存 SharedPreferences `rooms_v1`，设备匿名 ID 存 `device_id_v1`。
class LocalRoomRepository implements RoomRepository, RoomEditable {
  LocalRoomRepository({
    SharedPreferences? preferences,
    String Function()? idGenerator,
    String Function()? codeGenerator,
    DateTime Function()? clock,
    // ignore: prefer_initializing_formals
  }) : _preferences = preferences,
       _idGenerator = idGenerator ?? (() => 'room_${const Uuid().v4()}'),
       _codeGenerator = codeGenerator ?? RoomCode.generate,
       _clock = clock ?? DateTime.now;

  static const String roomsKey = 'rooms_v1';
  static const String deviceIdKey = 'device_id_v1';

  static const int _maxCodeAttempts = 500;

  SharedPreferences? _preferences;
  final String Function() _idGenerator;
  final String Function() _codeGenerator;
  final DateTime Function() _clock;

  Future<SharedPreferences> _prefs() async =>
      _preferences ??= await SharedPreferences.getInstance();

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
    final usedCodes = <String>{for (final room in rooms) room.code};

    String? code;
    for (var i = 0; i < _maxCodeAttempts; i++) {
      final candidate = RoomCode.normalize(_codeGenerator());
      if (!RoomCode.isValid(candidate)) {
        throw StateError('房间码生成器返回了非法房间码: $candidate');
      }
      if (usedCodes.add(candidate)) {
        code = candidate;
        break;
      }
    }
    if (code == null) {
      throw StateError('房间码生成失败，请重试');
    }

    final now = _clock().toUtc();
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
    final updated = RunRoom(
      id: existing.id,
      code: existing.code,
      campusId: existing.campusId,
      spotId: spotId.trim(),
      spotName: spotName.trim(),
      startAt: startAt.toUtc(),
      distanceKm: distanceKm,
      paceText: _optionalText(paceText),
      maxMembers: maxMembers,
      note: _optionalText(note),
      hostDeviceId: existing.hostDeviceId,
      createdAt: existing.createdAt,
      expiresAt: existing.expiresAt,
      isCloud: existing.isCloud,
    );
    rooms[index] = updated;
    await _writeRooms(prefs, rooms);
    return updated;
  }

  @override
  Future<RunRoom?> findByCode(String code) async {
    final normalized = RoomCode.normalize(code);
    if (!RoomCode.isValid(normalized)) return null;
    final rooms = await _readRooms(await _prefs());
    for (final room in rooms) {
      if (room.code == normalized) return room;
    }
    return null;
  }

  @override
  Future<List<RunRoom>> listAll() async => _readRooms(await _prefs());

  @override
  Future<void> leave(String roomId) async {
    final prefs = await _prefs();
    final rooms = await _readRooms(prefs);
    final before = rooms.length;
    rooms.removeWhere((room) => room.id == roomId);
    if (rooms.length != before) {
      await _writeRooms(prefs, rooms);
    }
  }

  @override
  Future<void> clear() async {
    final prefs = await _prefs();
    await prefs.remove(roomsKey);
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

  static String? _optionalText(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
