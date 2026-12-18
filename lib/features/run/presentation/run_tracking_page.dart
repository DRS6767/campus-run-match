import 'dart:collection';

import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/config/app_config.dart';
import '../../../core/geo/geo_utils.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/glass_dialogs.dart';
import '../../../core/widgets/glass_option_sheet.dart';
import '../../../core/widgets/liquid_glass_page.dart';
import '../../../core/widgets/osm_attribution.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/secondary_button.dart';
import '../../location/data/location_service.dart';
import '../application/run_list_controller.dart';
import '../application/run_tracking_controller.dart';
import '../data/run_goal_store.dart';
import '../domain/run_goal.dart';
import '../domain/run_session.dart';

/// 跑步页：三列大数字（距离 / 时长 / 配速）+ 轨迹小地图 + 暂停 / 结束。
///
/// 只做前台定位记录；结束二次确认后写 `runs/<id>.json`。
class RunTrackingPage extends StatefulWidget {
  const RunTrackingPage({
    super.key,
    required this.runController,
    this.locationService,
    this.tileProvider,
    this.initialCenter,
    this.goalStore,
  });

  final RunListController runController;
  final LocationService? locationService;
  final TileProvider? tileProvider;

  /// 从校区主页进来时先用校区中心当小地图初始视野。
  final Coordinate? initialCenter;

  /// 距离目标本机存储；不传时用默认实现。
  final RunGoalStore? goalStore;

  @override
  State<RunTrackingPage> createState() => _RunTrackingPageState();
}

class _RunTrackingPageState extends State<RunTrackingPage> {
  late final LocationService _service =
      widget.locationService ?? const GeolocatorLocationService();
  late final RunGoalStore _goalStore = widget.goalStore ?? RunGoalStore();
  final RunTrackingController _tracking = RunTrackingController();
  double? _goalKm;
  int? _paceGoalS;
  bool _allowPop = false;

  /// 只在「状态 / 保存中」变化时重建整页；每秒计时与定位更新只重建对应的小块。
  late RunTrackingStatus _lastStatus;
  late bool _lastSaving;

  @override
  void initState() {
    super.initState();
    _lastStatus = _tracking.status;
    _lastSaving = _tracking.isSaving;
    _tracking.addListener(_onTrackingChanged);
    _tracking.start(_service);
    _loadGoal();
    _loadPaceGoal();
  }

  void _onTrackingChanged() {
    final status = _tracking.status;
    final saving = _tracking.isSaving;
    if (status == _lastStatus && saving == _lastSaving) return;
    _lastStatus = status;
    _lastSaving = saving;
    if (mounted) setState(() {});
  }

  Future<void> _loadGoal() async {
    final goal = await _goalStore.load();
    if (!mounted || goal == _goalKm) return;
    setState(() => _goalKm = goal);
  }

  Future<void> _loadPaceGoal() async {
    final pace = await _goalStore.loadPace();
    if (!mounted || pace == _paceGoalS) return;
    setState(() => _paceGoalS = pace);
  }

  Future<void> _editGoal() async {
    if (!mounted) return;
    final current = _goalKm;
    // 0 表示取消目标（不能用 null，pop(null) 会和点遮罩关闭混淆）。
    final selected = await showGlassOptionSheet<double>(
      context,
      title: '跑步距离目标',
      message: '只保存在本机，开跑后显示进度和预计剩余时间。',
      options: [
        for (final km in runGoalPresetsKm)
          GlassSheetOption(
            label: current == km
                ? '${formatRunGoalLabel(km)}（当前）'
                : formatRunGoalLabel(km),
            value: km,
            optionKey: ValueKey('run-goal-${km.toInt()}'),
            selected: current == km,
          ),
        if (current != null)
          const GlassSheetOption(
            label: '不设目标',
            value: 0.0,
            optionKey: ValueKey('run-goal-clear'),
          ),
      ],
    );
    if (!mounted || selected == null) return;
    final goal = selected <= 0 ? null : selected;
    final saved = await _goalStore.save(goal);
    if (!mounted) return;
    if (!saved) {
      await showGlassAlert(
        context,
        title: '保存失败',
        message: '没有保存跑步目标，请再试一次。',
        actionLabel: '知道了',
      );
      return;
    }
    setState(() => _goalKm = goal);
  }

  Future<void> _editPaceGoal() async {
    if (!mounted) return;
    final current = _paceGoalS;
    // 0 表示取消目标（不能用 null，pop(null) 会和点遮罩关闭混淆）。
    final selected = await showGlassOptionSheet<double>(
      context,
      title: '目标配速',
      message: '只保存在本机，开跑后按当前平均配速提示快慢。',
      options: [
        for (final pace in runPaceGoalPresetsS)
          GlassSheetOption(
            label: current == pace
                ? '${formatRunPace(pace.toDouble())} / km（当前）'
                : '${formatRunPace(pace.toDouble())} / km',
            value: pace.toDouble(),
            optionKey: ValueKey('run-pace-$pace'),
            selected: current == pace,
          ),
        if (current != null)
          const GlassSheetOption(
            label: '不设配速',
            value: 0.0,
            optionKey: ValueKey('run-pace-clear'),
          ),
      ],
    );
    if (!mounted || selected == null) return;
    final goal = selected <= 0 ? null : selected.round();
    final saved = await _goalStore.savePace(goal);
    if (!mounted) return;
    if (!saved) {
      await showGlassAlert(
        context,
        title: '保存失败',
        message: '没有保存目标配速，请再试一次。',
        actionLabel: '知道了',
      );
      return;
    }
    setState(() => _paceGoalS = goal);
  }

  @override
  void dispose() {
    _tracking.removeListener(_onTrackingChanged);
    _tracking.dispose();
    super.dispose();
  }

  void _popNow() {
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _confirmDiscard() async {
    final wasRunning = _tracking.status == RunTrackingStatus.running;
    if (wasRunning) _tracking.pause();
    final discard = await showGlassConfirm(
      context,
      title: '放弃这次跑步？',
      message: '本次记录不会保存。',
      cancelLabel: '继续跑',
      confirmLabel: '放弃',
      destructive: true,
    );
    if (!mounted) return;
    if (discard == true) {
      _popNow();
    } else if (wasRunning && _tracking.status == RunTrackingStatus.paused) {
      _tracking.resume();
    }
  }

  Future<void> _finish() async {
    if (_tracking.isSaving) return;
    final wasRunning = _tracking.status == RunTrackingStatus.running;
    if (wasRunning) _tracking.pause();
    final confirmed = await showGlassConfirm(
      context,
      title: '结束跑步？',
      message: '将保存本次跑步记录。',
      cancelLabel: '继续跑',
      confirmLabel: '结束',
    );
    if (!mounted) return;
    if (confirmed != true) {
      if (wasRunning && _tracking.status == RunTrackingStatus.paused) {
        _tracking.resume();
      }
      return;
    }

    try {
      await _tracking.finishAndSave(widget.runController);
      if (!mounted) return;
      _popNow();
    } catch (_) {
      if (!mounted) return;
      await showGlassAlert(
        context,
        title: '保存失败',
        message: '没有写入本地，请再试一次。',
        actionLabel: '知道了',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _tracking.status;
    return LiquidGlassPage(
      child: SafeArea(
        child: PopScope(
          canPop: !_tracking.isActive || _allowPop,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _confirmDiscard();
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context, status),
              Expanded(
                child: status == RunTrackingStatus.failed
                    ? _failureView(context)
                    : _trackingView(context, status),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, RunTrackingStatus status) {
    final c = AppColors.of(context);
    final statusText = switch (status) {
      RunTrackingStatus.starting => '等待定位',
      RunTrackingStatus.running => '记录中',
      RunTrackingStatus.paused => '已暂停',
      RunTrackingStatus.failed => '',
      RunTrackingStatus.finished => '',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.page,
        vertical: AppSpacing.s1,
      ),
      child: SizedBox(
        height: AppSpacing.minTouch,
        child: Row(
          children: [
            CupertinoButton(
              key: const ValueKey('run-back'),
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, AppSpacing.minTouch),
              onPressed: _tracking.isActive
                  ? _confirmDiscard
                  : () => Navigator.of(context).pop(),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(CupertinoIcons.chevron_back, size: 20, color: c.accent),
                  const SizedBox(width: AppSpacing.s1),
                  Text('返回', style: AppText.body.copyWith(color: c.accent)),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.s1),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (statusText.isNotEmpty) ...[
                        Text(
                          statusText,
                          style: AppText.caption.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.s2),
                      ],
                      CupertinoButton(
                        key: const ValueKey('run-goal-button'),
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, AppSpacing.minTouch),
                        onPressed: _editGoal,
                        child: Text(
                          _goalKm == null
                              ? '设目标'
                              : '目标 ${formatRunGoalLabel(_goalKm!)}',
                          style: AppText.caption.copyWith(color: c.accent),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.s1),
                      CupertinoButton(
                        key: const ValueKey('run-pace-button'),
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, AppSpacing.minTouch),
                        onPressed: _editPaceGoal,
                        child: Text(
                          _paceGoalS == null
                              ? '设配速'
                              : '配速 ${formatRunPace(_paceGoalS!.toDouble())}',
                          style: AppText.caption.copyWith(color: c.accent),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _failureView(BuildContext context) {
    final kind = _tracking.failureKind;
    switch (kind) {
      case LocationFailureKind.permissionDenied:
        return EmptyState(
          icon: CupertinoIcons.location,
          title: '未开启定位权限',
          message: '跑步记录需要前台定位，仅本机使用。',
          primaryLabel: '去设置',
          onPrimary: () => _service.openAppSettings(),
          secondaryLabel: '重试',
          onSecondary: _retry,
        );
      case LocationFailureKind.serviceDisabled:
        return EmptyState(
          icon: CupertinoIcons.location,
          title: '定位服务已关闭',
          message: '打开系统定位后再回来重试。',
          primaryLabel: '打开设置',
          onPrimary: () => _service.openLocationSettings(),
          secondaryLabel: '重试',
          onSecondary: _retry,
        );
      case LocationFailureKind.timeout:
      case LocationFailureKind.unknown:
      case null:
        return EmptyState(
          icon: CupertinoIcons.location,
          title: '定位失败',
          message: '没有拿到定位，请重试。',
          primaryLabel: '重试',
          onPrimary: _retry,
        );
    }
  }

  void _retry() => _tracking.start(_service);

  Widget _trackingView(BuildContext context, RunTrackingStatus status) {
    final c = AppColors.of(context);
    final isStarting = status == RunTrackingStatus.starting;
    final isPaused = status == RunTrackingStatus.paused;
    final hasAnyGoal = _goalKm != null || _paceGoalS != null;

    // 内容区可滚动、底部按钮固定：小屏加目标 / 配速提示时也不会把操作按钮顶出屏幕。
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.s1,
        AppSpacing.page,
        AppSpacing.s2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: AppSpacing.s1),
                  GlassCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s2,
                      vertical: AppSpacing.s3,
                    ),
                    child: ListenableBuilder(
                      listenable: _tracking,
                      builder: (context, _) {
                        final paceText = formatRunPace(
                          _tracking.avgPaceSPerKm,
                          distanceM: _tracking.distanceM,
                        );
                        return Row(
                          children: [
                            _StatColumn(
                              valueKey: const ValueKey('run-distance'),
                              value:
                                  '${(_tracking.distanceM / 1000).toStringAsFixed(2)} km',
                              label: '距离',
                            ),
                            _StatColumn(
                              valueKey: const ValueKey('run-duration'),
                              value: formatRunDuration(_tracking.durationS),
                              label: '时长',
                            ),
                            _StatColumn(
                              valueKey: const ValueKey('run-pace'),
                              value: paceText,
                              label: '配速',
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  if (!hasAnyGoal)
                    const SizedBox(height: AppSpacing.s3)
                  else ...[
                    const SizedBox(height: AppSpacing.s2),
                    GlassCard(
                      padding: const EdgeInsets.all(AppSpacing.s2),
                      child: ListenableBuilder(
                        listenable: _tracking,
                        builder: (context, _) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_goalKm != null)
                              _GoalProgressBlock(
                                goal: runGoalProgress(
                                  goalKm: _goalKm!,
                                  distanceM: _tracking.distanceM,
                                  durationS: _tracking.durationS,
                                  avgPaceSPerKm: _tracking.avgPaceSPerKm,
                                ),
                              ),
                            if (_goalKm != null && _paceGoalS != null)
                              const SizedBox(height: AppSpacing.s1),
                            if (_paceGoalS != null)
                              _PaceGuidanceLine(
                                guidance: runPaceGuidance(
                                  targetSPerKm: _paceGoalS!,
                                  avgPaceSPerKm: _tracking.avgPaceSPerKm,
                                  distanceM: _tracking.distanceM,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s2),
                  ],
                  _RunTrackMap(
                    tracking: _tracking,
                    initialCenter: widget.initialCenter,
                    tileProvider: widget.tileProvider,
                  ),
                  const SizedBox(height: AppSpacing.s2),
                  SizedBox(
                    height: AppSpacing.s3,
                    child: Center(
                      child: ListenableBuilder(
                        listenable: _tracking,
                        builder: (context, _) {
                          if (isStarting) {
                            return Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const CupertinoActivityIndicator(),
                                const SizedBox(width: AppSpacing.s1),
                                Text(
                                  '正在获取定位…',
                                  style: AppText.caption.copyWith(
                                    color: c.textSecondary,
                                  ),
                                ),
                              ],
                            );
                          }
                          if (isPaused) {
                            return Text(
                              '已暂停，点「继续」接着记录',
                              style: AppText.caption.copyWith(
                                color: c.textSecondary,
                              ),
                            );
                          }
                          final latestSplit = _tracking.latestSplitComparison;
                          if (latestSplit == null) {
                            return const SizedBox.shrink();
                          }
                          return Text(
                            '第 ${latestSplit.split.index} 公里 · '
                            '${formatRunPace(latestSplit.split.durationS.toDouble())}'
                            '${latestSplit.shortDeltaLabel == null ? '' : ' · ${latestSplit.shortDeltaLabel}'}',
                            key: const ValueKey('run-latest-split'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption.copyWith(
                              color: c.textSecondary,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s1),
                ],
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: SecondaryButton(
                  key: const ValueKey('run-pause-toggle'),
                  label: isPaused ? '继续' : '暂停',
                  onPressed: status == RunTrackingStatus.running
                      ? _tracking.pause
                      : isPaused
                      ? _tracking.resume
                      : null,
                ),
              ),
              const SizedBox(width: AppSpacing.s2),
              Expanded(
                child: PrimaryButton(
                  key: const ValueKey('run-finish-button'),
                  label: '结束',
                  onPressed: _tracking.isSaving ? null : _finish,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s2),
          Text(
            '仅在前台记录，锁屏或切到后台不保证继续计速。',
            textAlign: TextAlign.center,
            style: AppText.caption.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.s1),
        ],
      ),
    );
  }
}

class _GoalProgressBlock extends StatelessWidget {
  const _GoalProgressBlock({required this.goal});

  final RunGoalProgress goal;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '已跑 ${goal.distanceKm.toStringAsFixed(2)} / ${goal.goalLabel}',
                key: const ValueKey('run-goal-progress-text'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption.copyWith(color: c.textSecondary),
              ),
            ),
            const SizedBox(width: AppSpacing.s1),
            Text(
              '${goal.percent}%',
              key: const ValueKey('run-goal-percent'),
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s1),
        LayoutBuilder(
          builder: (context, constraints) => Container(
            height: AppSpacing.s1,
            decoration: BoxDecoration(
              color: c.separator.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(AppRadius.s),
            ),
            alignment: Alignment.centerLeft,
            child: Container(
              key: const ValueKey('run-goal-bar'),
              width: constraints.maxWidth * goal.fraction,
              height: AppSpacing.s1,
              decoration: BoxDecoration(
                color: c.accent,
                borderRadius: BorderRadius.circular(AppRadius.s),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.s1),
        Text(
          goal.statusText,
          key: const ValueKey('run-goal-status'),
          style: AppText.caption.copyWith(
            color: goal.reached ? c.accent : c.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _PaceGuidanceLine extends StatelessWidget {
  const _PaceGuidanceLine({required this.guidance});

  final PaceGuidance guidance;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Text(
      guidance.message,
      key: const ValueKey('run-pace-guidance'),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: AppText.caption.copyWith(
        color: guidance.hasPace ? c.textPrimary : c.textSecondary,
      ),
    );
  }
}

class _StatColumn extends StatelessWidget {
  const _StatColumn({
    required this.valueKey,
    required this.value,
    required this.label,
  });

  final Key valueKey;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Expanded(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              key: valueKey,
              maxLines: 1,
              style: AppText.display.copyWith(color: c.textPrimary),
            ),
          ),
          const SizedBox(height: AppSpacing.s1),
          Text(label, style: AppText.caption.copyWith(color: c.textSecondary)),
        ],
      ),
    );
  }
}

/// 轨迹小地图：等待定位时显示占位；有轨迹后画 polyline + 当前点。
///
/// 直接监听 [RunTrackingController]，只有新增轨迹点时才重建地图，
/// 每秒计时刷新不再触发地图 widget 的更新流程。
class _RunTrackMap extends StatefulWidget {
  const _RunTrackMap({
    required this.tracking,
    required this.initialCenter,
    required this.tileProvider,
  });

  final RunTrackingController tracking;
  final Coordinate? initialCenter;
  final TileProvider? tileProvider;

  @override
  State<_RunTrackMap> createState() => _RunTrackMapState();
}

class _RunTrackMapState extends State<_RunTrackMap> {
  final MapController _mapController = MapController();
  late final TileProvider _fallbackTileProvider = NetworkTileProvider();

  /// 轨迹点对应的 LatLng，只增量追加；重试 / 清空时整份重建。
  final List<LatLng> _latLngs = <LatLng>[];
  late final UnmodifiableListView<LatLng> _latLngsView =
      UnmodifiableListView<LatLng>(_latLngs);
  int _syncedPointCount = 0;
  RunPoint? _syncedLastPoint;
  double? _minLat;
  double? _maxLat;
  double? _minLon;
  double? _maxLon;
  bool _fitScheduled = false;
  int? _cachedPointCount;
  RunPoint? _cachedLastPoint;
  Coordinate? _cachedInitialCenter;
  TileProvider? _cachedTileProvider;
  TileLayer? _cachedTileLayer;
  AppColors? _cachedColors;
  Widget? _cachedMap;

  @override
  void initState() {
    super.initState();
    _syncLatLngs();
    widget.tracking.addListener(_onTrackingChanged);
  }

  /// 把新增轨迹点增量同步成 LatLng，避免每个点都重新构造整段坐标对象。
  void _syncLatLngs() {
    final points = widget.tracking.points;
    final samePrefix =
        points.length >= _syncedPointCount &&
        (_syncedPointCount == 0 ||
            identical(points[_syncedPointCount - 1], _syncedLastPoint));
    if (!samePrefix) {
      _latLngs.clear();
      _syncedPointCount = 0;
      _syncedLastPoint = null;
      _minLat = null;
      _maxLat = null;
      _minLon = null;
      _maxLon = null;
    }
    for (var i = _syncedPointCount; i < points.length; i++) {
      final coordinate = points[i].coordinate;
      _latLngs.add(LatLng(coordinate.lat, coordinate.lon));
      _minLat = _minLat == null
          ? coordinate.lat
          : (_minLat! < coordinate.lat ? _minLat : coordinate.lat);
      _maxLat = _maxLat == null
          ? coordinate.lat
          : (_maxLat! > coordinate.lat ? _maxLat : coordinate.lat);
      _minLon = _minLon == null
          ? coordinate.lon
          : (_minLon! < coordinate.lon ? _minLon : coordinate.lon);
      _maxLon = _maxLon == null
          ? coordinate.lon
          : (_maxLon! > coordinate.lon ? _maxLon : coordinate.lon);
    }
    _syncedPointCount = points.length;
    _syncedLastPoint = points.isEmpty ? null : points.last;
  }

  LatLngBounds? get _pointBounds {
    if (_minLat == null) return null;
    return LatLngBounds(LatLng(_minLat!, _minLon!), LatLng(_maxLat!, _maxLon!));
  }

  void _onTrackingChanged() {
    final points = widget.tracking.points;
    final lastPoint = points.isEmpty ? null : points.last;
    if (points.length == _syncedPointCount &&
        identical(lastPoint, _syncedLastPoint)) {
      return;
    }
    _syncLatLngs();
    if (!mounted) return;
    setState(() {});
    if (lastPoint != null && !_fitScheduled) {
      _fitScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _fitScheduled = false;
        if (mounted) _fitToPoints();
      });
    }
  }

  @override
  void didUpdateWidget(covariant _RunTrackMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.tracking, widget.tracking)) {
      oldWidget.tracking.removeListener(_onTrackingChanged);
      widget.tracking.addListener(_onTrackingChanged);
      _syncLatLngs();
    }
  }

  void _fitToPoints() {
    if (_latLngs.isEmpty) return;
    if (_latLngs.length == 1) {
      _mapController.move(_latLngs.first, 16);
    } else {
      // 用增量维护的经纬度包围盒适配，避免每个定位点都重扫整段轨迹。
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: _pointBounds!,
          padding: const EdgeInsets.all(AppSpacing.s4),
          maxZoom: AppConfig.mapFitMaxZoom,
        ),
      );
    }
  }

  @override
  void dispose() {
    widget.tracking.removeListener(_onTrackingChanged);
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final points = widget.tracking.points;
    if (points.isEmpty && widget.initialCenter == null) {
      return Container(
        height: AppConfig.runMapHeight,
        decoration: BoxDecoration(
          color: c.bgSecondary,
          borderRadius: BorderRadius.circular(AppRadius.l),
        ),
        alignment: Alignment.center,
        child: Text(
          '等待定位…',
          style: AppText.caption.copyWith(color: c.textSecondary),
        ),
      );
    }
    final provider = widget.tileProvider ?? _fallbackTileProvider;
    final lastPoint = points.isEmpty ? null : points.last;
    // 每秒计时刷新只重建数字文本；轨迹点未变化时复用同一个地图 widget，
    // 跳过 FlutterMap / 瓦片层 / 折线层整棵子树的重建。
    if (_cachedMap != null &&
        _cachedPointCount == points.length &&
        identical(_cachedLastPoint, lastPoint) &&
        identical(_cachedInitialCenter, widget.initialCenter) &&
        identical(_cachedTileProvider, provider) &&
        identical(_cachedColors, c)) {
      return _cachedMap!;
    }
    // 瓦片层只依赖瓦片源，不随轨迹点变化；复用同一个 TileLayer 实例让
    // Flutter 跳过瓦片层子树的 update/rebuild，避免新轨迹点导致瓦片重新加载。
    if (_cachedTileLayer == null || !identical(_cachedTileProvider, provider)) {
      _cachedTileLayer = TileLayer(
        key: const ValueKey('run-map-tiles'),
        urlTemplate: AppConfig.osmTileUrlTemplate,
        userAgentPackageName: AppConfig.userAgentPackageName,
        tileProvider: provider,
        maxNativeZoom: AppConfig.osmMaxNativeZoom,
      );
      _cachedTileProvider = provider;
    }
    final latLngs = _latLngsView;

    final startCenter = latLngs.isNotEmpty
        ? latLngs.first
        : LatLng(widget.initialCenter!.lat, widget.initialCenter!.lon);
    final initialFit = latLngs.length >= 2
        ? CameraFit.bounds(
            bounds: _pointBounds!,
            padding: const EdgeInsets.all(AppSpacing.s4),
            maxZoom: AppConfig.mapFitMaxZoom,
          )
        : null;

    final map = GlassCard(
      padding: const EdgeInsets.all(6),
      borderRadius: 24,
      child: RepaintBoundary(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.l),
          child: SizedBox(
            height: AppConfig.runMapHeight,
            child: FlutterMap(
              key: const ValueKey('run-map'),
              mapController: _mapController,
              options: MapOptions(
                initialCenter: startCenter,
                initialZoom: 16,
                initialCameraFit: initialFit,
                minZoom: AppConfig.mapMinZoom.toDouble(),
                maxZoom: AppConfig.mapMaxZoom.toDouble(),
                backgroundColor: c.bgSecondary,
                backgroundGridOptions: null,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.none,
                ),
              ),
              children: [
                _cachedTileLayer!,
                if (latLngs.length >= 2)
                  PolylineLayer(
                    key: const ValueKey('run-map-polyline'),
                    polylines: [
                      Polyline(
                        points: latLngs,
                        strokeWidth: 4,
                        color: c.accent,
                      ),
                    ],
                  ),
                if (latLngs.isNotEmpty)
                  MarkerLayer(
                    key: const ValueKey('run-map-current-layer'),
                    markers: [
                      Marker(
                        point: latLngs.last,
                        width: 24,
                        height: 24,
                        child: Center(
                          child: Container(
                            key: const ValueKey('run-map-current'),
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: c.accent,
                              shape: BoxShape.circle,
                              border: Border.all(color: c.bg, width: 2),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                const OsmAttribution(key: ValueKey('run-map-attribution')),
              ],
            ),
          ),
        ),
      ),
    );
    _cachedPointCount = points.length;
    _cachedLastPoint = lastPoint;
    _cachedInitialCenter = widget.initialCenter;
    _cachedTileProvider = provider;
    _cachedColors = c;
    _cachedMap = map;
    return map;
  }
}
