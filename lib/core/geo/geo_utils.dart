import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// 经纬度坐标（WGS-84 语义由使用方保证；转换函数见下）。
@immutable
class Coordinate {
  const Coordinate(this.lat, this.lon);

  final double lat;
  final double lon;

  bool get isValid =>
      lat.isFinite &&
      lon.isFinite &&
      lat >= -90 &&
      lat <= 90 &&
      lon >= -180 &&
      lon <= 180;

  @override
  bool operator ==(Object other) =>
      other is Coordinate && other.lat == lat && other.lon == lon;

  @override
  int get hashCode => Object.hash(lat, lon);

  @override
  String toString() => 'Coordinate($lat, $lon)';
}

/// 地球平均半径（米）。
const double earthRadiusMeters = 6371008.8;

/// 两点间大圆距离（米）。
double haversineMeters(Coordinate a, Coordinate b) {
  final dLat = _rad(b.lat - a.lat);
  final dLon = _rad(b.lon - a.lon);
  final sinLat = math.sin(dLat / 2);
  final sinLon = math.sin(dLon / 2);
  final h =
      sinLat * sinLat +
      math.cos(_rad(a.lat)) * math.cos(_rad(b.lat)) * sinLon * sinLon;
  return 2 * earthRadiusMeters * math.asin(math.min(1.0, math.sqrt(h)));
}

double _rad(double degrees) => degrees * math.pi / 180;

// ---------------------------------------------------------------------------
// GCJ-02 ↔ WGS-84
//
// 国内 iOS 定位常见 GCJ-02，Android 原生 GPS 多为 WGS-84，OSM 是 WGS-84。
// 全链路统一存 WGS-84：拿到 GCJ-02 时在入口调用 [gcj02ToWgs84] 转换。
// 公式来自公开的 GCJ-02 偏移算法（公开资料广泛流传的近似实现）。
// ---------------------------------------------------------------------------

const double _gcjA = 6378245.0;
const double _gcjEe = 0.00669342162296594323;

bool _outOfChina(Coordinate c) =>
    c.lon < 72.004 || c.lon > 137.8347 || c.lat < 0.8293 || c.lat > 55.8271;

double _transformLat(double x, double y) {
  var ret =
      -100.0 +
      2.0 * x +
      3.0 * y +
      0.2 * y * y +
      0.1 * x * y +
      0.2 * math.sqrt(x.abs());
  ret +=
      (20.0 * math.sin(6.0 * x * math.pi) + 20.0 * math.sin(2.0 * x * math.pi)) *
      2.0 /
      3.0;
  ret +=
      (20.0 * math.sin(y * math.pi) + 40.0 * math.sin(y / 3.0 * math.pi)) *
      2.0 /
      3.0;
  ret +=
      (160.0 * math.sin(y / 12.0 * math.pi) +
          320 * math.sin(y * math.pi / 30.0)) *
      2.0 /
      3.0;
  return ret;
}

double _transformLon(double x, double y) {
  var ret =
      300.0 +
      x +
      2.0 * y +
      0.1 * x * x +
      0.1 * x * y +
      0.1 * math.sqrt(x.abs());
  ret +=
      (20.0 * math.sin(6.0 * x * math.pi) + 20.0 * math.sin(2.0 * x * math.pi)) *
      2.0 /
      3.0;
  ret +=
      (20.0 * math.sin(x * math.pi) + 40.0 * math.sin(x / 3.0 * math.pi)) *
      2.0 /
      3.0;
  ret +=
      (150.0 * math.sin(x / 12.0 * math.pi) +
          300.0 * math.sin(x / 30.0 * math.pi)) *
      2.0 /
      3.0;
  return ret;
}

/// WGS-84 → GCJ-02（火星坐标）。境外直接原样返回。
Coordinate wgs84ToGcj02(Coordinate c) {
  if (_outOfChina(c)) return c;
  final dLat = _transformLat(c.lon - 105.0, c.lat - 35.0);
  final dLon = _transformLon(c.lon - 105.0, c.lat - 35.0);
  final radLat = c.lat / 180.0 * math.pi;
  var magic = math.sin(radLat);
  magic = 1 - _gcjEe * magic * magic;
  final sqrtMagic = math.sqrt(magic);
  final outLat =
      c.lat +
      (dLat * 180.0) /
          ((_gcjA * (1 - _gcjEe)) / (magic * sqrtMagic) * math.pi);
  final outLon =
      c.lon +
      (dLon * 180.0) / (_gcjA / sqrtMagic * math.cos(radLat) * math.pi);
  return Coordinate(outLat, outLon);
}

/// GCJ-02 → WGS-84（迭代反解，误差 < 1e-7 度）。境外直接原样返回。
Coordinate gcj02ToWgs84(Coordinate gcj) {
  if (_outOfChina(gcj)) return gcj;
  var wgs = gcj;
  for (var i = 0; i < 5; i++) {
    final projected = wgs84ToGcj02(wgs);
    wgs = Coordinate(
      wgs.lat - (projected.lat - gcj.lat),
      wgs.lon - (projected.lon - gcj.lon),
    );
  }
  return wgs;
}