import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/ios_list.dart';
import '../../../core/widgets/liquid_glass_page.dart';
import '../../../core/widgets/secondary_button.dart';
import '../../../core/widgets/tab_page_scaffold.dart';
import '../../location/data/location_service.dart';
import '../application/campus_selection_controller.dart';
import '../domain/campus_matcher.dart';
import '../domain/location_fix.dart';
import 'campus_confirm_sheet.dart';
import 'campus_search_page.dart';

sealed class _PageState {
  const _PageState();
}

class _Idle extends _PageState {
  const _Idle();
}

class _Locating extends _PageState {
  const _Locating();
}

class _Success extends _PageState {
  const _Success({required this.fix, required this.result});

  /// 已归一化为 WGS-84 的定位。
  final LocationFix fix;
  final CampusMatchResult result;
}

class _Failure extends _PageState {
  const _Failure(this.kind);

  final LocationFailureKind kind;
}

/// 定位页：真实定位 → 展示经纬度 / 精度 → 跑 matcher → 候选可点选确认。
///
/// [inTab] 为 true 时是约跑 tab 根页面；false 时是从校区主页 / 设置推入的
/// 「切换校区」页（带返回）。
class LocationPage extends StatefulWidget {
  const LocationPage({
    super.key,
    required this.controller,
    this.locationService,
    this.inTab = true,
  });

  final CampusSelectionController controller;

  /// 测试 / 假数据注入；默认走 geolocator。
  final LocationService? locationService;

  final bool inTab;

  @override
  State<LocationPage> createState() => _LocationPageState();
}

class _LocationPageState extends State<LocationPage>
    with WidgetsBindingObserver {
  late final LocationService _service =
      widget.locationService ?? const GeolocatorLocationService();

  static const CampusMatcher _matcher = CampusMatcher();

  _PageState _state = const _Idle();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.ensureLoaded();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从系统设置回来后自动重试一次，避免卡在「去设置」空状态。
    if (state != AppLifecycleState.resumed) return;
    final current = _state;
    if (current is _Failure &&
        (current.kind == LocationFailureKind.permissionDenied ||
            current.kind == LocationFailureKind.serviceDisabled)) {
      _locate();
    }
  }

  Future<void> _locate() async {
    if (_state is _Locating) return;
    setState(() => _state = const _Locating());
    try {
      final raw = await _service.getCurrentFix();
      await widget.controller.ensureLoaded();
      final fix = raw.normalized();
      final result = _matcher.match(
        fix: fix,
        campuses: widget.controller.campuses,
        rememberedCampusId: widget.controller.selection?.campusId,
      );
      if (!mounted) return;
      setState(() => _state = _Success(fix: fix, result: result));
    } on LocationException catch (error) {
      if (!mounted) return;
      setState(() => _state = _Failure(error.kind));
    } catch (_) {
      if (!mounted) return;
      setState(() => _state = const _Failure(LocationFailureKind.unknown));
    }
  }

  /// 点候选 → 确认 sheet → 用户点「在此校区约跑」才落盘。
  Future<void> _openConfirmSheet(
    _Success state,
    CampusCandidate candidate,
  ) async {
    final confirmed = await showCampusConfirmSheet(
      context,
      campus: candidate.campus,
      edgeDistanceM: candidate.edgeDistanceM,
      accuracyM: state.result.accuracyM,
    );
    if (confirmed != true || !mounted) return;
    await widget.controller.confirm(candidate.campus);
    if (!mounted) return;
    if (!widget.inTab) {
      Navigator.of(context).pop();
    }
  }

  /// 搜索校区：确认后若是「切换校区」路由页，连同自己一起退回校区主页。
  Future<void> _openSearch(LocationFix? fix) async {
    final confirmed = await Navigator.of(context).push<bool>(
      CupertinoPageRoute<bool>(
        builder: (_) =>
            CampusSearchPage(controller: widget.controller, lastFix: fix),
      ),
    );
    if (confirmed == true && mounted && !widget.inTab) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = switch (_state) {
      _Idle() => EmptyState(
        icon: CupertinoIcons.location,
        title: '还没有定位',
        message: '仅用于给出附近校区候选，仅本机使用',
        primaryLabel: '获取定位',
        onPrimary: _locate,
        secondaryLabel: '手动选择校区',
        onSecondary: () => _openSearch(null),
      ),
      _Locating() => const _LocatingView(),
      _Failure(:final kind) => _buildFailure(kind),
      _Success(:final fix, :final result) => _ResultView(
        fix: fix,
        result: result,
        onRelocate: _locate,
        onCandidateTap: (candidate) =>
            _openConfirmSheet(_state as _Success, candidate),
        onSearch: () => _openSearch(fix),
      ),
    };

    if (widget.inTab) {
      return TabPageScaffold(title: '约跑', child: body);
    }
    return LiquidGlassPage(
      title: '切换校区',
      child: SafeArea(child: body),
    );
  }

  Widget _buildFailure(LocationFailureKind kind) {
    return switch (kind) {
      LocationFailureKind.permissionDenied => EmptyState(
        icon: CupertinoIcons.location_slash,
        title: '未开启定位权限',
        primaryLabel: '去设置',
        onPrimary: () => _service.openAppSettings(),
        secondaryLabel: '手动选择校区',
        onSecondary: () => _openSearch(null),
      ),
      LocationFailureKind.serviceDisabled => EmptyState(
        icon: CupertinoIcons.location_slash,
        title: '定位服务已关闭',
        primaryLabel: '打开设置',
        onPrimary: () => _service.openLocationSettings(),
        secondaryLabel: '手动选择校区',
        onSecondary: () => _openSearch(null),
      ),
      LocationFailureKind.timeout || LocationFailureKind.unknown => EmptyState(
        icon: CupertinoIcons.location_slash,
        title: '定位失败',
        primaryLabel: '重试',
        onPrimary: _locate,
        secondaryLabel: '搜索校区',
        onSecondary: () => _openSearch(null),
      ),
    };
  }
}

class _LocatingView extends StatelessWidget {
  const _LocatingView();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CupertinoActivityIndicator(),
          const SizedBox(height: AppSpacing.s2),
          Text('正在定位…', style: AppText.body.copyWith(color: c.textSecondary)),
        ],
      ),
    );
  }
}

class _ResultView extends StatelessWidget {
  const _ResultView({
    required this.fix,
    required this.result,
    required this.onRelocate,
    required this.onCandidateTap,
    required this.onSearch,
  });

  final LocationFix fix;
  final CampusMatchResult result;
  final VoidCallback onRelocate;
  final ValueChanged<CampusCandidate> onCandidateTap;
  final VoidCallback onSearch;

  /// 界面排序：上次手动确认的校区置顶（打 ✓），其余保持 matcher 的 score 顺序。
  List<CampusCandidate> get _displayCandidates {
    final list = [...result.candidates];
    final rememberedIndex = list.indexWhere((c) => c.isRemembered);
    if (rememberedIndex > 0) {
      final remembered = list.removeAt(rememberedIndex);
      list.insert(0, remembered);
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final coordinate = fix.coordinate;
    final latText =
        '纬度 ${coordinate.lat.abs().toStringAsFixed(6)}°'
        '${coordinate.lat >= 0 ? 'N' : 'S'}';
    final lonText =
        '经度 ${coordinate.lon.abs().toStringAsFixed(6)}°'
        '${coordinate.lon >= 0 ? 'E' : 'W'}';
    final accuracyText = '±${result.accuracyM.round()} m';
    final candidates = _displayCandidates;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.s3,
        AppSpacing.page,
        AppSpacing.s3,
      ),
      children: [
        Text(latText, style: AppText.body.copyWith(color: c.textPrimary)),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(
                lonText,
                style: AppText.body.copyWith(color: c.textPrimary),
              ),
            ),
            Text(
              accuracyText,
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s1),
        Align(
          alignment: Alignment.centerLeft,
          child: SecondaryButton(label: '重新定位', onPressed: onRelocate),
        ),
        const SizedBox(height: AppSpacing.s3),
        Text('附近校区', style: AppText.title.copyWith(color: c.textPrimary)),
        if (result.accuracyM > 100) ...[
          const SizedBox(height: AppSpacing.s1),
          Text(
            '定位精度较低 ±${result.accuracyM.round()} m',
            style: AppText.caption.copyWith(color: c.textSecondary),
          ),
        ],
        const SizedBox(height: AppSpacing.s1),
        if (candidates.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.s1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '附近没有已收录校区',
                  style: AppText.body.copyWith(color: c.textPrimary),
                ),
                _TextLinkButton(label: '搜索校区', onPressed: onSearch),
              ],
            ),
          )
        else ...[
          GlassCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < candidates.length; i++) ...[
                  if (i > 0) const IosInsetSeparator(),
                  _CandidateRow(
                    key: ValueKey('candidate-${candidates[i].campus.id}'),
                    candidate: candidates[i],
                    onTap: () => onCandidateTap(candidates[i]),
                  ),
                ],
              ],
            ),
          ),
          _TextLinkButton(label: '都不是？搜索校区 →', onPressed: onSearch),
        ],
      ],
    );
  }
}

class _CandidateRow extends StatelessWidget {
  const _CandidateRow({
    super.key,
    required this.candidate,
    required this.onTap,
  });

  final CampusCandidate candidate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(0, 52),
      pressedOpacity: 0.55,
      onPressed: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s2),
          child: Row(
            children: [
              const IosIconTile(CupertinoIcons.location_fill),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  candidate.campus.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body.copyWith(color: c.textPrimary),
                ),
              ),
              const SizedBox(width: AppSpacing.s1),
              Text(
                '距边界 ${candidate.edgeDistanceM.round()} m',
                style: AppText.caption.copyWith(color: c.textSecondary),
              ),
              const SizedBox(width: 4),
              if (candidate.isRemembered)
                Icon(CupertinoIcons.checkmark, size: 18, color: c.accent)
              else
                Icon(
                  CupertinoIcons.chevron_forward,
                  size: 18,
                  color: c.textTertiary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TextLinkButton extends StatelessWidget {
  const _TextLinkButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: SizedBox(
        height: AppSpacing.minTouch,
        child: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(0, AppSpacing.minTouch),
          onPressed: onPressed,
          child: Text(label, style: AppText.caption.copyWith(color: c.accent)),
        ),
      ),
    );
  }
}
