import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/run_room.dart';

class CloudCachedRoom {
  const CloudCachedRoom({required this.room, required this.ownerToken});

  final RunRoom room;

  /// 房主令牌，仅存在本机；服务端只存哈希。
  final String ownerToken;
}

/// 取缓存顶层键。
const String cloudRoomsCacheKey = 'cloud_rooms_v1';

/// 本机保存轻云房主房间与令牌（其他人加入的轻云房间不落盘）。
class CloudRoomCache {
  CloudRoomCache({Future<SharedPreferences> Function()? prefsFactory})
    : _prefsFactory = prefsFactory ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _prefsFactory;

  Future<List<CloudCachedRoom>> readAll() async {
    final prefs = await _prefsFactory();
    final raw = prefs.getString(cloudRoomsCacheKey);
    if (raw == null || raw.isEmpty) return <CloudCachedRoom>[];
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return <CloudCachedRoom>[];
    }
    if (decoded is! List) return <CloudCachedRoom>[];
    final entries = <CloudCachedRoom>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final rawRoom = map['room'];
      final token = map['owner_token'];
      if (rawRoom is! Map || token is! String || token.trim().isEmpty) continue;
      try {
        var room = RunRoom.fromJson(Map<String, dynamic>.from(rawRoom));
        if (!room.isCloud) room = room.asCloudRoom();
        entries.add(CloudCachedRoom(room: room, ownerToken: token.trim()));
      } on FormatException {
        // 跳过损坏的条目。
      }
    }
    return entries;
  }

  Future<CloudCachedRoom?> findByRoomId(String roomId) async {
    for (final entry in await readAll()) {
      if (entry.room.id == roomId) return entry;
    }
    return null;
  }

  Future<void> save(CloudCachedRoom entry) async {
    final entries = await readAll();
    entries.removeWhere((item) => item.room.id == entry.room.id);
    entries.add(entry);
    await _write(entries);
  }

  Future<void> removeById(String roomId) async {
    final entries = await readAll();
    final before = entries.length;
    entries.removeWhere((item) => item.room.id == roomId);
    if (entries.length != before) await _write(entries);
  }

  Future<void> clear() async {
    final prefs = await _prefsFactory();
    await prefs.remove(cloudRoomsCacheKey);
  }

  Future<void> _write(List<CloudCachedRoom> entries) async {
    final prefs = await _prefsFactory();
    final encoded = jsonEncode(<Map<String, dynamic>>[
      for (final entry in entries)
        <String, dynamic>{
          'room': entry.room.toJson(),
          'owner_token': entry.ownerToken,
        },
    ]);
    await prefs.setString(cloudRoomsCacheKey, encoded);
  }
}

class CloudMemberRoom {
  const CloudMemberRoom({required this.room, required this.memberToken});

  final RunRoom room;

  /// 匹配成员令牌，仅存在本机；服务端只存 SHA-256 哈希，用于退出释放名额。
  final String memberToken;
}

/// 取缓存顶层键。
const String cloudMembershipsCacheKey = 'cloud_memberships_v1';

/// 本机保存通过自动匹配加入的池房间快照与成员令牌。
class CloudMembershipCache {
  CloudMembershipCache({Future<SharedPreferences> Function()? prefsFactory})
    : _prefsFactory = prefsFactory ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _prefsFactory;

  Future<List<CloudMemberRoom>> readAll() async {
    final prefs = await _prefsFactory();
    final raw = prefs.getString(cloudMembershipsCacheKey);
    if (raw == null || raw.isEmpty) return <CloudMemberRoom>[];
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return <CloudMemberRoom>[];
    }
    if (decoded is! List) return <CloudMemberRoom>[];
    final entries = <CloudMemberRoom>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final rawRoom = map['room'];
      final token = map['member_token'];
      if (rawRoom is! Map || token is! String || token.trim().isEmpty) continue;
      try {
        var room = RunRoom.fromJson(Map<String, dynamic>.from(rawRoom));
        if (!room.isCloud) room = room.asCloudRoom();
        entries.add(CloudMemberRoom(room: room, memberToken: token.trim()));
      } on FormatException {
        // 跳过损坏的条目。
      }
    }
    return entries;
  }

  Future<CloudMemberRoom?> findByRoomId(String roomId) async {
    for (final entry in await readAll()) {
      if (entry.room.id == roomId) return entry;
    }
    return null;
  }

  Future<void> save(CloudMemberRoom entry) async {
    final entries = await readAll();
    entries.removeWhere((item) => item.room.id == entry.room.id);
    entries.add(entry);
    await _write(entries);
  }

  Future<void> removeById(String roomId) async {
    final entries = await readAll();
    final before = entries.length;
    entries.removeWhere((item) => item.room.id == roomId);
    if (entries.length != before) await _write(entries);
  }

  Future<void> clear() async {
    final prefs = await _prefsFactory();
    await prefs.remove(cloudMembershipsCacheKey);
  }

  Future<void> _write(List<CloudMemberRoom> entries) async {
    final prefs = await _prefsFactory();
    final encoded = jsonEncode(<Map<String, dynamic>>[
      for (final entry in entries)
        <String, dynamic>{
          'room': entry.room.toJson(),
          'member_token': entry.memberToken,
        },
    ]);
    await prefs.setString(cloudMembershipsCacheKey, encoded);
  }
}
