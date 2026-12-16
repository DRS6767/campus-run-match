import 'dart:math' as math;

import 'package:campus_run_match/core/geo/geo_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Coordinate', () {
    test('合法坐标判定', () {
      expect(const Coordinate(23.044662, 113.367198).isValid, isTrue);
      expect(const Coordinate(-90, 180).isValid, isTrue);
      expect(const Coordinate(91, 113).isValid, isFalse);
      expect(const Coordinate(23, -181).isValid, isFalse);
      expect(Coordinate(double.nan, 113).isValid, isFalse);
    });
  });

  group('haversineMeters', () {
    test('同一点距离为 0', () {
      const p = Coordinate(23.044662, 113.367198);
      expect(haversineMeters(p, p), 0);
    });

    test('沿经线 1 度约等于 R·π/180', () {
      final d = haversineMeters(const Coordinate(0, 0), const Coordinate(1, 0));
      expect(d, closeTo(earthRadiusMeters * math.pi / 180, 0.01));
      expect(d, closeTo(111195.08, 0.1));
    });

    test('对称性', () {
      const a = Coordinate(23.044662, 113.367198);
      const b = Coordinate(23.055293, 113.374845);
      expect(haversineMeters(a, b), closeTo(haversineMeters(b, a), 1e-9));
    });
  });

  group('GCJ-02 转换', () {
    const gzdx = Coordinate(23.044662, 113.367198);

    test('国内点 WGS-84 → GCJ-02 有几百米偏移', () {
      final gcj = wgs84ToGcj02(gzdx);
      final shift = haversineMeters(gzdx, gcj);
      expect(shift, greaterThan(300));
      expect(shift, lessThan(900));
    });

    test('GCJ-02 → WGS-84 往返误差小于 1 米', () {
      final gcj = wgs84ToGcj02(gzdx);
      final back = gcj02ToWgs84(gcj);
      expect(haversineMeters(gzdx, back), lessThan(1));
    });

    test('境外点原样返回', () {
      const tokyo = Coordinate(35.6762, 139.6503);
      expect(wgs84ToGcj02(tokyo), tokyo);
      expect(gcj02ToWgs84(tokyo), tokyo);
    });
  });
}