import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/campus_selection.dart';

/// 已确认校区的本地持久化（只存 campusId / confirmedAt / manual，不存位置）。
class CampusSelectionStore {
  const CampusSelectionStore();

  /// 键名带 `_v1` 后缀，方便以后升级。
  static const String storageKey = 'selected_campus_v1';

  Future<CampusSelection?> read() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storageKey);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return CampusSelection.fromJson(decoded);
    } on FormatException {
      return null;
    }
  }

  Future<void> save(CampusSelection selection) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, jsonEncode(selection.toJson()));
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(storageKey);
  }
}