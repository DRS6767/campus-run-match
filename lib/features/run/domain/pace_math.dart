/// 配速工具纯计算：输入不合法时返回 null，不编造结果。
abstract final class PaceMath {
  /// 配速（秒 / 公里）= 用时（秒）÷ 距离（公里）。
  static double? paceSPerKm({
    required double distanceKm,
    required int durationS,
  }) {
    if (!distanceKm.isFinite || distanceKm <= 0 || durationS <= 0) return null;
    return durationS / distanceKm;
  }

  /// 预计用时（秒）= 距离（公里）× 配速（秒 / 公里），四舍五入到秒。
  static int? durationSeconds({
    required double distanceKm,
    required double paceSPerKm,
  }) {
    if (!distanceKm.isFinite || distanceKm <= 0) return null;
    if (!paceSPerKm.isFinite || paceSPerKm <= 0) return null;
    final value = distanceKm * paceSPerKm;
    if (!value.isFinite) return null;
    return value.round();
  }

  /// 可跑距离（公里）= 用时（秒）÷ 配速（秒 / 公里）。
  static double? distanceKm({
    required int durationS,
    required double paceSPerKm,
  }) {
    if (durationS <= 0) return null;
    if (!paceSPerKm.isFinite || paceSPerKm <= 0) return null;
    return durationS / paceSPerKm;
  }
}
