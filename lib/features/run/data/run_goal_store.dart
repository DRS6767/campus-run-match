import 'package:shared_preferences/shared_preferences.dart';

/// 本机跑步距离目标（公里）存储键；只存一个数字，不联网、不带身份。
const String runGoalCacheKey = 'run_goal_km_v1';

/// 本机目标配速（秒 / 公里）存储键。
const String runPaceGoalCacheKey = 'run_pace_goal_s_v1';

/// 本机跑步目标（距离 + 目标配速）：读取失败按「未设置」处理，保存失败返回 false。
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

  /// 传 null 表示取消距离目标。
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

  /// 读取目标配速（秒 / 公里）；只接受 120–1200 的整数秒，否则按未设置。
  Future<int?> loadPace() async {
    try {
      final prefs = await _prefsFactory();
      final raw = prefs.get(runPaceGoalCacheKey);
      if (raw is! num) return null;
      final value = raw.toDouble();
      if (!value.isFinite ||
          value < 120 ||
          value > 1200 ||
          (value - value.round()).abs() > 1e-9) {
        return null;
      }
      return value.round();
    } catch (_) {
      return null;
    }
  }

  /// 清除本机保存的距离目标与目标配速（清除本地数据用）。
  Future<void> clear() async {
    try {
      final prefs = await _prefsFactory();
      await prefs.remove(runGoalCacheKey);
      await prefs.remove(runPaceGoalCacheKey);
    } catch (_) {
      // 清除失败不阻塞设置页的清除流程。
    }
  }

  /// 传 null 表示取消目标配速。
  Future<bool> savePace(int? secondsPerKm) async {
    if (secondsPerKm != null && (secondsPerKm < 120 || secondsPerKm > 1200)) {
      return false;
    }
    try {
      final prefs = await _prefsFactory();
      if (secondsPerKm == null) {
        await prefs.remove(runPaceGoalCacheKey);
      } else {
        await prefs.setInt(runPaceGoalCacheKey, secondsPerKm);
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}
