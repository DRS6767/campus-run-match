import 'package:flutter/cupertino.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/next_stage_dialog.dart';
import '../../../core/widgets/secondary_button.dart';
import '../../../core/widgets/tab_page_scaffold.dart';
import '../../campus/data/campus_repository.dart';
import '../../campus/domain/campus_matcher.dart';
import '../../campus/domain/location_fix.dart';
import '../../location/data/location_service.dart';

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

/// 约跑 tab · 定位页（M3）：真实定位 → 展示经纬度 / 精度 → 立刻跑 matcher。
///
/// 候选只读展示；点选确认、搜索校区、本地记忆留在 M4。
class LocationPage extends StatefulWidget {
  const LocationPage({super.key, this.locationService, this.campusRepository});

  /// 测试 / 假数据注入；默认走 geolocator。
  final LocationService? locationService;
  final CampusRepository? campusRepository;

  @override
  State<LocationPage> createState() => _LocationPageState();
}

class _LocationPageState extends State<LocationPage>
    with WidgetsBindingObserver {
  late final LocationService _service =
      widget.locationService ?? const GeolocatorLocationService();
  late final CampusRepository _campusRepository =
      widget.campusRepository ?? const CampusRepository();

  static const CampusMatcher _matcher = CampusMatcher();

  _PageState _state = const _Idle();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
      final dataset = await _campusRepository.loadBundled();
      final fix = raw.normalized();
      final result = _matcher.match(fix: fix, campuses: dataset.campuses);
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

  @override
  Widget build(BuildContext context) {
    return TabPageScaffold(
      title: '约跑',
      child: switch (_state) {
        _Idle() => EmptyState(
          icon: CupertinoIcons.location,
          title: '还没有定位',
          message: '仅用于给出附近校区候选，仅本机使用',
          primaryLabel: '获取定位',
          onPrimary: _locate,
        ),
        _Locating() => const _LocatingView(),
        _Failure(:final kind) => _buildFailure(context, kind),
        _Success(:final fix, :final result) => _ResultView(
          fix: fix,
          result: result,
          onRelocate: _locate,
        ),
      },
    );
  }

  Widget _buildFailure(BuildContext context, LocationFailureKind kind) {
    return switch (kind) {
      LocationFailureKind.permissionDenied => EmptyState(
        icon: CupertinoIcons.location_slash,
        title: '未开启定位权限',
        primaryLabel: '去设置',
        onPrimary: () => _service.openAppSettings(),
      ),
      LocationFailureKind.serviceDisabled => EmptyState(
        icon: CupertinoIcons.location_slash,
        title: '定位服务已关闭',
        primaryLabel: '打开设置',
        onPrimary: () => _service.openLocationSettings(),
      ),
      LocationFailureKind.timeout ||
      LocationFailureKind.unknown => EmptyState(
        icon: CupertinoIcons.location_slash,
        title: '定位失败',
        primaryLabel: '重试',
        onPrimary: _locate,
        secondaryLabel: '搜索校区',
        onSecondary: () => showNextStageDialog(context, '搜索校区'),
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
  });

  final LocationFix fix;
  final CampusMatchResult result;
  final VoidCallback onRelocate;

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
        if (result.candidates.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.s1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '附近没有已收录校区',
                  style: AppText.body.copyWith(color: c.textPrimary),
                ),
                _TextLinkButton(
                  label: '搜索校区',
                  onPressed: () => showNextStageDialog(context, '搜索校区'),
                ),
              ],
            ),
          )
        else ...[
          for (final candidate in result.candidates)
            _CandidateRow(candidate: candidate),
          _TextLinkButton(
            label: '都不是？搜索校区 →',
            onPressed: () => showNextStageDialog(context, '搜索校区'),
          ),
        ],
      ],
    );
  }
}

class _CandidateRow extends StatelessWidget {
  const _CandidateRow({required this.candidate});

  final CampusCandidate candidate;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSpacing.minTouch),
      child: Row(
        children: [
          Expanded(
            child: Text(
              candidate.campus.displayName,
              style: AppText.body.copyWith(color: c.textPrimary),
            ),
          ),
          const SizedBox(width: AppSpacing.s1),
          Text(
            '距边界 ${candidate.edgeDistanceM.round()} m',
            style: AppText.caption.copyWith(color: c.textSecondary),
          ),
        ],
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
          child: Text(
            label,
            style: AppText.caption.copyWith(color: c.accent),
          ),
        ),
      ),
    );
  }
}