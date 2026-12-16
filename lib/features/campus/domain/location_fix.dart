import 'package:flutter/foundation.dart';

import '../../../core/geo/geo_utils.dart';

/// 定位来源，只用来标注 / 展示，不用于强判定。
enum LocationSource { gps, network, fused, cached, manual }

/// 原始坐标所属坐标系。matcher 只接受归一化到 WGS-84 的定位。
enum CoordinateSystem { wgs84, gcj02 }

@immutable
class LocationFix {
  const LocationFix({
    required this.coordinate,
    required this.accuracyM,
    required this.source,
    required this.at,
    this.coordinateSystem = CoordinateSystem.wgs84,
  }) : assert(accuracyM >= 0);

  /// 原始坐标（坐标系见 [coordinateSystem]）。
  final Coordinate coordinate;

  /// 定位精度半径（米）。
  final double accuracyM;

  final LocationSource source;
  final DateTime at;
  final CoordinateSystem coordinateSystem;

  /// 精度超过这个值就不给「高置信」的暗示，只照常列出候选。
  static const double lowAccuracyThresholdM = 200;

  bool get isLowAccuracy => accuracyM > lowAccuracyThresholdM;

  /// 归一化为 WGS-84。GCJ-02 才转换，其它原样返回。
  LocationFix normalized() {
    if (coordinateSystem == CoordinateSystem.wgs84) return this;
    final wgs = gcj02ToWgs84(coordinate);
    return LocationFix(
      coordinate: wgs,
      accuracyM: accuracyM,
      source: source,
      at: at,
    );
  }
}