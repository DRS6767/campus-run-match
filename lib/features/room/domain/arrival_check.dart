import '../../../core/geo/geo_utils.dart';

/// 到场确认半径（米）：需在集合点 150 米内定位成功。
const double arrivalRadiusM = 150;

class ArrivalCheck {
  const ArrivalCheck({required this.arrived, required this.distanceM});

  final bool arrived;
  final double distanceM;
}

/// 只做本地弱判定：距离集合点 <= [arrivalRadiusM] 即视为到场，不做服务端核验。
ArrivalCheck evaluateArrival({
  required Coordinate userWgs84,
  required Coordinate spotWgs84,
}) {
  final distance = haversineMeters(userWgs84, spotWgs84);
  return ArrivalCheck(arrived: distance <= arrivalRadiusM, distanceM: distance);
}

String formatArrivalDistance(double meters) {
  if (!meters.isFinite || meters < 0) return '未知距离';
  if (meters < 1000) return '${meters.round()} 米';
  return '${(meters / 1000).toStringAsFixed(1)} km';
}
