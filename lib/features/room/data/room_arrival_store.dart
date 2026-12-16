import 'package:shared_preferences/shared_preferences.dart';

/// 本机到场确认记录：按 6 位房间码存到场时间（UTC），不上传。
abstract interface class RoomArrivalStore {
  Future<DateTime?> read(String roomCode);
  Future<void> write(String roomCode, DateTime at);
  Future<void> clear(String roomCode);
  Future<void> clearAll();
}

class SharedPreferencesRoomArrivalStore implements RoomArrivalStore {
  SharedPreferencesRoomArrivalStore({SharedPreferences? preferences})
    // ignore: prefer_initializing_formals
    : _preferences = preferences;

  static const String keyPrefix = 'room_arrival_v1_';

  static String keyFor(String roomCode) => '$keyPrefix$roomCode';

  SharedPreferences? _preferences;

  Future<SharedPreferences> _prefs() async =>
      _preferences ??= await SharedPreferences.getInstance();

  @override
  Future<DateTime?> read(String roomCode) async {
    final raw = (await _prefs()).getString(keyFor(roomCode));
    if (raw == null) return null;
    return DateTime.tryParse(raw)?.toUtc();
  }

  @override
  Future<void> write(String roomCode, DateTime at) async {
    await (await _prefs()).setString(
      keyFor(roomCode),
      at.toUtc().toIso8601String(),
    );
  }

  @override
  Future<void> clear(String roomCode) async {
    await (await _prefs()).remove(keyFor(roomCode));
  }

  @override
  Future<void> clearAll() async {
    await clearIn(await _prefs());
  }

  /// 清除本地数据时一并删掉所有到场记录。
  static Future<void> clearIn(SharedPreferences prefs) async {
    final keys = prefs.getKeys().where((key) => key.startsWith(keyPrefix));
    for (final key in keys.toList()) {
      await prefs.remove(key);
    }
  }
}
