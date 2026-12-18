import 'dart:convert';
import 'dart:io';

import 'package:campus_run_match/core/geo/geo_utils.dart';
import 'package:campus_run_match/features/run/data/run_repository.dart';
import 'package:campus_run_match/features/run/domain/run_session.dart';
import 'package:flutter_test/flutter_test.dart';

RunSession _session({
  required String id,
  DateTime? startedAt,
  double distanceM = 100.0,
  int durationS = 30,
  List<RunPoint> points = const [],
}) {
  final start = startedAt ?? DateTime.utc(2026, 12, 17, 8, 30);
  return RunSession(
    id: id,
    startedAt: start,
    endedAt: start.add(Duration(seconds: durationS)),
    distanceM: distanceM,
    durationS: durationS,
    avgPaceSPerKm: RunSession.paceSPerKm(
      distanceM: distanceM,
      durationS: durationS,
    ),
    points: points,
  );
}

void main() {
  group('RunSession 模型与格式化', () {
    test('JSON 往返保留 schema_version 1、字段和轨迹点', () {
      final start = DateTime.utc(2026, 12, 17, 8, 30);
      final session = _session(
        id: 'run_roundtrip',
        startedAt: start,
        distanceM: 100.08,
        durationS: 30,
        points: const [
          RunPoint(
            coordinate: Coordinate(23.041452, 113.377235),
            accuracyM: 8.5,
            tMs: 1765950600000,
          ),
          RunPoint(
            coordinate: Coordinate(23.042352, 113.377235),
            accuracyM: 9.0,
            tMs: 1765950610000,
          ),
        ],
      );

      final json = session.toJson();
      expect(json['schema_version'], 1);
      expect(json['id'], 'run_roundtrip');
      expect(json['distance_m'], 100.08);
      expect(json['duration_s'], 30);
      expect(json['avg_pace_s_per_km'], closeTo(299.76, 0.01));

      final decoded = RunSession.fromJson(
        jsonDecode(jsonEncode(json)) as Map<String, dynamic>,
      );
      expect(decoded.id, session.id);
      expect(decoded.startedAt.toUtc(), start);
      expect(decoded.endedAt.toUtc(), start.add(const Duration(seconds: 30)));
      expect(decoded.distanceM, 100.08);
      expect(decoded.durationS, 30);
      expect(decoded.avgPaceSPerKm, closeTo(299.76, 0.01));
      expect(decoded.points, hasLength(2));
      expect(decoded.points.first.coordinate.lat, 23.041452);
      expect(decoded.points.first.coordinate.lon, 113.377235);
      expect(decoded.points.first.accuracyM, 8.5);
      expect(decoded.points.first.tMs, 1765950600000);
    });

    test('拒绝未知 schema_version 与非法数值', () {
      final json = _session(id: 'run_a').toJson();
      expect(
        () => RunSession.fromJson({...json, 'schema_version': 2}),
        throwsFormatException,
      );
      expect(
        () => RunSession.fromJson({...json, 'distance_m': -1}),
        throwsFormatException,
      );
      expect(
        () => RunSession.fromJson({
          ...json,
          'points': [
            {'lat': 23.0, 'lon': 113.0, 'accuracy_m': 5, 't_ms': 1},
            {'lat': 999.0, 'lon': 113.0, 'accuracy_m': 5, 't_ms': 2},
          ],
        }),
        throwsFormatException,
      );
    });

    test('距离 / 时长 / 配速显示：不编造数字', () {
      final session = _session(id: 'run_fmt', distanceM: 100.08, durationS: 30);
      expect(session.formattedDistance, '0.10 km');
      expect(session.formattedDuration, '00:30');
      expect(session.formattedPace, "5'00\"");

      final empty = _session(id: 'run_empty', distanceM: 0, durationS: 0);
      expect(empty.formattedDistance, '0.00 km');
      expect(empty.formattedPace, "--'--\"");

      expect(RunSession.paceSPerKm(distanceM: 0, durationS: 30), 0);
      expect(RunSession.paceSPerKm(distanceM: 1000, durationS: 360), 360);
    });

    test('formatRunDuration 覆盖分钟、跨小时', () {
      expect(formatRunDuration(0), '00:00');
      expect(formatRunDuration(65), '01:05');
      expect(formatRunDuration(3661), '1:01:01');
      expect(formatRunDuration(-5), '00:00');
    });

    test('formatRunPace 四舍五入且进位 60 秒', () {
      expect(formatRunPace(300), "5'00\"");
      expect(formatRunPace(359.6), "6'00\"");
      expect(formatRunPace(300, distanceM: 0), "--'--\"");
      expect(formatRunPace(0, distanceM: 100), "--'--\"");
    });
  });

  group('RunRepository 本地文件存储', () {
    late Directory root;
    late Directory runsDir;
    late RunRepository repository;

    setUp(() {
      root = Directory.systemTemp.createTempSync('campus_run_repo_');
      runsDir = Directory('${root.path}${Platform.pathSeparator}runs');
      repository = RunRepository(directoryProvider: () async => runsDir);
    });

    tearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    test('save 写 runs/<id>.json，list 按 startedAt 倒序', () async {
      final older = _session(
        id: 'run_older',
        startedAt: DateTime.utc(2026, 12, 16, 8),
        distanceM: 500,
        durationS: 180,
      );
      final newer = _session(
        id: 'run_newer',
        startedAt: DateTime.utc(2026, 12, 17, 8),
        distanceM: 1000,
        durationS: 360,
        points: const [
          RunPoint(
            coordinate: Coordinate(23.041452, 113.377235),
            accuracyM: 10,
            tMs: 1,
          ),
        ],
      );

      await repository.save(older);
      await repository.save(newer);

      final file = File(
        '${runsDir.path}${Platform.pathSeparator}run_newer.json',
      );
      expect(file.existsSync(), isTrue);
      final raw = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      expect(raw['schema_version'], 1);
      expect(raw['id'], 'run_newer');
      expect((raw['points'] as List).length, 1);

      final list = await repository.list();
      expect(list.map((s) => s.id).toList(), ['run_newer', 'run_older']);
      expect(list.first.distanceM, 1000);
      expect(list.first.points.single.coordinate.lat, 23.041452);
    });

    test('记录多于一页并发批次时仍全部读取、排序并跳过坏文件和目录', () async {
      await runsDir.create(recursive: true);
      final expectedIds = <String>[];
      for (var i = 0; i < 20; i++) {
        final id = 'run_${i.toString().padLeft(2, '0')}';
        expectedIds.add(id);
        await repository.save(
          _session(
            id: id,
            startedAt: DateTime.utc(2026, 12, 1, 8).add(Duration(hours: i)),
            distanceM: 1000 + i.toDouble(),
            durationS: 300 + i,
          ),
        );
      }
      await File('${runsDir.path}${Platform.pathSeparator}broken.json')
          .writeAsString('{oops');
      await Directory('${runsDir.path}${Platform.pathSeparator}folder.json')
          .create();
      await File('${runsDir.path}${Platform.pathSeparator}ignore.txt')
          .writeAsString('{}');

      final list = await repository.list();
      expect(list, hasLength(20));
      expect(list.map((s) => s.id).toList(), expectedIds.reversed.toList());
      expect(list.first.distanceM, 1019);
    });

    test('轨迹点超过阈值时保存走后台 isolate，大记录仍完整落盘并可读回', () async {
      final points = List<RunPoint>.unmodifiable([
        for (var i = 0; i < 200; i++)
          RunPoint(
            coordinate: Coordinate(23.041452 + i * 0.0001, 113.377235),
            accuracyM: 5,
            tMs: 1765950600000 + i * 1000,
          ),
      ]);
      await repository.save(
        _session(
          id: 'run_big',
          distanceM: 2222,
          durationS: 900,
          points: points,
        ),
      );
      final raw = jsonDecode(
        await File('${runsDir.path}${Platform.pathSeparator}run_big.json')
            .readAsString(),
      ) as Map<String, dynamic>;
      expect((raw['points'] as List), hasLength(200));
      final list = await repository.list();
      expect(list.single.id, 'run_big');
      expect(list.single.points, hasLength(200));
      expect(list.single.points.last.tMs, points.last.tMs);
      expect(list.single.points.last.coordinate.lat, closeTo(23.061352, 1e-9));
    });

    test('损坏文件跳过，不影响其它记录；delete 删除单条；clear 清空目录', () async {
      final keep = _session(
        id: 'run_keep',
        startedAt: DateTime.utc(2026, 12, 17, 8),
      );
      final drop = _session(
        id: 'run_drop',
        startedAt: DateTime.utc(2026, 12, 16, 8),
      );
      await repository.save(keep);
      await repository.save(drop);
      await File('${runsDir.path}${Platform.pathSeparator}broken.json')
          .writeAsString('{not json');

      expect((await repository.list()).map((s) => s.id), [
        'run_keep',
        'run_drop',
      ]);

      await repository.delete('run_drop');
      expect((await repository.list()).map((s) => s.id), ['run_keep']);

      await repository.clear();
      expect(runsDir.existsSync(), isFalse);
      expect(await repository.list(), isEmpty);
    });

    test('目录不存在时 list/delete/clear 都安全', () async {
      expect(await repository.list(), isEmpty);
      await repository.delete('run_none');
      await repository.clear();
    });

    test('非法 id 直接拒绝，防止路径穿越', () async {
      await expectLater(
        repository.save(_session(id: '../evil')),
        throwsArgumentError,
      );
      await expectLater(repository.delete('a/b'), throwsArgumentError);
    });
  });
}
