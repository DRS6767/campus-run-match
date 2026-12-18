import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../../core/config/app_config.dart';
import '../../../core/geo/geo_utils.dart';
import '../../campus/domain/location_fix.dart';
import '../../location/data/location_service.dart';
import '../domain/run_insights.dart';
import '../domain/run_session.dart';
import '../domain/run_split_accumulator.dart';
import 'run_list_controller.dart';

enum RunTrackingStatus { starting, running, paused, failed, finished }

/// 跑步记录状态机：前台定位流 → 过滤抖动 → 累计距离 / 时长 / 配速 → 保存。
class RunTrackingController extends ChangeNotifier {
  RunTrackingController({
    this.minPointDistanceM = AppConfig.runMinPointDistanceM,
    this.maxAccuracyM = AppConfig.runMaxAccuracyM,
  });

  /// 相邻点位移小于这个值视为 GPS 抖动，不累计距离。
  final double minPointDistanceM;

  /// 精度差于这个值（米）的点直接丢弃。
  final double maxAccuracyM;

  StreamSubscription<LocationFix>? _subscription;
  Timer? _timer;
  RunTrackingStatus _status = RunTrackingStatus.starting;
  LocationFailureKind? _failureKind;
  final List<RunPoint> _points = <RunPoint>[];
  late final UnmodifiableListView<RunPoint> _pointsView =
      UnmodifiableListView<RunPoint>(_points);
  double _distanceM = 0;
  int _durationS = 0;
  DateTime? _startedAt;
  Coordinate? _lastAccepted;
  bool _breakSegment = false;
  bool _saving = false;
  RunSplitAccumulator _splitAccumulator = RunSplitAccumulator();

  RunTrackingStatus get status => _status;
  LocationFailureKind? get failureKind => _failureKind;
  List<RunPoint> get points => _pointsView;
  double get distanceM => _distanceM;
  int get durationS => _durationS;
  List<RunSplit> get splits => _splitAccumulator.splits;
  SplitComparison? get latestSplitComparison =>
      _splitAccumulator.latestComparison;

  double get avgPaceSPerKm =>
      RunSession.paceSPerKm(distanceM: _distanceM, durationS: _durationS);

  bool get isActive =>
      _status == RunTrackingStatus.starting ||
      _status == RunTrackingStatus.running ||
      _status == RunTrackingStatus.paused;

  bool get isSaving => _saving;

  /// 开始（或失败后重试）：订阅前台定位流；第一个有效点到达后才开始计时。
  void start(LocationService service) {
    _cancelResources();
    _status = RunTrackingStatus.starting;
    _failureKind = null;
    _points.clear();
    _distanceM = 0;
    _durationS = 0;
    _startedAt = null;
    _lastAccepted = null;
    _breakSegment = false;
    _saving = false;
    _splitAccumulator = RunSplitAccumulator();
    notifyListeners();

    _subscription = service.watchForeground().listen(
      _onFix,
      onError: _onError,
      cancelOnError: true,
    );
  }

  void _onFix(LocationFix raw) {
    if (_status != RunTrackingStatus.starting &&
        _status != RunTrackingStatus.running) {
      return;
    }
    final fix = raw.normalized();
    if (!fix.coordinate.isValid) return;
    if (fix.accuracyM > maxAccuracyM) return;

    if (_status == RunTrackingStatus.starting) {
      _status = RunTrackingStatus.running;
      _startedAt = fix.at.toUtc();
      _startTimer();
    }

    final point = RunPoint(
      coordinate: fix.coordinate,
      accuracyM: fix.accuracyM,
      tMs: fix.at.toUtc().millisecondsSinceEpoch,
    );
    final last = _lastAccepted;
    if (last == null) {
      _points.add(point);
      _lastAccepted = fix.coordinate;
      _breakSegment = false;
      _splitAccumulator.syncElapsed(_durationS);
      notifyListeners();
      return;
    }

    final deltaM = haversineMeters(last, fix.coordinate);
    if (deltaM < minPointDistanceM) return;
    if (!_breakSegment) {
      _distanceM += deltaM;
      _splitAccumulator.addSegment(deltaM: deltaM, elapsedS: _durationS);
    } else {
      _splitAccumulator.syncElapsed(_durationS);
    }
    _breakSegment = false;
    _points.add(point);
    _lastAccepted = fix.coordinate;
    notifyListeners();
  }

  void _onError(Object error) {
    _timer?.cancel();
    _timer = null;
    final sub = _subscription;
    _subscription = null;
    sub?.cancel();
    _failureKind = error is LocationException
        ? error.kind
        : LocationFailureKind.unknown;
    _status = RunTrackingStatus.failed;
    notifyListeners();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_status == RunTrackingStatus.running) {
        _durationS++;
        notifyListeners();
      }
    });
  }

  void pause() {
    if (_status != RunTrackingStatus.running) return;
    _status = RunTrackingStatus.paused;
    _breakSegment = true;
    _timer?.cancel();
    _timer = null;
    notifyListeners();
  }

  void resume() {
    if (_status != RunTrackingStatus.paused) return;
    _status = RunTrackingStatus.running;
    _breakSegment = true;
    _startTimer();
    notifyListeners();
  }

  /// 结束并写入本地记录；保存成功返回 [RunSession]。
  Future<RunSession?> finishAndSave(RunListController runController) async {
    if (!isActive || _saving) return null;
    _saving = true;
    _timer?.cancel();
    _timer = null;
    final sub = _subscription;
    _subscription = null;
    // 不 await：广播流的 cancel Future 在部分实现里不会立即完成，取消动作本身是同步生效的。
    sub?.cancel();

    final startedAt = _startedAt ?? DateTime.now().toUtc();
    final session = RunSession(
      id: 'run_${const Uuid().v4()}',
      startedAt: startedAt,
      endedAt: startedAt.add(Duration(seconds: _durationS)),
      distanceM: _distanceM,
      durationS: _durationS,
      avgPaceSPerKm: RunSession.paceSPerKm(
        distanceM: _distanceM,
        durationS: _durationS,
      ),
      points: List.unmodifiable(_points),
      splits: List.unmodifiable(_splitAccumulator.splits),
    );
    try {
      await runController.save(session);
    } catch (_) {
      _saving = false;
      _status = RunTrackingStatus.paused;
      notifyListeners();
      rethrow;
    }
    _saving = false;
    _status = RunTrackingStatus.finished;
    notifyListeners();
    return session;
  }

  void _cancelResources() {
    _timer?.cancel();
    _timer = null;
    final sub = _subscription;
    _subscription = null;
    sub?.cancel();
  }

  @override
  void dispose() {
    _cancelResources();
    super.dispose();
  }
}
