import 'package:campus_run_match/core/geo/geo_utils.dart';
import 'package:campus_run_match/features/campus/data/campus_repository.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/campus/domain/campus_matcher.dart';
import 'package:campus_run_match/features/campus/domain/location_fix.dart';
import 'package:flutter_test/flutter_test.dart';

LocationFix _fixAt(
  Coordinate coordinate, {
  double accuracyM = 20,
  LocationSource source = LocationSource.gps,
  CoordinateSystem coordinateSystem = CoordinateSystem.wgs84,
}) {
  return LocationFix(
    coordinate: coordinate,
    accuracyM: accuracyM,
    source: source,
    at: DateTime.utc(2026, 12, 17, 8),
    coordinateSystem: coordinateSystem,
  );
}

Campus _campus({
  required String id,
  required String school,
  required Coordinate center,
  double radiusM = 500,
  CampusStatus status = CampusStatus.pending,
}) {
  return Campus(
    id: id,
    school: school,
    campusName: '主校区',
    province: '广东省',
    city: '广州市',
    district: '番禺区',
    center: center,
    radiusM: radiusM,
    status: status,
    source: const CampusSource(type: CampusSourceType.sample),
  );
}

List<String> _ids(CampusMatchResult result) =>
    result.candidates.map((c) => c.campus.id).toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const matcher = CampusMatcher();
  late List<Campus> campuses;
  late Campus gzdx;
  late Campus gafa;
  late Campus scnu;
  late Campus gdut;

  setUpAll(() async {
    final dataset = await const CampusRepository().loadBundled();
    campuses = dataset.campuses;
    gzdx = campuses.firstWhere((c) => c.id == 'gzdx-dxc');
    gafa = campuses.firstWhere((c) => c.id == 'gafa-dxc');
    scnu = campuses.firstWhere((c) => c.id == 'scnu-dxc');
    gdut = campuses.firstWhere((c) => c.id == 'gdut-dxc');
  });

  group('内置数据 + 真实位置（广州大学城）', () {
    test('广州大学中心：主候选广大，备选华师、广美，广工超 1000m 不进候选', () {
      final result = matcher.match(
        fix: _fixAt(gzdx.center),
        campuses: campuses,
      );

      expect(result.lowConfidence, isFalse);
      expect(result.accuracyM, 20);
      expect(_ids(result), ['gzdx-dxc', 'scnu-dxc', 'gafa-dxc']);
      expect(_ids(result), isNot(contains(gdut.id)));

      final first = result.candidates.first;
      expect(first.tier, CandidateTier.primary);
      expect(first.edgeDistanceM, closeTo(0, 0.01));
      expect(first.score, first.edgeDistanceM);

      // edge = 中心距 − 对方 radius_m。
      expect(result.candidates[1].edgeDistanceM, closeTo(718, 3)); // 华师
      expect(result.candidates[2].edgeDistanceM, closeTo(787, 3)); // 广美

      for (final c in result.candidates.skip(1)) {
        expect(c.tier, CandidateTier.alternate);
        expect(c.edgeDistanceM, greaterThan(300));
        expect(c.edgeDistanceM, lessThanOrEqualTo(1000));
      }
    });

    test('广美中心：广美与相邻的广工同为主候选，广大、华师为备选', () {
      final result = matcher.match(
        fix: _fixAt(gafa.center),
        campuses: campuses,
      );

      expect(_ids(result), ['gafa-dxc', 'gdut-dxc', 'gzdx-dxc', 'scnu-dxc']);
      expect(result.candidates[0].tier, CandidateTier.primary);
      // 广工 edge ≈ 233m ≤ max(300, 20)，相邻校区同为高置信主候选。
      expect(result.candidates[1].tier, CandidateTier.primary);
      expect(result.candidates[2].tier, CandidateTier.alternate);
      expect(result.candidates[3].tier, CandidateTier.alternate);

      expect(result.candidates[1].edgeDistanceM, closeTo(233, 3)); // 广工
      expect(result.candidates[2].edgeDistanceM, closeTo(437, 3)); // 广大
      expect(result.candidates[3].edgeDistanceM, closeTo(858, 3)); // 华师
    });

    test('广工中心：主候选广工，大学城相邻校区（中大东校园 / 华工 / 广美）为备选', () {
      final result = matcher.match(
        fix: _fixAt(gdut.center),
        campuses: campuses,
      );

      expect(_ids(result), ['gdut-dxc', 'sysu-dxc', 'scut-dxc', 'gafa-dxc']);
      expect(result.candidates.first.tier, CandidateTier.primary);
      for (final candidate in result.candidates.skip(1)) {
        expect(candidate.tier, CandidateTier.alternate);
      }
      expect(result.candidates[3].edgeDistanceM, closeTo(783, 3));
    });

    test('华师中心：主候选华师，备选广大；广美、广工超 1000m 不进候选', () {
      final result = matcher.match(
        fix: _fixAt(scnu.center),
        campuses: campuses,
      );

      expect(_ids(result), ['scnu-dxc', 'gzdx-dxc']);
      expect(result.candidates.first.tier, CandidateTier.primary);
      expect(result.candidates[1].tier, CandidateTier.alternate);
    });

    test('上次手动确认的校区在候选内时加 200m 权重，排序前移', () {
      final result = matcher.match(
        fix: _fixAt(gzdx.center),
        campuses: campuses,
        rememberedCampusId: 'gafa-dxc',
      );

      // 原本华师(718) 在 广美(787) 前面；广美带记忆加权后 787-200=587 反超。
      expect(_ids(result), ['gzdx-dxc', 'gafa-dxc', 'scnu-dxc']);
      final gafaCandidate = result.candidates[1];
      expect(gafaCandidate.isRemembered, isTrue);
      expect(
        gafaCandidate.score,
        closeTo(gafaCandidate.edgeDistanceM - 200, 1e-9),
      );
      expect(result.candidates[2].isRemembered, isFalse);
      expect(result.candidates[2].score, result.candidates[2].edgeDistanceM);
      // 记忆加权不改变主 / 备选分档。
      expect(gafaCandidate.tier, CandidateTier.alternate);
    });

    test('低置信（精度 > 200m）仍照常列出全部候选', () {
      final result = matcher.match(
        fix: _fixAt(gafa.center, accuracyM: 250),
        campuses: campuses,
      );

      expect(result.lowConfidence, isTrue);
      expect(result.accuracyM, 250);
      expect(_ids(result), ['gafa-dxc', 'gdut-dxc', 'gzdx-dxc', 'scnu-dxc']);
    });

    test('GCJ-02 定位先转 WGS-84 再打分', () {
      final gcj = wgs84ToGcj02(gafa.center);
      final result = matcher.match(
        fix: _fixAt(
          gcj,
          coordinateSystem: CoordinateSystem.gcj02,
          source: LocationSource.fused,
        ),
        campuses: campuses,
      );

      expect(result.candidates.first.campus.id, 'gafa-dxc');
      expect(result.candidates.first.edgeDistanceM, lessThan(5));
    });

    test('候选列表不可修改，结果里没有“已选中”字段', () {
      final result = matcher.match(
        fix: _fixAt(gafa.center),
        campuses: campuses,
      );

      expect(
        () => result.candidates.add(result.candidates.first),
        throwsUnsupportedError,
      );
    });
  });

  group('合成数据（边界 / 确定性）', () {
    const fixPoint = Coordinate(23.0, 113.0);

    test('超过 1000m 的校区不进候选，rejected 校区被跳过', () {
      final near = _campus(
        id: 'near',
        school: '近校',
        center: const Coordinate(23.001, 113.0), // ≈111m
      );
      final far = _campus(
        id: 'far',
        school: '远校',
        center: const Coordinate(23.009, 113.0), // ≈1001m，radius 100 → edge≈900
        radiusM: 100,
      );
      final tooFar = _campus(
        id: 'too-far',
        school: '超远校',
        center: const Coordinate(23.03, 113.0), // ≈3335m，edge≈3235
        radiusM: 100,
      );
      final rejected = _campus(
        id: 'rejected',
        school: '被拒校',
        center: fixPoint,
        status: CampusStatus.rejected,
      );

      final result = matcher.match(
        fix: _fixAt(fixPoint),
        campuses: [rejected, tooFar, far, near],
      );

      expect(_ids(result), ['near', 'far']);
      expect(result.candidates.first.tier, CandidateTier.primary);
      expect(result.candidates.last.tier, CandidateTier.alternate);
    });

    test('同分时按校区名（displayName）升序，结果与输入顺序无关', () {
      // 同一纬度上对称的经度偏移：到 fix 距离相等、半径相同 → 同分。
      final a = _campus(
        id: 'b-id',
        school: 'A大学',
        center: const Coordinate(23.0, 113.005),
      );
      final b = _campus(
        id: 'a-id',
        school: 'B大学',
        center: const Coordinate(23.0, 112.995),
      );

      final r1 = matcher.match(fix: _fixAt(fixPoint), campuses: [a, b]);
      final r2 = matcher.match(fix: _fixAt(fixPoint), campuses: [b, a]);

      expect(r1.candidates[0].score, r1.candidates[1].score);
      expect(_ids(r1), ['b-id', 'a-id']); // A大学 在前
      expect(_ids(r2), _ids(r1));
    });

    test('同分同名时按校区 id 升序', () {
      final z = _campus(
        id: 'z',
        school: 'A大学',
        center: fixPoint,
        radiusM: 400,
      );
      final a = _campus(
        id: 'a',
        school: 'A大学',
        center: fixPoint,
        radiusM: 400,
      );

      final result = matcher.match(fix: _fixAt(fixPoint), campuses: [z, a]);

      expect(_ids(result), ['a', 'z']);
    });

    test('精度越大 reach 越大：高精度时备选，低精度时升为主候选', () {
      // 中心距约 1112m，半径 200 → edge ≈ 912m。
      final c = _campus(
        id: 'x',
        school: 'X大学',
        center: const Coordinate(23.01, 113.0),
        radiusM: 200,
      );

      final accurate = matcher.match(
        fix: _fixAt(fixPoint, accuracyM: 30),
        campuses: [c],
      );
      expect(accurate.candidates.single.tier, CandidateTier.alternate);
      expect(accurate.lowConfidence, isFalse);

      final blurry = matcher.match(
        fix: _fixAt(fixPoint, accuracyM: 950),
        campuses: [c],
      );
      expect(blurry.candidates.single.tier, CandidateTier.primary);
      expect(blurry.lowConfidence, isTrue);
    });

    test('记忆加权只作用于候选列表内：超过 1000m 的 remembered 仍不进候选', () {
      final tooFar = _campus(
        id: 'remembered-far',
        school: '远校',
        center: const Coordinate(23.03, 113.0),
        radiusM: 100,
      );
      final near = _campus(
        id: 'near',
        school: '近校',
        center: const Coordinate(23.001, 113.0),
        radiusM: 100,
      );

      final result = matcher.match(
        fix: _fixAt(fixPoint),
        campuses: [tooFar, near],
        rememberedCampusId: 'remembered-far',
      );

      expect(_ids(result), ['near']);
    });

    test('location fix 归一化：WGS-84 不动，GCJ-02 转回', () {
      const wgs = Coordinate(23.0, 113.0);
      final gcj = wgs84ToGcj02(wgs);

      final fix = _fixAt(gcj, coordinateSystem: CoordinateSystem.gcj02);
      final normalized = fix.normalized();
      expect(normalized.coordinateSystem, CoordinateSystem.wgs84);
      expect(haversineMeters(normalized.coordinate, wgs), lessThan(1));
      expect(normalized.accuracyM, fix.accuracyM);
      expect(normalized.source, fix.source);
      expect(normalized.at, fix.at);

      final alreadyWgs = _fixAt(wgs);
      expect(identical(alreadyWgs.normalized(), alreadyWgs), isTrue);
    });
  });
}