import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/glass_option_sheet.dart';
import '../../../core/widgets/glass_sheet_surface.dart';
import '../../../core/widgets/ios_form_card.dart';
import '../../../core/widgets/primary_button.dart';
import '../../campus/domain/campus.dart';
import '../data/room_draft_store.dart';
import '../data/room_repository.dart';
import '../domain/run_room.dart';
import 'room_text.dart';

/// 创建房间 sheet（蓝图 §7.5 D）：集合点 / 出发时间 / 距离（可选）/ 配速（可选）/
/// 人数上限（默认 4）/ 备注 → 「创建」→ 返回创建好的 [RunRoom]。
///
/// 打开时用本机上次成功创建的房间草稿预填；创建成功后再更新草稿。
Future<RunRoom?> showCreateRoomSheet(
  BuildContext context, {
  required Campus campus,
  required RoomRepository repository,
  DateTime Function()? clock,
  RoomDraftStore? draftStore,
}) async {
  final store = draftStore ?? const SharedPreferencesRoomDraftStore();
  RoomDraft? draft;
  try {
    draft = await store.read();
  } catch (_) {
    draft = null;
  }
  if (!context.mounted) return null;
  final colors = AppColors.of(context);
  return showCupertinoModalPopup<RunRoom>(
    context: context,
    barrierColor: colors.scrim,
    builder: (sheetContext) => _RoomFormSheet(
      campus: campus,
      repository: repository,
      clock: clock,
      initialDraft: draft,
      draftStore: store,
    ),
  );
}

/// 编辑已有本机房间的公开字段；
/// 房间码、校区、创建时间与过期时间不变。
Future<RunRoom?> showEditRoomSheet(
  BuildContext context, {
  required Campus campus,
  required RunRoom room,
  required RoomEditable editable,
  DateTime Function()? clock,
}) async {
  final colors = AppColors.of(context);
  return showCupertinoModalPopup<RunRoom>(
    context: context,
    barrierColor: colors.scrim,
    builder: (sheetContext) => _RoomFormSheet(
      campus: campus,
      editable: editable,
      clock: clock,
      editingRoom: room,
    ),
  );
}

class _RoomFormSheet extends StatefulWidget {
  const _RoomFormSheet({
    required this.campus,
    this.repository,
    this.editable,
    this.clock,
    this.initialDraft,
    this.draftStore,
    this.editingRoom,
  }) : assert(
         (editingRoom != null && editable != null) ||
             (editingRoom == null && repository != null && draftStore != null),
         '创建需要 repository 与 draftStore，编辑需要 editingRoom 与 editable',
       );

  final Campus campus;
  final RoomRepository? repository;
  final RoomEditable? editable;
  final DateTime Function()? clock;
  final RoomDraft? initialDraft;
  final RoomDraftStore? draftStore;
  final RunRoom? editingRoom;

  @override
  State<_RoomFormSheet> createState() => _RoomFormSheetState();
}

class _RoomFormSheetState extends State<_RoomFormSheet> {
  final TextEditingController _distanceController = TextEditingController();
  final TextEditingController _paceController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();

  MeetingSpot? _selectedSpot;
  late DateTime _startAt;
  int _maxMembers = 4;
  String? _error;
  bool _submitting = false;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  bool get _isEdit => widget.editingRoom != null;

  /// 编辑匹配池时人数上限不能低于已匹配人数；其他情况最低 2 人。
  int get _minMembers {
    final editing = widget.editingRoom;
    if (editing != null && editing.isPool) {
      return editing.joinedCount.clamp(2, 20).toInt();
    }
    return 2;
  }

  @override
  void initState() {
    super.initState();
    final spots = widget.campus.spots;
    var spot = spots.isEmpty ? null : spots.first;
    final editing = widget.editingRoom;
    if (editing != null) {
      for (final candidate in spots) {
        if (candidate.id == editing.spotId) {
          spot = candidate;
          break;
        }
      }
      _selectedSpot = spot;
      _maxMembers = editing.maxMembers.clamp(_minMembers, 20).toInt();
      final distance = editing.distanceKm;
      if (distance != null) {
        _distanceController.text = _formatDraftDistance(distance);
      }
      _paceController.text = editing.paceText ?? '';
      _noteController.text = editing.note ?? '';
      _startAt = editing.startAt.toLocal();
      return;
    }
    final draft = widget.initialDraft;
    if (draft?.spotId != null) {
      for (final candidate in spots) {
        if (candidate.id == draft!.spotId) {
          spot = candidate;
          break;
        }
      }
    }
    _selectedSpot = spot;
    if (draft != null) {
      _maxMembers = draft.maxMembers.clamp(2, 20).toInt();
      final distance = draft.distanceKm;
      if (distance != null) {
        _distanceController.text = _formatDraftDistance(distance);
      }
      _paceController.text = draft.paceText ?? '';
      _noteController.text = draft.note ?? '';
    }
    final now = _now();
    _startAt = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
    ).add(const Duration(minutes: 30));
  }

  static String _formatDraftDistance(double value) {
    final fixed = value.toStringAsFixed(2);
    return fixed.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  @override
  void dispose() {
    _distanceController.dispose();
    _paceController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickSpot() async {
    final spots = widget.campus.spots;
    if (spots.length <= 1 || _submitting) return;
    final picked = await showGlassOptionSheet<MeetingSpot>(
      context,
      title: '选择集合点',
      options: [
        for (final spot in spots)
          GlassSheetOption(
            label: spot.name,
            value: spot,
            optionKey: ValueKey('room-spot-option-${spot.id}'),
            selected: _selectedSpot?.id == spot.id,
          ),
      ],
    );
    if (picked != null && mounted) {
      setState(() => _selectedSpot = picked);
    }
  }

  Future<void> _pickStartAt() async {
    if (_submitting) return;
    final c = AppColors.of(context);
    final now = _now();
    final maxDate = now.add(const Duration(days: 14));
    final initial = _startAt.isBefore(now)
        ? now
        : (_startAt.isAfter(maxDate) ? maxDate : _startAt);
    var picked = _startAt;
    final result = await showCupertinoModalPopup<DateTime>(
      context: context,
      builder: (pickerContext) => GlassSheetSurface(
        maxHeight: 340,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              SizedBox(
                height: AppSpacing.minTouch,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    CupertinoButton(
                      key: const ValueKey('room-start-done'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s2,
                      ),
                      onPressed: () => Navigator.of(pickerContext).pop(picked),
                      child: Text(
                        '完成',
                        style: AppText.body.copyWith(color: c.accent),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: CupertinoDatePicker(
                  key: const ValueKey('room-start-picker'),
                  mode: CupertinoDatePickerMode.dateAndTime,
                  use24hFormat: true,
                  initialDateTime: initial,
                  minimumDate: now,
                  maximumDate: maxDate,
                  onDateTimeChanged: (value) => picked = value,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() => _startAt = result);
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final spot = _selectedSpot;
    if (spot == null) {
      setState(() => _error = '这个校区还没有集合点');
      return;
    }
    if (!_startAt.isAfter(_now())) {
      setState(() => _error = '出发时间请选现在之后');
      return;
    }
    if (_maxMembers < _minMembers) {
      setState(() => _error = '人数上限不能少于已匹配人数');
      return;
    }

    double? distanceKm;
    final distanceRaw = _distanceController.text.trim().replaceAll(',', '.');
    if (distanceRaw.isNotEmpty) {
      final parsed = double.tryParse(distanceRaw);
      if (parsed == null || !parsed.isFinite || parsed <= 0) {
        setState(() => _error = '距离请填大于 0 的数字（km）');
        return;
      }
      distanceKm = parsed;
    }

    final paceText = _paceController.text.trim();
    final note = _noteController.text.trim();

    setState(() {
      _submitting = true;
      _error = null;
    });

    final editing = widget.editingRoom;
    try {
      final RunRoom room;
      if (editing != null) {
        room = await widget.editable!.update(
          roomId: editing.id,
          spotId: spot.id,
          spotName: spot.name,
          startAt: _startAt,
          maxMembers: _maxMembers,
          distanceKm: distanceKm,
          paceText: paceText.isEmpty ? null : paceText,
          note: note.isEmpty ? null : note,
        );
      } else {
        room = await widget.repository!.create(
          campusId: widget.campus.id,
          spotId: spot.id,
          spotName: spot.name,
          startAt: _startAt,
          maxMembers: _maxMembers,
          distanceKm: distanceKm,
          paceText: paceText.isEmpty ? null : paceText,
          note: note.isEmpty ? null : note,
        );
        if (!mounted) return;
        try {
          await widget.draftStore!.save(
            RoomDraft(
              spotId: spot.id,
              maxMembers: _maxMembers,
              distanceKm: distanceKm,
              paceText: paceText.isEmpty ? null : paceText,
              note: note.isEmpty ? null : note,
            ),
          );
        } catch (_) {
          // 草稿保存失败不影响已创建的房间。
        }
      }
      if (!mounted) return;
      Navigator.of(context).pop(room);
    } on RoomUpdateException catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = switch (error.kind) {
          RoomUpdateError.notFound ||
          RoomUpdateError.expired ||
          RoomUpdateError.forbidden => '房间已失效，无法保存',
          _ => '保存失败，请重试',
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = editing != null ? '保存失败，请重试' : '创建失败，请重试';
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

    return GlassSheetSurface(
      maxHeight: math.min(
        sheetMaxHeight,
        MediaQuery.sizeOf(context).height * 0.9,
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
                      _isEdit ? '编辑房间' : '创建房间',
                      style: AppText.title.copyWith(color: c.textPrimary),
                    ),
                    const Spacer(),
                    CupertinoButton(
                      key: ValueKey(
                        _isEdit ? 'room-edit-cancel' : 'room-create-cancel',
                      ),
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
              const SizedBox(height: AppSpacing.s2),
              IosFormCard(
                child: Column(
                  children: [
                    if (spots.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s2,
                          vertical: AppSpacing.s2,
                        ),
                        child: Text(
                          '这个校区还没有集合点，先补集合点再${_isEdit ? '编辑' : '创建'}房间。',
                          style: AppText.caption.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      )
                    else
                      _TapRow(
                        key: const ValueKey('room-spot-row'),
                        label: '集合点',
                        value: _selectedSpot?.name ?? '',
                        onTap: _pickSpot,
                      ),
                    const IosFormSeparator(),
                    _TapRow(
                      key: const ValueKey('room-start-row'),
                      label: '出发时间',
                      value: formatRoomDateTime(_startAt),
                      onTap: _pickStartAt,
                    ),
                    const IosFormSeparator(),
                    _SheetTextField(
                      key: const ValueKey('room-distance-input'),
                      label: '距离（可选）',
                      controller: _distanceController,
                      placeholder: '如 3.0 km',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                    const IosFormSeparator(),
                    _SheetTextField(
                      key: const ValueKey('room-pace-input'),
                      label: '配速（可选）',
                      controller: _paceController,
                      placeholder: '如 6\'00"',
                    ),
                    const IosFormSeparator(),
                    _MaxMembersRow(
                      label: '人数上限',
                      value: _maxMembers,
                      valueKey: const ValueKey('room-max-value'),
                      minusKey: const ValueKey('room-max-minus'),
                      plusKey: const ValueKey('room-max-plus'),
                      onMinus: _submitting || _maxMembers <= _minMembers
                          ? null
                          : () => setState(() => _maxMembers--),
                      onPlus: _submitting || _maxMembers >= 20
                          ? null
                          : () => setState(() => _maxMembers++),
                    ),
                    const IosFormSeparator(),
                    _SheetTextField(
                      key: const ValueKey('room-note-input'),
                      label: '备注（可选）',
                      controller: _noteController,
                      placeholder: '如 慢跑 3 公里',
                    ),
                  ],
                ),
              ),
              if (_isEdit && _minMembers > 2) ...[
                const SizedBox(height: AppSpacing.s1),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s1,
                  ),
                  child: Text(
                    '已匹配 $_minMembers 人，人数上限不能低于 $_minMembers 人',
                    key: const ValueKey('room-max-min-hint'),
                    style: AppText.caption.copyWith(color: c.textSecondary),
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.s1),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s1,
                  ),
                  child: Text(
                    _error!,
                    key: ValueKey(
                      _isEdit ? 'room-edit-error' : 'room-create-error',
                    ),
                    style: AppText.caption.copyWith(
                      color: c.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.s3),
              PrimaryButton(
                key: ValueKey(
                  _isEdit ? 'room-edit-submit' : 'room-create-submit',
                ),
                label: _isEdit
                    ? (_submitting ? '保存中…' : '保存')
                    : (_submitting ? '创建中…' : '创建'),
                onPressed: _submitting || spots.isEmpty ? null : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TapRow extends StatelessWidget {
  const _TapRow({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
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
              IosFormLabel(label),
              const SizedBox(width: AppSpacing.s1),
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: AppText.body.copyWith(color: c.textSecondary),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                CupertinoIcons.chevron_forward,
                size: 16,
                color: c.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetTextField extends StatelessWidget {
  const _SheetTextField({
    super.key,
    required this.label,
    required this.controller,
    required this.placeholder,
    this.keyboardType,
  });

  final String label;
  final TextEditingController controller;
  final String placeholder;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s2),
        child: Row(
          children: [
            IosFormLabel(label),
            const SizedBox(width: AppSpacing.s1),
            Expanded(
              child: CupertinoTextField(
                controller: controller,
                keyboardType: keyboardType,
                textAlign: TextAlign.right,
                textAlignVertical: TextAlignVertical.center,
                padding: const EdgeInsets.symmetric(vertical: 13),
                style: AppText.body.copyWith(color: c.textPrimary),
                placeholder: placeholder,
                placeholderStyle: AppText.body.copyWith(color: c.textTertiary),
                cursorColor: c.accent,
                decoration: const BoxDecoration(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MaxMembersRow extends StatelessWidget {
  const _MaxMembersRow({
    required this.label,
    required this.value,
    required this.valueKey,
    required this.minusKey,
    required this.plusKey,
    required this.onMinus,
    required this.onPlus,
  });

  final String label;
  final int value;
  final Key valueKey;
  final Key minusKey;
  final Key plusKey;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s2),
        child: Row(
          children: [
            IosFormLabel(label),
            const SizedBox(width: AppSpacing.s1),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _RoundIconButton(
                    key: minusKey,
                    icon: CupertinoIcons.minus_circle,
                    onTap: onMinus,
                  ),
                  SizedBox(
                    width: 64,
                    child: Text(
                      '$value 人',
                      key: valueKey,
                      textAlign: TextAlign.center,
                      style: AppText.body.copyWith(color: c.textPrimary),
                    ),
                  ),
                  _RoundIconButton(
                    key: plusKey,
                    icon: CupertinoIcons.plus_circle,
                    onTap: onPlus,
                  ),
                ],
              ),
            ),
          ],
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
