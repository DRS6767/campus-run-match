import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/app_tokens.dart';
import '../domain/campus.dart';

/// 校区地图：OSM 底图 + 校区中心圈 + 集合点 marker + 固定署名。
///
/// 集合点 marker 与集合点列表共用 [Campus.spots]，保证一一对应。
class CampusMap extends StatelessWidget {
  const CampusMap({super.key, required this.campus, this.tileProvider});

  final Campus campus;

  /// 测试注入假瓦片源；正常启动为 null（走 OSM 网络瓦片）。
  final TileProvider? tileProvider;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final center = LatLng(campus.center.lat, campus.center.lon);

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.l),
      child: SizedBox(
        height: AppConfig.mapHeight,
        child: FlutterMap(
          key: const ValueKey('campus-map'),
          options: MapOptions(
            initialCameraFit: CameraFit.bounds(
              bounds: _fitBounds(campus),
              padding: const EdgeInsets.all(AppSpacing.s3),
              maxZoom: AppConfig.mapFitMaxZoom,
            ),
            minZoom: AppConfig.mapMinZoom.toDouble(),
            maxZoom: AppConfig.mapMaxZoom.toDouble(),
            backgroundColor: c.bgSecondary,
            backgroundGridOptions: null,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
          ),
          children: [
            TileLayer(
              key: const ValueKey('campus-map-tiles'),
              urlTemplate: AppConfig.osmTileUrlTemplate,
              userAgentPackageName: AppConfig.userAgentPackageName,
              tileProvider: tileProvider ?? NetworkTileProvider(),
              maxNativeZoom: AppConfig.osmMaxNativeZoom,
            ),
            CircleLayer(
              key: const ValueKey('campus-map-circle'),
              circles: [
                CircleMarker(
                  point: center,
                  radius: campus.radiusM,
                  useRadiusInMeter: true,
                  color: c.accent.withValues(alpha: 0.12),
                  borderColor: c.accent.withValues(alpha: 0.7),
                  borderStrokeWidth: 1.5,
                ),
              ],
            ),
            MarkerLayer(
              key: const ValueKey('campus-map-markers'),
              markers: [
                for (final spot in campus.spots)
                  Marker(
                    point: LatLng(spot.coordinate.lat, spot.coordinate.lon),
                    width: 32,
                    height: 32,
                    child: Semantics(
                      label: '集合点：${spot.name}',
                      child: Center(
                        child: Container(
                          key: ValueKey('map-spot-${spot.id}'),
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: c.accent,
                            shape: BoxShape.circle,
                            border: Border.all(color: c.bg, width: 3),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.s1),
              child: SimpleAttributionLayer(
                key: const ValueKey('campus-map-attribution'),
                backgroundColor: c.bg.withValues(alpha: 0.92),
                foregroundColor: c.textSecondary,
                builder: (context) => Text(
                  AppConfig.osmAttributionText,
                  style: AppText.caption.copyWith(color: c.textSecondary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 让校区中心圈（按 [Campus.radiusM]）和所有集合点都落在首屏视野内。
LatLngBounds _fitBounds(Campus campus) {
  final latDelta = campus.radiusM / 111320.0;
  final lonDelta =
      campus.radiusM /
      (111320.0 * math.cos(campus.center.lat * math.pi / 180.0));

  var south = campus.center.lat - latDelta;
  var north = campus.center.lat + latDelta;
  var west = campus.center.lon - lonDelta;
  var east = campus.center.lon + lonDelta;

  for (final spot in campus.spots) {
    south = math.min(south, spot.coordinate.lat);
    north = math.max(north, spot.coordinate.lat);
    west = math.min(west, spot.coordinate.lon);
    east = math.max(east, spot.coordinate.lon);
  }

  return LatLngBounds(LatLng(south, west), LatLng(north, east));
}
