import 'dart:io';

import 'package:campus_run_match/core/geo/geo_utils.dart';
import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/run/application/run_list_controller.dart';
import 'package:campus_run_match/features/run/data/run_gpx_exporter.dart';
import 'package:campus_run_match/features/run/data/run_repository.dart';
import 'package:campus_run_match/features/run/domain/gpx.dart';
import 'package:campus_run_match/features/run/domain/run_session.dart';
import 'package:campus_run_match/features/run/presentation/run_detail_page.dart';
import 'package:campus_run_match/features/run/presentation/run_list_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class _FakeGpxExporter implements GpxExporter {
  _FakeGpxExporter({this.throws = false});

  final bool throws;
  final List<RunSession> exported = [];
  Rect? lastOrigin;

  @override
  Future<void> export(RunSession session, {Rect? sharePositionOrigin}) async {
    exported.add(session);
    lastOrigin = sharePositionOrigin;
    if (throws) throw StateError('share failed');
  }
}

class _SeededRunRepository extends RunRepository {
  _SeededRunRepository(this.sessions)
    : super(directoryProvider: () async => Directory.systemTemp);

  final List<RunSession> sessions;

  @override
  Future<List<RunSession>> list() async {
    return [...sessions]..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  }
}

RunSession _session({String id = 'run-1', List<RunPoint>? points}) {
  final startedAt = DateTime.utc(2026, 12, 17, 0, 30);
  return RunSession(
    id: id,
    startedAt: startedAt,
    endedAt: startedAt.add(const Duration(seconds: 360)),
    distanceM: 1000,
    durationS: 360,
    avgPaceSPerKm: 360,
    points:
        points ??
        [
          RunPoint(
            coordinate: const Coordinate(23.0392, 113.3845),
            accuracyM: 8,
            tMs: startedAt.millisecondsSinceEpoch,
          ),
          RunPoint(
            coordinate: const Coordinate(23.03965, 113.3845),
            accuracyM: 7,
            tMs: startedAt.millisecondsSinceEpoch + 5000,
          ),
          RunPoint(
            coordinate: const Coordinate(23.0401, 113.3846),
            accuracyM: 6,
            tMs: startedAt.millisecondsSinceEpoch + 10000,
          ),
        ],
  );
}

Future<void> _pumpDetail(
  WidgetTester tester,
  RunSession session,
  _FakeGpxExporter exporter,
) async {
  await tester.pumpWidget(
    CupertinoApp(
      theme: AppTheme.light(),
      home: RunDetailPage(
        session: session,
        tileProvider: _FakeTileProvider(),
        exporter: exporter,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data!;

void main() {
  group('GPX 生成', () {
    test('输出 GPX 1.1 头部、轨迹点、WGS-84 坐标与 UTC 时间', () {
      final session = _session();
      final gpx = buildRunGpx(session);

      expect(gpx, startsWith('<?xml version="1.0" encoding="UTF-8"?>\n'));
      expect(gpx, contains('<gpx version="1.1" creator="campus-run-match"'));
      expect(gpx, contains('xmlns="http://www.topografix.com/GPX/1/1"'));
      expect(gpx, contains('<metadata>'));
      expect(gpx, contains('<time>2026-12-17T00:30:00.000Z</time>'));
      expect(gpx, contains('<trk>'));
      expect(gpx, contains('<type>running</type>'));
      expect(
        gpx,
        contains(
          '      <trkpt lat="23.039200" lon="113.384500">\n'
          '        <time>2026-12-17T00:30:00.000Z</time>\n'
          '      </trkpt>',
        ),
      );
      expect(gpx, contains('lat="23.040100" lon="113.384600"'));
      expect(gpx, contains('<time>2026-12-17T00:30:10.000Z</time>'));
      expect('<trkpt '.allMatches(gpx).length, 3);
      expect(gpx, endsWith('</gpx>\n'));
    });

    test('没有轨迹点时仍输出合法 GPX，不补造轨迹点', () {
      final gpx = buildRunGpx(_session(points: const []));
      expect(gpx, contains('<trkseg>'));
      expect(gpx, contains('</trkseg>'));
      expect(gpx, isNot(contains('<trkpt')));
    });

    test('特殊字符会做 XML 转义，文件名做安全处理', () {
      final session = _session(id: 'run<1>&"A\'', points: const []);
      final gpx = buildRunGpx(session);
      expect(gpx, contains('<name>跑步记录 run&lt;1&gt;&amp;&quot;A&apos;</name>'));
      expect(gpx, isNot(contains('run<1>')));
      expect(gpxFileName(session), 'run_run_1_A_.gpx');
      expect(gpxFileName(_session(id: 'abc_123-OK')), 'run_abc_123-OK.gpx');
      expect(escapeXml('&<>"\''), '&amp;&lt;&gt;&quot;&apos;');
    });

    test('GPX 文件写入：大轨迹点记录走后台 isolate 并完整写出所有 trkpt', () async {
      final root = await Directory.systemTemp.createTemp('run_gpx_export_');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });
      final startedAt = DateTime.utc(2026, 12, 17, 0, 30);
      final points = [
        for (var i = 0; i < 200; i++)
          RunPoint(
            coordinate: Coordinate(23.0392 + i * 0.0001, 113.3845),
            accuracyM: 8,
            tMs: startedAt.millisecondsSinceEpoch + i * 5000,
          ),
      ];
      final session = _session(id: 'run_gpx_big', points: points);
      final file = await writeRunGpxExport(root, session);

      expect(file.existsSync(), isTrue);
      expect(file.path, contains('${Platform.pathSeparator}exports'));
      expect(file.path.endsWith('run_run_gpx_big.gpx'), isTrue);
      final xml = await file.readAsString();
      expect('<trkpt '.allMatches(xml).length, 200);
      expect(xml, startsWith('<?xml version="1.0" encoding="UTF-8"?>\n'));
      expect(xml.trimRight(), endsWith('</gpx>'));
    });
  });

  testWidgets('详情页显示日期 / 三项数据 / 轨迹地图，点击导出调用导出器', (tester) async {
    final exporter = _FakeGpxExporter();
    await _pumpDetail(tester, _session(), exporter);

    expect(find.byKey(const ValueKey('run-detail-date')), findsOneWidget);
    expect(_textOf(tester, 'run-detail-distance'), '1.00 km');
    expect(_textOf(tester, 'run-detail-duration'), '06:00');
    expect(_textOf(tester, 'run-detail-pace'), '6\'00"');
    expect(_textOf(tester, 'run-detail-point-count'), '轨迹点 3 个');
    expect(find.byKey(const ValueKey('run-detail-map')), findsOneWidget);
    expect(find.byKey(const ValueKey('run-detail-polyline')), findsOneWidget);
    expect(find.text('© OpenStreetMap contributors (ODbL)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('export-gpx-button')));
    await tester.pumpAndSettle();

    expect(exporter.exported, hasLength(1));
    expect(exporter.exported.single.id, 'run-1');
    expect(exporter.lastOrigin, isNotNull);
    expect(buildRunGpx(exporter.exported.single), contains('<trkpt '));
  });

  testWidgets('没有轨迹点时显示占位，导出按钮不可用', (tester) async {
    final exporter = _FakeGpxExporter();
    await _pumpDetail(tester, _session(points: const []), exporter);

    expect(find.byKey(const ValueKey('run-detail-no-track')), findsOneWidget);
    expect(find.text('这次记录没有轨迹点'), findsOneWidget);
    expect(_textOf(tester, 'run-detail-point-count'), '轨迹点 0 个');
    expect(_textOf(tester, 'run-detail-export-hint'), '没有轨迹点，无法导出 GPX。');
    expect(find.byKey(const ValueKey('run-detail-map')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('export-gpx-button')));
    await tester.pumpAndSettle();
    expect(exporter.exported, isEmpty);
  });

  testWidgets('导出失败弹提示，不崩溃', (tester) async {
    final exporter = _FakeGpxExporter(throws: true);
    await _pumpDetail(tester, _session(), exporter);

    await tester.tap(find.byKey(const ValueKey('export-gpx-button')));
    await tester.pumpAndSettle();

    expect(exporter.exported, hasLength(1));
    expect(find.text('导出失败'), findsOneWidget);
    expect(find.text('没有生成 GPX，请再试一次。'), findsOneWidget);

    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.text('导出失败'), findsNothing);
  });

  testWidgets('记录列表点击一条记录进入详情并可导出 GPX', (tester) async {
    final exporter = _FakeGpxExporter();
    final controller = RunListController(
      repository: _SeededRunRepository([_session(id: 'r-detail')]),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RunListPage(
          controller: controller,
          tileProvider: _FakeTileProvider(),
          gpxExporter: exporter,
          clock: () => DateTime(2026, 12, 17, 18),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('左滑记录可删除，点击查看详情'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('左滑记录可删除，点击查看详情'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('run-detail-open-r-detail')));
    await tester.pumpAndSettle();

    expect(find.text('跑步记录'), findsOneWidget);
    expect(_textOf(tester, 'run-detail-distance'), '1.00 km');
    expect(_textOf(tester, 'run-detail-point-count'), '轨迹点 3 个');

    await tester.tap(find.byKey(const ValueKey('export-gpx-button')));
    await tester.pumpAndSettle();
    expect(exporter.exported, hasLength(1));
    expect(exporter.exported.single.id, 'r-detail');
  });
}
