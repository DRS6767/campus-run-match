import 'package:shared_preferences/shared_preferences.dart';

/// 本机跑步距离目标（公里）存储键；只存一个数字，不联网、不带身份。
const String runGoalCacheKey = 'run_goal_km_v1';

/// 本机跑步目标：读取失败按「未设置」处理，保存失败返回 false 由界面提示。
class RunGoalStore {
  RunGoalStore({Future<SharedPreferences> Function()? prefsFactory})
    : _prefsFactory = prefsFactory ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _prefsFactory;

  Future<double?> load() async {
    try {
      final prefs = await _prefsFactory();
      final raw = prefs.get(runGoalCacheKey);
      if (raw is! num) return null;
      final value = raw.toDouble();
      if (!value.isFinite || value <= 0 || value > 100) return null;
      return value;
    } catch (_) {
      return null;
    }
  }

  /// 传 null 表示取消目标。
  Future<bool> save(double? goalKm) async {
    if (goalKm != null && (!goalKm.isFinite || goalKm <= 0 || goalKm > 100)) {
      return false;
    }
    try {
      final prefs = await _prefsFactory();
      if (goalKm == null) {
        await prefs.remove(runGoalCacheKey);
      } else {
        await prefs.setDouble(runGoalCacheKey, goalKm);
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}
