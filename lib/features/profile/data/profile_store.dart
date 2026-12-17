import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/user_profile.dart';

/// 本机用户资料存储：只写入本机 SharedPreferences，不上传任何服务器。
class ProfileStore {
  const ProfileStore({this.preferences});

  static const String storageKey = 'profile_v1';

  final SharedPreferences? preferences;

  Future<SharedPreferences> _prefs() async =>
      preferences ?? await SharedPreferences.getInstance();

  Future<UserProfile?> load() async {
    try {
      final prefs = await _prefs();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return UserProfile.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(UserProfile profile) async {
    final prefs = await _prefs();
    await prefs.setString(storageKey, jsonEncode(profile.toJson()));
  }

  Future<void> clear() async {
    final prefs = await _prefs();
    await prefs.remove(storageKey);
  }

  /// 当前对外可展示的资料摘要；没填过资料时返回空表。
  Future<Map<String, String>> visibleSummary() async {
    final profile = await load();
    return profile?.visibleSummary() ?? const <String, String>{};
  }

  /// 测试 / 预置用：把资料编码成 SharedPreferences 值。
  static String encode(UserProfile profile) => jsonEncode(profile.toJson());
}