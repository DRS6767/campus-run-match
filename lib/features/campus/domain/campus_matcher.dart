import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../core/geo/geo_utils.dart';
import 'campus.dart';
import 'location_fix.dart';

/// 候选分档：主候选 / 备选（超出 1000 m 的完全不进候选，只能搜索）。
enum CandidateTier { primary, alternate }

@immutable
class CampusCandidate {
  const CampusCandidate({
    required this.campus,
    required this.edgeDistanceM,
    required this.centerDistanceM,
    required this.tier,
    required this.isRemembered,
    required this.score,
  });

  final Campus campus;

  /// 到校区边缘的距离：max(0, 到中心距离 − radius_m)。
  final double edgeDistanceM;

  /// 到校区中心的直线距离。
  final double centerDistanceM;

  final CandidateTier tier;

  /// 是否是用户上次手动确认过的校区。
  final bool isRemembered;

  /// 排序分：edgeDistanceM − memoryBonus。越小越靠前。
  final double score;
}

@immutable
class CampusMatchResult {
  const CampusMatchResult({
    required this.candidates,
    required this.lowConfidence,
    required this.accuracyM,
  });

  /// 按 score 升序排好；永不自动选中任何一项。
  final List<CampusCandidate> candidates;

  final bool lowConfidence;
  final double accuracyM;

  bool get hasCandidates => candidates.isNotEmpty;
}

/// 校区打分（docs/v1-blueprint.md §4.3）：纯函数，不碰 IO，不碰 UI。
class CampusMatcher {
  const CampusMatcher({
    this.primaryFloorM = 300,
    this.maxCandidateDistanceM = 1000,
    this.memoryBonusM = 200,
  });

  /// 主候选的距离下限：edge ≤ max(primaryFloorM, accuracyM)。
  final double primaryFloorM;

  /// 候选最大边缘距离（备选上限）。
  final double maxCandidateDistanceM;

  /// 上次手动确认的校区在候选内时的排序加权。
  final double memoryBonusM;

  CampusMatchResult match({
    required LocationFix fix,
    required List<Campus> campuses,
    String? rememberedCampusId,
  }) {
    final normalized = fix.normalized();
    final accuracyM = normalized.accuracyM;
    final reach = math.max(primaryFloorM, accuracyM);

    final candidates = <CampusCandidate>[];
    for (final campus in campuses) {
      if (campus.status == CampusStatus.rejected) continue;

      final centerDistanceM = haversineMeters(
        normalized.coordinate,
        campus.center,
      );
      final edgeDistanceM = math.max(0.0, centerDistanceM - campus.radiusM);
      if (edgeDistanceM > maxCandidateDistanceM) continue;

      final remembered =
          rememberedCampusId != null && campus.id == rememberedCampusId;
      final tier = edgeDistanceM <= reach
          ? CandidateTier.primary
          : CandidateTier.alternate;
      final score = edgeDistanceM - (remembered ? memoryBonusM : 0.0);

      candidates.add(
        CampusCandidate(
          campus: campus,
          edgeDistanceM: edgeDistanceM,
          centerDistanceM: centerDistanceM,
          tier: tier,
          isRemembered: remembered,
          score: score,
        ),
      );
    }

    candidates.sort((a, b) {
      final byScore = a.score.compareTo(b.score);
      if (byScore != 0) return byScore;
      final byName = a.campus.displayName.compareTo(b.campus.displayName);
      if (byName != 0) return byName;
      return a.campus.id.compareTo(b.campus.id);
    });

    return CampusMatchResult(
      candidates: List.unmodifiable(candidates),
      lowConfidence: normalized.isLowAccuracy,
      accuracyM: accuracyM,
    );
  }
}