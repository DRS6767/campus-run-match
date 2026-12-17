import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/osm_attribution.dart';
import '../domain/campus.dart';

/// 校区地图：OSM 底图 + 校区中心圈 + 集合点 marker + 固定署名。
///
/// 集合点 marker 与集合点列表共用 [Campus.spots]，保证一一对应。
class CampusMap extends StatefulWidget {
  const CampusMap({super.key, required this.campus, this.tileProvider});

  final Campus campus;

  /// 测试注入假瓦片源；正常启动为 null（走 OSM 网络瓦片）。
  final TileProvider? tileProvider;

  @override
  State<CampusMap> createState() => _CampusMapState();
}

class _CampusMapState extends State<CampusMap> {
  /// 复用同一个瓦片源实例，切 tab / 房间刷新时不丢失已下载瓦片缓存。
  late final TileProvider _fallbackTileProvider = NetworkTileProvider();
  Campus? _cachedCampus;
  TileProvider? _cachedTileProvider;
  AppColors? _cachedColors;
  Widget? _cachedMap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final provider = widget.tileProvider ?? _fallbackTileProvider;
    if (_cachedMap != null &&
        identical(widget.campus, _cachedCampus) &&
        identical(provider, _cachedTileProvider) &&
        identical(c, _cachedColors)) {
      return _cachedMap!;
    }
    final campus = widget.campus;
    final center = LatLng(campus.center.lat, campus.center.lon);

    final map = RepaintBoundary(
      child: ClipRRect(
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
                tileProvider: provider,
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
              const OsmAttribution(key: ValueKey('campus-map-attribution')),
            ],
          ),
        ),
      ),
    );
    _cachedCampus = campus;
    _cachedTileProvider = provider;
    _cachedColors = c;
    _cachedMap = map;
    return map;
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
