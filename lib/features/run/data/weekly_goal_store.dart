import 'package:shared_preferences/shared_preferences.dart';

/// 本机每周跑量目标（公里）存储键；只存一个数字，不联网、不带身份。
const String weeklyGoalCacheKey = 'weekly_goal_km_v1';

/// 目标可选项（公里）。
const List<double> weeklyGoalPresetsKm = <double>[5, 10, 20, 30, 50];

/// 本机每周跑量目标：读取失败按「未设置」处理，保存失败返回 false 由界面提示。
class WeeklyGoalStore {
  WeeklyGoalStore({Future<SharedPreferences> Function()? prefsFactory})
    : _prefsFactory = prefsFactory ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _prefsFactory;

  Future<double?> load() async {
    try {
      final prefs = await _prefsFactory();
      final raw = prefs.get(weeklyGoalCacheKey);
      if (raw is! num) return null;
      final value = raw.toDouble();
      if (!value.isFinite || value <= 0 || value > 1000) return null;
      return value;
    } catch (_) {
      return null;
    }
  }

  /// 清除本机保存的每周跑量目标（清除本地数据用）。
  Future<void> clear() async {
    try {
      final prefs = await _prefsFactory();
      await prefs.remove(weeklyGoalCacheKey);
    } catch (_) {
      // 清除失败不阻塞设置页的清除流程。
    }
  }

  /// 传 null 表示取消目标。
  Future<bool> save(double? goalKm) async {
    if (goalKm != null && (!goalKm.isFinite || goalKm <= 0 || goalKm > 1000)) {
      return false;
    }
    try {
      final prefs = await _prefsFactory();
      if (goalKm == null) {
        await prefs.remove(weeklyGoalCacheKey);
      } else {
        await prefs.setDouble(weeklyGoalCacheKey, goalKm);
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}
