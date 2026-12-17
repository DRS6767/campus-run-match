import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/config/app_config.dart';
import '../../../core/geo/geo_utils.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/osm_attribution.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/secondary_button.dart';
import '../../location/data/location_service.dart';
import '../application/run_list_controller.dart';
import '../application/run_tracking_controller.dart';
import '../data/run_goal_store.dart';
import '../domain/run_goal.dart';
import '../domain/run_insights.dart';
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

  @override
  void initState() {
    super.initState();
    _tracking.start(_service);
    _loadGoal();
    _loadPaceGoal();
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
    final c = AppColors.of(context);
    final current = _goalKm;
    // 0 表示取消目标（不能用 null，pop(null) 会和点遮罩关闭混淆）。
    final selected = await showCupertinoModalPopup<double>(
      context: context,
      barrierColor: c.scrim,
      builder: (sheetContext) => CupertinoActionSheet(
        title: const Text('跑步距离目标'),
        message: const Text('只保存在本机，开跑后显示进度和预计剩余时间。'),
        actions: [
          for (final km in runGoalPresetsKm)
            CupertinoActionSheetAction(
              key: ValueKey('run-goal-${km.toInt()}'),
              onPressed: () => Navigator.of(sheetContext).pop(km),
              child: Text(
                current == km
                    ? '${formatRunGoalLabel(km)}（当前）'
                    : formatRunGoalLabel(km),
              ),
            ),
          if (current != null)
            CupertinoActionSheetAction(
              key: const ValueKey('run-goal-clear'),
              onPressed: () => Navigator.of(sheetContext).pop(0.0),
              child: const Text('不设目标'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(sheetContext).pop(),
          child: const Text('取消'),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    final goal = selected <= 0 ? null : selected;
    final saved = await _goalStore.save(goal);
    if (!mounted) return;
    if (!saved) {
      await showCupertinoDialog<void>(
        context: context,
        builder: (dialogContext) => CupertinoAlertDialog(
          title: const Text('保存失败'),
          content: const Text('没有保存跑步目标，请再试一次。'),
          actions: [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
      return;
    }
    setState(() => _goalKm = goal);
  }

  Future<void> _editPaceGoal() async {
    if (!mounted) return;
    final c = AppColors.of(context);
    final current = _paceGoalS;
    // 0 表示取消目标（不能用 null，pop(null) 会和点遮罩关闭混淆）。
    final selected = await showCupertinoModalPopup<double>(
      context: context,
      barrierColor: c.scrim,
      builder: (sheetContext) => CupertinoActionSheet(
        title: const Text('目标配速'),
        message: const Text('只保存在本机，开跑后按当前平均配速提示快慢。'),
        actions: [
          for (final pace in runPaceGoalPresetsS)
            CupertinoActionSheetAction(
              key: ValueKey('run-pace-$pace'),
              onPressed: () => Navigator.of(sheetContext).pop(pace.toDouble()),
              child: Text(
                current == pace
                    ? '${formatRunPace(pace.toDouble())} / km（当前）'
                    : '${formatRunPace(pace.toDouble())} / km',
              ),
            ),
          if (current != null)
            CupertinoActionSheetAction(
              key: const ValueKey('run-pace-clear'),
              onPressed: () => Navigator.of(sheetContext).pop(0.0),
              child: const Text('不设配速'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(sheetContext).pop(),
          child: const Text('取消'),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    final goal = selected <= 0 ? null : selected.round();
    final saved = await _goalStore.savePace(goal);
    if (!mounted) return;
    if (!saved) {
      await showCupertinoDialog<void>(
        context: context,
        builder: (dialogContext) => CupertinoAlertDialog(
          title: const Text('保存失败'),
          content: const Text('没有保存目标配速，请再试一次。'),
          actions: [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
      return;
    }
    setState(() => _paceGoalS = goal);
  }

  @override
  void dispose() {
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
    final discard = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('放弃这次跑步？'),
        content: const Text('本次记录不会保存。'),
        actions: [
          CupertinoDialogAction(
            key: const ValueKey('keep-running'),
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('继续跑'),
          ),
          CupertinoDialogAction(
            key: const ValueKey('confirm-discard-run'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('放弃'),
          ),
        ],
      ),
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
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('结束跑步？'),
        content: const Text('将保存本次跑步记录。'),
        actions: [
          CupertinoDialogAction(
            key: const ValueKey('continue-running'),
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('继续跑'),
          ),
          CupertinoDialogAction(
            key: const ValueKey('confirm-finish-run'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('结束'),
          ),
        ],
      ),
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
      await showCupertinoDialog<void>(
        context: context,
        builder: (dialogContext) => CupertinoAlertDialog(
          title: const Text('保存失败'),
          content: const Text('没有写入本地，请再试一次。'),
          actions: [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return CupertinoPageScaffold(
      backgroundColor: c.bg,
      child: SafeArea(
        child: ListenableBuilder(
          listenable: _tracking,
          builder: (context, _) {
            final status = _tracking.status;
            return PopScope(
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
            );
          },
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
    final paceText = formatRunPace(
      _tracking.avgPaceSPerKm,
      distanceM: _tracking.distanceM,
    );
    final hasAnyGoal = _goalKm != null || _paceGoalS != null;
    final splitComparisons = compareSplits(_tracking.splits);
    final latestSplit = splitComparisons.isEmpty ? null : splitComparisons.last;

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
                  Row(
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
                  ),
                  if (!hasAnyGoal)
                    const SizedBox(height: AppSpacing.s3)
                  else ...[
                    const SizedBox(height: AppSpacing.s2),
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
                    const SizedBox(height: AppSpacing.s2),
                  ],
                  _RunTrackMap(
                    points: _tracking.points,
                    initialCenter: widget.initialCenter,
                    tileProvider: widget.tileProvider,
                  ),
                  const SizedBox(height: AppSpacing.s2),
                  SizedBox(
                    height: AppSpacing.s3,
                    child: Center(
                      child: isStarting
                          ? Row(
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
                            )
                          : isPaused
                          ? Text(
                              '已暂停，点「继续」接着记录',
                              style: AppText.caption.copyWith(
                                color: c.textSecondary,
                              ),
                            )
                          : latestSplit != null
                          ? Text(
                              '第 ${latestSplit.split.index} 公里 · '
                              '${formatRunPace(latestSplit.split.durationS.toDouble())}'
                              '${latestSplit.shortDeltaLabel == null ? '' : ' · ${latestSplit.shortDeltaLabel}'}',
                              key: const ValueKey('run-latest-split'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.caption.copyWith(
                                color: c.textSecondary,
                              ),
                            )
                          : const SizedBox.shrink(),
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
              color: c.bgSecondary,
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
class _RunTrackMap extends StatefulWidget {
  const _RunTrackMap({
    required this.points,
    required this.initialCenter,
    required this.tileProvider,
  });

  final List<RunPoint> points;
  final Coordinate? initialCenter;
  final TileProvider? tileProvider;

  @override
  State<_RunTrackMap> createState() => _RunTrackMapState();
}

class _RunTrackMapState extends State<_RunTrackMap> {
  final MapController _mapController = MapController();

  @override
  void didUpdateWidget(covariant _RunTrackMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.points.length != oldWidget.points.length &&
        widget.points.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fitToPoints();
      });
    }
  }

  void _fitToPoints() {
    final latLngs = [
      for (final p in widget.points) LatLng(p.coordinate.lat, p.coordinate.lon),
    ];
    if (latLngs.isEmpty) return;
    if (latLngs.length == 1) {
      _mapController.move(latLngs.first, 16);
    } else {
      _mapController.fitCamera(
        CameraFit.coordinates(
          coordinates: latLngs,
          padding: const EdgeInsets.all(AppSpacing.s4),
          maxZoom: AppConfig.mapFitMaxZoom,
        ),
      );
    }
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final latLngs = [
      for (final p in widget.points) LatLng(p.coordinate.lat, p.coordinate.lon),
    ];

    if (latLngs.isEmpty && widget.initialCenter == null) {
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

    final startCenter = latLngs.isNotEmpty
        ? latLngs.first
        : LatLng(widget.initialCenter!.lat, widget.initialCenter!.lon);
    final initialFit = latLngs.length >= 2
        ? CameraFit.coordinates(
            coordinates: latLngs,
            padding: const EdgeInsets.all(AppSpacing.s4),
            maxZoom: AppConfig.mapFitMaxZoom,
          )
        : null;

    return ClipRRect(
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
            TileLayer(
              key: const ValueKey('run-map-tiles'),
              urlTemplate: AppConfig.osmTileUrlTemplate,
              userAgentPackageName: AppConfig.userAgentPackageName,
              tileProvider: widget.tileProvider ?? NetworkTileProvider(),
              maxNativeZoom: AppConfig.osmMaxNativeZoom,
            ),
            if (latLngs.length >= 2)
              PolylineLayer(
                key: const ValueKey('run-map-polyline'),
                polylines: [
                  Polyline(points: latLngs, strokeWidth: 4, color: c.accent),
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
    );
  }
}
