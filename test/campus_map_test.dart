import 'dart:io';

import 'package:campus_run_match/core/config/app_config.dart';
import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/application/campus_selection_controller.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/campus/presentation/campus_home_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingTileProvider extends TileProvider {
  final List<String> requestedUrls = <String>[];

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    requestedUrls.add(getTileUrl(coordinates, options));
    return MemoryImage(TileProvider.transparentImage);
  }
}

Future<_RecordingTileProvider> _pumpHome(
  WidgetTester tester,
  Campus campus,
) async {
  final provider = _RecordingTileProvider();
  final controller = CampusSelectionController();
  addTearDown(controller.dispose);

  await tester.pumpWidget(
    CupertinoApp(
      theme: AppTheme.light(),
      home: CampusHomePage(
        campus: campus,
        controller: controller,
        tileProvider: provider,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return provider;
}

void main() {
  final dataset = CampusDataset.decode(
    File('assets/data/campuses.json').readAsStringSync(),
  );

  testWidgets('校区主页：OSM 底图模板 + 瓦片请求 + attribution 固定可见', (tester) async {
    final campus = dataset.campuses.firstWhere((c) => c.id == 'gzdx-dxc');
    final provider = await _pumpHome(tester, campus);

    expect(find.byKey(const ValueKey('campus-map')), findsOneWidget);
    expect(find.byType(TileLayer), findsOneWidget);
    final tileLayer = tester.widget<TileLayer>(find.byType(TileLayer));
    expect(tileLayer.urlTemplate, AppConfig.osmTileUrlTemplate);
    expect(
      tileLayer.tileProvider.headers['User-Agent'],
      'flutter_map (${AppConfig.userAgentPackageName})',
    );

    // 假瓦片源确实收到了按配置模板拼出来的瓦片 URL。
    expect(provider.requestedUrls, isNotEmpty);
    final expectedPrefix = AppConfig.osmTileUrlTemplate.split('/{z}').first;
    for (final url in provider.requestedUrls) {
      expect(url, startsWith('$expectedPrefix/'));
      expect(url, endsWith('.png'));
    }

    // 署名固定显示，不折叠。
    expect(find.text('© OpenStreetMap contributors (ODbL)'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('campus-map-attribution')),
      findsOneWidget,
    );
  });

  testWidgets('中心圈按校区 center + radiusM 绘制', (tester) async {
    final campus = dataset.campuses.firstWhere((c) => c.id == 'gdut-dxc');
    await _pumpHome(tester, campus);

    final circleLayer = tester.widget<CircleLayer>(
      find.byKey(const ValueKey('campus-map-circle')),
    );
    final circle = circleLayer.circles.single;
    expect(circle.useRadiusInMeter, isTrue);
    expect(circle.radius, campus.radiusM);
    expect(circle.point.latitude, campus.center.lat);
    expect(circle.point.longitude, campus.center.lon);
  });

  for (final campus in dataset.campuses) {
    testWidgets('${campus.id}：marker 与集合点列表一致', (tester) async {
      expect(campus.spots, isNotEmpty);
      await _pumpHome(tester, campus);

      final markerLayer = tester.widget<MarkerLayer>(
        find.byKey(const ValueKey('campus-map-markers')),
      );
      expect(markerLayer.markers, hasLength(campus.spots.length));

      for (var i = 0; i < campus.spots.length; i++) {
        final spot = campus.spots[i];
        final marker = markerLayer.markers[i];
        expect(marker.point.latitude, spot.coordinate.lat);
        expect(marker.point.longitude, spot.coordinate.lon);

        expect(
          find.byKey(ValueKey('map-spot-${spot.id}')),
          findsOneWidget,
          reason: '${spot.id} 的 marker 应在地图上',
        );
        expect(
          find.byKey(ValueKey('spot-row-${spot.id}')),
          findsOneWidget,
          reason: '${spot.id} 的集合点行应出现在列表里',
        );
        expect(find.text('· ${spot.name}'), findsOneWidget);
      }

      // 地图上 marker 总数与列表行总数一致。
      expect(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('map-spot-'),
        ),
        findsNWidgets(campus.spots.length),
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('spot-row-'),
        ),
        findsNWidgets(campus.spots.length),
      );
    });
  }

  testWidgets('没有集合点时：地图照常显示，列表给出空状态', (tester) async {
    final source = dataset.campuses.first;
    final campus = Campus(
      id: source.id,
      school: source.school,
      campusName: source.campusName,
      province: source.province,
      city: source.city,
      district: source.district,
      center: source.center,
      radiusM: source.radiusM,
      status: source.status,
      source: source.source,
      spots: const <MeetingSpot>[],
    );
    await _pumpHome(tester, campus);

    expect(find.byKey(const ValueKey('campus-map')), findsOneWidget);
    expect(find.text('© OpenStreetMap contributors (ODbL)'), findsOneWidget);
    final markerLayer = tester.widget<MarkerLayer>(
      find.byKey(const ValueKey('campus-map-markers')),
    );
    expect(markerLayer.markers, isEmpty);
    expect(find.text('这个校区还没有集合点。'), findsOneWidget);
  });
}
