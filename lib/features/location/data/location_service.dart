import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/config/app_config.dart';
import '../../../core/geo/geo_utils.dart';
import '../../campus/domain/location_fix.dart';

/// 定位失败原因归一化：页面只认这 4 种，不直接碰 geolocator 的异常类型。
enum LocationFailureKind {
  /// 权限被拒（含永久拒绝）→ 空状态「未开启定位权限 / 去设置」。
  permissionDenied,

  /// 系统定位服务关闭 → 空状态「定位服务已关闭 / 打开设置」。
  serviceDisabled,

  /// 单次定位超时（8 s）→ 空状态「定位失败 / 重试」。
  timeout,

  /// 其它异常 → 空状态「定位失败 / 重试」。
  unknown,
}

@immutable
class LocationException implements Exception {
  const LocationException(this.kind, [this.detail]);

  final LocationFailureKind kind;
  final String? detail;

  @override
  String toString() =>
      'LocationException(${kind.name}${detail == null ? '' : ', $detail'})';
}

/// 定位抽象：页面只依赖它；测试和假数据走 fake 实现。
abstract interface class LocationService {
  /// 取一次当前位置（原始坐标系写在 [LocationFix.coordinateSystem]）。
  Future<LocationFix> getCurrentFix();

  /// 前台定位流：仅在前台记录时订阅；取消订阅即停止定位。
  /// 权限被拒 / 定位关闭等以 [LocationException] 错误事件发出。
  Stream<LocationFix> watchForeground();

  /// 打开本 App 的系统设置页（权限被拒时）。
  Future<bool> openAppSettings();

  /// 打开系统定位设置页（定位服务关闭时）。
  Future<bool> openLocationSettings();
}

/// geolocator 封装的真实实现：权限 → 定位 → 错误归一化。
class GeolocatorLocationService implements LocationService {
  const GeolocatorLocationService({
    this.timeout = const Duration(seconds: 8),
  });

  final Duration timeout;

  @override
  Future<LocationFix> getCurrentFix() async {
    try {
      await _ensureLocationReady();

      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: timeout,
        ),
      );

      return _fixFromPosition(position);
    } on LocationException {
      rethrow;
    } on TimeoutException {
      throw const LocationException(LocationFailureKind.timeout);
    } on LocationServiceDisabledException {
      throw const LocationException(LocationFailureKind.serviceDisabled);
    } on PermissionDeniedException {
      throw const LocationException(LocationFailureKind.permissionDenied);
    } catch (error) {
      throw LocationException(LocationFailureKind.unknown, '$error');
    }
  }

  @override
  Stream<LocationFix> watchForeground() async* {
    try {
      await _ensureLocationReady();
      final stream = Geolocator.getPositionStream(
        locationSettings: _foregroundLocationSettings(),
      );
      await for (final position in stream) {
        yield _fixFromPosition(position);
      }
    } on LocationException {
      rethrow;
    } on TimeoutException {
      throw const LocationException(LocationFailureKind.timeout);
    } on LocationServiceDisabledException {
      throw const LocationException(LocationFailureKind.serviceDisabled);
    } on PermissionDeniedException {
      throw const LocationException(LocationFailureKind.permissionDenied);
    } catch (error) {
      throw LocationException(LocationFailureKind.unknown, '$error');
    }
  }

  Future<void> _ensureLocationReady() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw const LocationException(LocationFailureKind.serviceDisabled);
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever ||
        permission == LocationPermission.unableToDetermine) {
      throw const LocationException(LocationFailureKind.permissionDenied);
    }
  }

  LocationSettings _foregroundLocationSettings() {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: AppConfig.runUpdateDistanceM,
        intervalDuration: AppConfig.runUpdateInterval,
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: AppConfig.runUpdateDistanceM,
    );
  }

  LocationFix _fixFromPosition(Position position) {
    final accuracy = position.accuracy;
    return LocationFix(
      coordinate: Coordinate(position.latitude, position.longitude),
      accuracyM: accuracy.isFinite && accuracy > 0 ? accuracy : 0,
      source: LocationSource.gps,
      at: position.timestamp,
      // 国内 iOS CoreLocation 返回 GCJ-02；Android 原生 GPS 按 WGS-84 处理。
      // 统一在入口标注，matcher / 跑步轨迹使用前转成 WGS-84。
      coordinateSystem: defaultTargetPlatform == TargetPlatform.iOS
          ? CoordinateSystem.gcj02
          : CoordinateSystem.wgs84,
    );
  }

  @override
  Future<bool> openAppSettings() => Geolocator.openAppSettings();

  @override
  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();
}