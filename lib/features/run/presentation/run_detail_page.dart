import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/glass_dialogs.dart';
import '../../../core/widgets/ios_list.dart';
import '../../../core/widgets/liquid_glass_page.dart';
import '../../../core/widgets/osm_attribution.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/secondary_button.dart';
import '../data/run_gpx_exporter.dart';
import '../data/run_summary_sharer.dart';
import '../domain/run_insights.dart';
import '../domain/run_session.dart';
import '../domain/run_summary.dart';

/// 跑步记录详情：日期、三项汇总、轨迹地图与「导出 GPX」。
class RunDetailPage extends StatefulWidget {
  const RunDetailPage({
    super.key,
    required this.session,
    this.tileProvider,
    this.exporter = const ShareGpxExporter(),
    this.summarySharer,
    this.onDelete,
  });

  final RunSession session;

  /// 测试注入假瓦片源；正常启动为 null。
  final TileProvider? tileProvider;

  final GpxExporter exporter;

  /// 测试注入假摘要分享器；正常为 null（系统分享面板）。
  final RunSummarySharer? summarySharer;

  /// 删除当前记录；返回 true 表示已删除并关闭详情页。为 null 时不显示删除入口。
  final Future<bool> Function()? onDelete;

  @override
  State<RunDetailPage> createState() => _RunDetailPageState();
}

class _RunDetailPageState extends State<RunDetailPage> {
  late SplitAnalysis _splitAnalysis;
  late List<SplitComparison> _splitComparisons;

  @override
  void initState() {
    super.initState();
    _refreshSplitAnalysis();
  }

  @override
  void didUpdateWidget(covariant RunDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.session, widget.session)) {
      _refreshSplitAnalysis();
    }
  }

  void _refreshSplitAnalysis() {
    // 分段趋势与对比只依赖本次记录，导出 / 分享 / 删除按钮的局部状态变化
    // 不再重复排序分析整个分段列表。
    _splitAnalysis = analyzeSplits(widget.session.splits);
    _splitComparisons = compareSplits(widget.session.splits);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final session = widget.session;
    final hasTrack = session.points.isNotEmpty;
    final splitAnalysis = _splitAnalysis;
    final splitComparisons = _splitComparisons;

    return LiquidGlassPage(
      title: '跑步记录',
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.s2,
            AppSpacing.page,
            AppSpacing.s3,
          ),
          children: [
            GlassCard(
              padding: const EdgeInsets.all(AppSpacing.s3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _formatDetailDate(session.startedAt),
                    key: const ValueKey('run-detail-date'),
                    textAlign: TextAlign.center,
                    style: AppText.title.copyWith(color: c.textPrimary),
                  ),
                  const SizedBox(height: AppSpacing.s2),
                  Row(
                    children: [
                      _StatColumn(
                        valueKey: const ValueKey('run-detail-distance'),
                        value: session.formattedDistance,
                        label: '距离',
                      ),
                      _StatColumn(
                        valueKey: const ValueKey('run-detail-duration'),
                        value: session.formattedDuration,
                        label: '时长',
                      ),
                      _StatColumn(
                        valueKey: const ValueKey('run-detail-pace'),
                        value: session.formattedPace,
                        label: '配速',
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.s3),
            if (hasTrack)
              GlassCard(
                padding: const EdgeInsets.all(6),
                borderRadius: 24,
                child: _RunDetailMap(
                  points: session.points,
                  tileProvider: widget.tileProvider,
                ),
              )
            else
              GlassCard(
                key: const ValueKey('run-detail-no-track'),
                padding: EdgeInsets.zero,
                child: SizedBox(
                  height: AppConfig.runMapHeight,
                  child: Center(
                    child: Text(
                      '这次记录没有轨迹点',
                      style: AppText.caption.copyWith(color: c.textSecondary),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: AppSpacing.s1),
            Text(
              '轨迹点 ${session.points.length} 个',
              key: const ValueKey('run-detail-point-count'),
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
            if (session.splits.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.s3),
              GlassCard(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.s3,
                        AppSpacing.s3,
                        AppSpacing.s3,
                        AppSpacing.s2,
                      ),
                      child: Row(
                        children: [
                          const IosIconTile(CupertinoIcons.timer),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              '公里分段',
                              style: AppText.title.copyWith(
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (var i = 0; i < splitComparisons.length; i++) ...[
                      if (i > 0) const IosInsetSeparator(),
                      _SplitRow(
                        key: ValueKey(
                          'run-split-${splitComparisons[i].split.index}',
                        ),
                        comparison: splitComparisons[i],
                      ),
                    ],
                    if (splitAnalysis.hasTrend) ...[
                      const SizedBox(height: AppSpacing.s1),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s3,
                        ),
                        child: Container(
                          key: const ValueKey('run-split-insight'),
                          padding: const EdgeInsets.all(AppSpacing.s2),
                          decoration: BoxDecoration(
                            color: c.bg.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(AppRadius.l),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _splitTrendLabel(splitAnalysis.trend),
                                key: const ValueKey('run-split-trend'),
                                style: AppText.body.copyWith(
                                  color: c.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.s1),
                              Text(
                                '前半程均速 ${formatRunPace(splitAnalysis.firstHalfAvgS!)} · '
                                '后半程均速 ${formatRunPace(splitAnalysis.secondHalfAvgS!)}',
                                key: const ValueKey('run-split-half-paces'),
                                style: AppText.caption.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                              if (splitAnalysis.fastestSplit != null) ...[
                                const SizedBox(height: 2),
                                Text(
                                  '最快第 ${splitAnalysis.fastestSplit!.index} 公里 · '
                                  '${formatRunPace(splitAnalysis.fastestSplit!.durationS.toDouble())}',
                                  key: const ValueKey('run-split-fastest'),
                                  style: AppText.caption.copyWith(
                                    color: c.textSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.s3,
                        AppSpacing.s2,
                        AppSpacing.s3,
                        AppSpacing.s3,
                      ),
                      child: Text(
                        '每公里用时即配速；暂停期间不计时，未满 1 公里不计分段。',
                        style: AppText.caption.copyWith(color: c.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.s3),
            _RunDetailActions(
              session: session,
              hasTrack: hasTrack,
              exporter: widget.exporter,
              summarySharer: widget.summarySharer,
              onDelete: widget.onDelete,
            ),
          ],
        ),
      ),
    );
  }
}

/// 详情页底部操作区（导出 / 分享 / 删除）。
///
/// 独立持有按钮状态，导出中 / 分享中的局部 setState 只重建这组按钮与提示，
/// 不触发上方汇总卡片、轨迹地图与公里分段列表重建。
class _RunDetailActions extends StatefulWidget {
  const _RunDetailActions({
    required this.session,
    required this.hasTrack,
    required this.exporter,
    required this.summarySharer,
    required this.onDelete,
  });

  final RunSession session;
  final bool hasTrack;
  final GpxExporter exporter;
  final RunSummarySharer? summarySharer;
  final Future<bool> Function()? onDelete;

  @override
  State<_RunDetailActions> createState() => _RunDetailActionsState();
}

class _RunDetailActionsState extends State<_RunDetailActions> {
  final GlobalKey _exportButtonKey = GlobalKey();
  final GlobalKey _summaryButtonKey = GlobalKey();
  bool _exporting = false;
  bool _sharingSummary = false;
  bool _summaryShared = false;
  bool _summaryFailed = false;
  bool _deleting = false;

  @override
  void didUpdateWidget(covariant _RunDetailActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.session, widget.session)) {
      _summaryShared = false;
      _summaryFailed = false;
    }
  }

  Future<void> _confirmDelete() async {
    final onDelete = widget.onDelete;
    if (_deleting || onDelete == null) return;
    final session = widget.session;
    final confirmed = await showGlassConfirm(
      context,
      title: '删除这条记录？',
      message:
          '${session.formattedDistance} · ${session.formattedDuration}，删除后不可恢复。',
      confirmLabel: '删除',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    bool removed;
    try {
      removed = await onDelete();
    } catch (_) {
      removed = false;
    }
    if (!mounted) return;
    if (removed) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() => _deleting = false);
    await showGlassAlert(
      context,
      title: '删除失败',
      message: '没有删除这条记录，请再试一次。',
      actionLabel: '知道了',
    );
  }

  Future<void> _shareSummary() async {
    if (_sharingSummary) return;
    setState(() {
      _sharingSummary = true;
      _summaryShared = false;
      _summaryFailed = false;
    });
    try {
      final box =
          _summaryButtonKey.currentContext?.findRenderObject() as RenderBox?;
      final origin = box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size;
      final sharer = widget.summarySharer ?? const ShareRunSummarySharer();
      final date = _formatDetailDate(widget.session.startedAt);
      await sharer.share(
        text: buildRunSummaryText(widget.session),
        subject: '校园跑记录 · $date',
        sharePositionOrigin: origin,
      );
      if (!mounted) return;
      setState(() => _summaryShared = true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _summaryFailed = true);
    } finally {
      if (mounted) setState(() => _sharingSummary = false);
    }
  }

  Future<void> _export() async {
    if (_exporting || !widget.hasTrack) return;
    setState(() => _exporting = true);
    try {
      Rect? origin;
      final box =
          _exportButtonKey.currentContext?.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        origin = box.localToGlobal(Offset.zero) & box.size;
      }
      await widget.exporter.export(widget.session, sharePositionOrigin: origin);
      if (!mounted) return;
      setState(() => _exporting = false);
    } catch (_) {
      if (!mounted) return;
      setState(() => _exporting = false);
      await showGlassAlert(
        context,
        title: '导出失败',
        message: '没有生成 GPX，请再试一次。',
        actionLabel: '知道了',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final hasTrack = widget.hasTrack;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          key: _exportButtonKey,
          child: PrimaryButton(
            key: const ValueKey('export-gpx-button'),
            label: _exporting ? '导出中…' : '导出 GPX',
            onPressed: _exporting || !hasTrack ? null : _export,
          ),
        ),
        const SizedBox(height: AppSpacing.s2),
        Text(
          hasTrack
              ? '导出为 GPX 1.1 文件，可通过系统分享发送或保存；仅包含本机记录的轨迹点。'
              : '没有轨迹点，无法导出 GPX。',
          key: const ValueKey('run-detail-export-hint'),
          textAlign: TextAlign.center,
          style: AppText.caption.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: AppSpacing.s2),
        SizedBox(
          key: _summaryButtonKey,
          child: SecondaryButton(
            key: const ValueKey('share-run-summary'),
            label: _sharingSummary ? '处理中…' : '分享文字摘要',
            onPressed: _sharingSummary ? null : _shareSummary,
          ),
        ),
        const SizedBox(height: AppSpacing.s1),
        Text(
          _summaryFailed
              ? '分享失败，请重试。'
              : _summaryShared
              ? '已生成跑步摘要文字，可通过系统分享发送。'
              : '只分享文字摘要（日期 / 距离 / 时长 / 配速 / 分段），不含轨迹坐标。',
          key: ValueKey(
            _summaryFailed
                ? 'run-summary-error'
                : _summaryShared
                ? 'run-summary-hint'
                : 'run-summary-default',
          ),
          textAlign: TextAlign.center,
          style: AppText.caption.copyWith(
            color: _summaryFailed ? c.danger : c.textSecondary,
            fontWeight: _summaryFailed ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
        if (widget.onDelete != null) ...[
          const SizedBox(height: AppSpacing.s3),
          SecondaryButton(
            key: const ValueKey('delete-run-button'),
            label: _deleting ? '删除中…' : '删除记录',
            destructive: true,
            onPressed: _deleting ? null : _confirmDelete,
          ),
          const SizedBox(height: AppSpacing.s1),
          Text(
            '删除后本机记录文件一并移除，不可恢复。',
            textAlign: TextAlign.center,
            style: AppText.caption.copyWith(color: c.textSecondary),
          ),
        ],
      ],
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

/// 公里分段 iOS 分组行：左侧编号图标底 + 标题/与上一公里差值说明，右侧配速。
class _SplitRow extends StatelessWidget {
  const _SplitRow({super.key, required this.comparison});

  final SplitComparison comparison;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final split = comparison.split;
    final delta = comparison.deltaLabel;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s3,
          vertical: AppSpacing.s1,
        ),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.accentSoft,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                '${split.index}',
                style: AppText.caption.copyWith(
                  color: c.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '第 ${split.index} 公里',
                    style: AppText.body.copyWith(color: c.textPrimary),
                  ),
                  if (delta != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      delta,
                      key: ValueKey('run-split-delta-${split.index}'),
                      style: AppText.caption.copyWith(color: c.textSecondary),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.s1),
            Text(
              formatRunPace(split.durationS.toDouble()),
              key: ValueKey('run-split-pace-${split.index}'),
              style: AppText.body.copyWith(
                color: c.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RunDetailMap extends StatefulWidget {
  const _RunDetailMap({required this.points, required this.tileProvider});

  final List<RunPoint> points;
  final TileProvider? tileProvider;

  @override
  State<_RunDetailMap> createState() => _RunDetailMapState();
}

class _RunDetailMapState extends State<_RunDetailMap> {
  late final TileProvider _fallbackTileProvider = NetworkTileProvider();
  List<RunPoint>? _cachedPoints;
  TileProvider? _cachedTileProvider;
  AppColors? _cachedColors;
  Widget? _cachedMap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final provider = widget.tileProvider ?? _fallbackTileProvider;
    if (_cachedMap != null &&
        identical(widget.points, _cachedPoints) &&
        identical(provider, _cachedTileProvider) &&
        identical(c, _cachedColors)) {
      return _cachedMap!;
    }
    final latLngs = [
      for (final p in widget.points) LatLng(p.coordinate.lat, p.coordinate.lon),
    ];
    final initialFit = latLngs.length >= 2
        ? CameraFit.coordinates(
            coordinates: latLngs,
            padding: const EdgeInsets.all(AppSpacing.s4),
            maxZoom: AppConfig.mapFitMaxZoom,
          )
        : null;

    final map = RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.l),
        child: SizedBox(
          height: AppConfig.runMapHeight,
          child: FlutterMap(
            key: const ValueKey('run-detail-map'),
            options: MapOptions(
              initialCenter: latLngs.first,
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
                key: const ValueKey('run-detail-map-tiles'),
                urlTemplate: AppConfig.osmTileUrlTemplate,
                userAgentPackageName: AppConfig.userAgentPackageName,
                tileProvider: provider,
                maxNativeZoom: AppConfig.osmMaxNativeZoom,
              ),
              if (latLngs.length >= 2)
                PolylineLayer(
                  key: const ValueKey('run-detail-polyline'),
                  polylines: [
                    Polyline(points: latLngs, strokeWidth: 4, color: c.accent),
                  ],
                ),
              MarkerLayer(
                key: const ValueKey('run-detail-end-marker-layer'),
                markers: [
                  Marker(
                    point: latLngs.last,
                    width: 24,
                    height: 24,
                    child: Center(
                      child: Container(
                        key: const ValueKey('run-detail-end-marker'),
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
              const OsmAttribution(key: ValueKey('run-detail-attribution')),
            ],
          ),
        ),
      ),
    );
    _cachedPoints = widget.points;
    _cachedTileProvider = provider;
    _cachedColors = c;
    _cachedMap = map;
    return map;
  }
}

String _splitTrendLabel(SplitTrend trend) => switch (trend) {
  SplitTrend.negative => '后半程更快',
  SplitTrend.positive => '后半程更慢',
  SplitTrend.even => '前后半程基本持平',
  SplitTrend.insufficient => '',
};

/// 详情日期：本地时区「2026年12月17日 08:30」。
String _formatDetailDate(DateTime time) {
  final local = time.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}年${local.month}月${local.day}日 '
      '${two(local.hour)}:${two(local.minute)}';
}
