import 'run_session.dart';

/// 按累计距离切出完整 1 公里分段：每次传入一段新增距离与该点累计有效用时，
/// 跨越整公里时按位移比例插值出该公里用时（暂停期间不计时）。
class RunSplitAccumulator {
  RunSplitAccumulator({this.kmMeters = 1000})
    : assert(kmMeters > 0, 'kmMeters 必须大于 0');

  final double kmMeters;
  final List<RunSplit> _splits = <RunSplit>[];
  double _distanceM = 0;
  double _lastElapsedS = 0;
  double _lastBoundaryElapsedS = 0;

  List<RunSplit> get splits => List.unmodifiable(_splits);

  double get distanceM => _distanceM;

  /// 暂停或跨段起点只推进有效用时，不累计距离。
  void syncElapsed(int elapsedS) {
    if (elapsedS > _lastElapsedS) _lastElapsedS = elapsedS.toDouble();
  }

  /// 累计一段有效位移；无效距离或非正时间增量会被安全忽略。
  void addSegment({required double deltaM, required int elapsedS}) {
    final endElapsed = elapsedS < _lastElapsedS
        ? _lastElapsedS
        : elapsedS.toDouble();
    if (!deltaM.isFinite || deltaM <= 0) {
      _lastElapsedS = endElapsed;
      return;
    }
    final startElapsed = _lastElapsedS;
    final prevDistance = _distanceM;
    final nextDistance = prevDistance + deltaM;
    while ((_splits.length + 1) * kmMeters <= nextDistance + 1e-9) {
      final boundary = (_splits.length + 1) * kmMeters;
      final fraction = ((boundary - prevDistance) / deltaM).clamp(0.0, 1.0);
      final boundaryElapsed =
          startElapsed + (endElapsed - startElapsed) * fraction;
      final duration = (boundaryElapsed - _lastBoundaryElapsedS).round();
      _splits.add(
        RunSplit(
          index: _splits.length + 1,
          durationS: duration < 0 ? 0 : duration,
        ),
      );
      _lastBoundaryElapsedS = boundaryElapsed;
    }
    _distanceM = nextDistance;
    _lastElapsedS = endElapsed;
  }
}
