import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/primary_button.dart';
import '../../campus/domain/campus.dart';
import '../data/room_repository.dart';
import '../domain/room_match.dart';

const List<int> _timeWindows = <int>[30, 60, 120];

const List<({String label, double? min, double? max})> _distanceChoices = [
  (label: '不限', min: null, max: null),
  (label: '3–5 km', min: 3, max: 5),
  (label: '5–8 km', min: 5, max: 8),
  (label: '8 km 以上', min: 8, max: null),
];

const List<({String label, int? min, int? max})> _paceChoices = [
  (label: '不限', min: null, max: null),
  (label: '5\'00"–6\'30"', min: 300, max: 390),
  (label: '6\'30"–8\'00"', min: 390, max: 480),
  (label: '8\'00" 以上', min: 480, max: null),
];

/// 快速匹配 sheet：选集合点 / 时间窗 / 距离 / 配速 / 人数上限 → 开始匹配。
///
/// 第一个匹配的人创建池房间，后面条件兼容的人自动进同一间，不需要房间码。
Future<RoomMatchResult?> showQuickMatchSheet(
  BuildContext context, {
  required Campus campus,
  required RoomMatchmaker matchmaker,
}) {
  final colors = AppColors.of(context);
  return showCupertinoModalPopup<RoomMatchResult>(
    context: context,
    barrierColor: colors.scrim,
    builder: (_) => _QuickMatchSheet(campus: campus, matchmaker: matchmaker),
  );
}

class _QuickMatchSheet extends StatefulWidget {
  const _QuickMatchSheet({required this.campus, required this.matchmaker});

  final Campus campus;
  final RoomMatchmaker matchmaker;

  @override
  State<_QuickMatchSheet> createState() => _QuickMatchSheetState();
}

class _QuickMatchSheetState extends State<_QuickMatchSheet> {
  MeetingSpot? _spot;
  int _timeWindow = 60;
  int _distanceIndex = 0;
  int _paceIndex = 0;
  int _maxMembers = 4;
  String? _error;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    final spots = widget.campus.spots;
    _spot = spots.isEmpty ? null : spots.first;
  }

  Future<void> _pickSpot() async {
    final spots = widget.campus.spots;
    if (spots.length <= 1 || _submitting) return;
    final picked = await showCupertinoModalPopup<MeetingSpot>(
      context: context,
      builder: (sheetContext) => CupertinoActionSheet(
        title: const Text('选择集合点'),
        actions: [
          for (final spot in spots)
            CupertinoActionSheetAction(
              key: ValueKey('quick-match-spot-${spot.id}'),
              onPressed: () => Navigator.of(sheetContext).pop(spot),
              child: Text(spot.name),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(sheetContext).pop(),
          child: const Text('取消'),
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _spot = picked);
  }

  Future<void> _pickTimeWindow() async {
    if (_submitting) return;
    final picked = await _pickOption<int>(
      title: '多久内出发',
      options: [
        for (final minutes in _timeWindows)
          (
            key: 'quick-match-time-$minutes',
            label: '$minutes 分钟内出发',
            value: minutes,
          ),
      ],
    );
    if (picked != null && mounted) setState(() => _timeWindow = picked);
  }

  Future<void> _pickDistance() async {
    if (_submitting) return;
    final picked = await _pickOption<int>(
      title: '距离范围',
      options: [
        for (var i = 0; i < _distanceChoices.length; i++)
          (
            key: 'quick-match-distance-$i',
            label: _distanceChoices[i].label,
            value: i,
          ),
      ],
    );
    if (picked != null && mounted) setState(() => _distanceIndex = picked);
  }

  Future<void> _pickPace() async {
    if (_submitting) return;
    final picked = await _pickOption<int>(
      title: '配速范围',
      options: [
        for (var i = 0; i < _paceChoices.length; i++)
          (key: 'quick-match-pace-$i', label: _paceChoices[i].label, value: i),
      ],
    );
    if (picked != null && mounted) setState(() => _paceIndex = picked);
  }

  Future<T?> _pickOption<T>({
    required String title,
    required List<({String key, String label, T value})> options,
  }) {
    return showCupertinoModalPopup<T>(
      context: context,
      builder: (sheetContext) => CupertinoActionSheet(
        title: Text(title),
        actions: [
          for (final option in options)
            CupertinoActionSheetAction(
              key: ValueKey(option.key),
              onPressed: () => Navigator.of(sheetContext).pop(option.value),
              child: Text(option.label),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(sheetContext).pop(),
          child: const Text('取消'),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final spot = _spot;
    if (spot == null) {
      setState(() => _error = '这个校区还没有集合点');
      return;
    }
    final distance = _distanceChoices[_distanceIndex];
    final pace = _paceChoices[_paceIndex];
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final result = await widget.matchmaker.match(
        RoomMatchRequest(
          campusId: widget.campus.id,
          spotId: spot.id,
          spotName: spot.name,
          timeWindowMinutes: _timeWindow,
          maxMembers: _maxMembers,
          distanceMinKm: distance.min,
          distanceMaxKm: distance.max,
          paceMinS: pace.min,
          paceMaxS: pace.max,
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } on RoomRateLimitedException {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = '操作太频繁，请稍后再试';
      });
    } on RoomMatchException catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = switch (error.kind) {
          RoomMatchError.disabled => '快速匹配暂未开启：需要先配置轻云房间服务',
          RoomMatchError.invalidRequest => '匹配范围不合法，请调整后再试',
          RoomMatchError.network => '网络连接失败，请检查网络后重试',
          RoomMatchError.invalidResponse => '匹配服务返回异常，请稍后重试',
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = '匹配失败，请重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final sheetMaxHeight = math.max(
      240.0,
      MediaQuery.sizeOf(context).height * 0.9 - bottomInset,
    );
    final spots = widget.campus.spots;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: sheetMaxHeight),
          child: Container(
            decoration: BoxDecoration(
              color: c.bg,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppRadius.l),
              ),
              boxShadow: [
                BoxShadow(
                  color: CupertinoColors.black.withValues(alpha: 0.15),
                  blurRadius: 24,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.page,
                  AppSpacing.s2,
                  AppSpacing.page,
                  AppSpacing.s2,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: AppSpacing.minTouch,
                      child: Row(
                        children: [
                          Text(
                            '快速匹配',
                            style: AppText.title.copyWith(color: c.textPrimary),
                          ),
                          const Spacer(),
                          CupertinoButton(
                            key: const ValueKey('quick-match-cancel'),
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, AppSpacing.minTouch),
                            onPressed: _submitting
                                ? null
                                : () => Navigator.of(context).pop(),
                            child: Text(
                              '取消',
                              style: AppText.body.copyWith(color: c.accent),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s1),
                    Text(
                      '选好范围后开始匹配：同校区、条件合适的人会自动进同一间房；没有合适的就由你创建，其他人可以直接匹配进来。',
                      key: const ValueKey('quick-match-hint'),
                      style: AppText.caption.copyWith(color: c.textSecondary),
                    ),
                    const SizedBox(height: AppSpacing.s2),
                    _FieldLabel('集合点'),
                    if (spots.isEmpty)
                      Text(
                        '这个校区还没有集合点。',
                        style: AppText.caption.copyWith(color: c.textSecondary),
                      )
                    else
                      _PickerRow(
                        key: const ValueKey('quick-match-spot-row'),
                        value: _spot?.name ?? '',
                        onTap: _pickSpot,
                      ),
                    const SizedBox(height: AppSpacing.s2),
                    _FieldLabel('出发时间窗'),
                    _PickerRow(
                      key: const ValueKey('quick-match-time-row'),
                      value: '$_timeWindow 分钟内出发',
                      onTap: _pickTimeWindow,
                    ),
                    const SizedBox(height: AppSpacing.s2),
                    _FieldLabel('距离范围'),
                    _PickerRow(
                      key: const ValueKey('quick-match-distance-row'),
                      value: _distanceChoices[_distanceIndex].label,
                      onTap: _pickDistance,
                    ),
                    const SizedBox(height: AppSpacing.s2),
                    _FieldLabel('配速范围'),
                    _PickerRow(
                      key: const ValueKey('quick-match-pace-row'),
                      value: _paceChoices[_paceIndex].label,
                      onTap: _pickPace,
                    ),
                    const SizedBox(height: AppSpacing.s2),
                    Row(
                      children: [
                        const Expanded(child: _FieldLabel('人数上限')),
                        _RoundIconButton(
                          key: const ValueKey('quick-match-max-minus'),
                          icon: CupertinoIcons.minus_circle,
                          onTap: _submitting || _maxMembers <= 2
                              ? null
                              : () => setState(() => _maxMembers--),
                        ),
                        SizedBox(
                          width: 72,
                          child: Text(
                            '$_maxMembers 人',
                            key: const ValueKey('quick-match-max-value'),
                            textAlign: TextAlign.center,
                            style: AppText.body.copyWith(color: c.textPrimary),
                          ),
                        ),
                        _RoundIconButton(
                          key: const ValueKey('quick-match-max-plus'),
                          icon: CupertinoIcons.plus_circle,
                          onTap: _submitting || _maxMembers >= 20
                              ? null
                              : () => setState(() => _maxMembers++),
                        ),
                      ],
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: AppSpacing.s1),
                      Text(
                        _error!,
                        key: const ValueKey('quick-match-error'),
                        style: AppText.caption.copyWith(color: c.textPrimary),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.s3),
                    PrimaryButton(
                      key: const ValueKey('quick-match-submit'),
                      label: _submitting ? '匹配中…' : '开始匹配',
                      onPressed: _submitting || spots.isEmpty ? null : _submit,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s1),
      child: Text(
        label,
        style: AppText.caption.copyWith(color: c.textSecondary),
      ),
    );
  }
}

class _PickerRow extends StatelessWidget {
  const _PickerRow({super.key, required this.value, required this.onTap});

  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: AppSpacing.minTouch),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s2),
          decoration: BoxDecoration(
            color: c.bgSecondary,
            borderRadius: BorderRadius.circular(AppRadius.s),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body.copyWith(color: c.textPrimary),
                ),
              ),
              Icon(
                CupertinoIcons.chevron_forward,
                size: 20,
                color: c.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({super.key, required this.icon, this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final enabled = onTap != null;
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(AppSpacing.minTouch, AppSpacing.minTouch),
      onPressed: onTap,
      child: Icon(icon, size: 28, color: enabled ? c.accent : c.textTertiary),
    );
  }
}
