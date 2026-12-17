import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import '../../../core/theme/app_tokens.dart';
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

/// 编辑已有房间（本机房间或本机拥有的轻云房间）的公开字段；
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
    final picked = await showCupertinoModalPopup<MeetingSpot>(
      context: context,
      builder: (sheetContext) => CupertinoActionSheet(
        title: const Text('选择集合点'),
        actions: [
          for (final spot in spots)
            CupertinoActionSheetAction(
              key: ValueKey('room-spot-option-${spot.id}'),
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
      builder: (pickerContext) => Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          height: 320,
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppRadius.l),
            ),
          ),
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
                        onPressed: () =>
                            Navigator.of(pickerContext).pop(picked),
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
    } on RoomRateLimitedException {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = '操作太频繁，请稍后再试';
      });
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
                            _isEdit ? '编辑房间' : '创建房间',
                            style: AppText.title.copyWith(color: c.textPrimary),
                          ),
                          const Spacer(),
                          CupertinoButton(
                            key: ValueKey(
                              _isEdit
                                  ? 'room-edit-cancel'
                                  : 'room-create-cancel',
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
                    const SizedBox(height: AppSpacing.s1),
                    _FieldLabel('集合点'),
                    if (spots.isEmpty)
                      Text(
                        '这个校区还没有集合点，先补集合点再${_isEdit ? '编辑' : '创建'}房间。',
                        style: AppText.caption.copyWith(color: c.textSecondary),
                      )
                    else
                      _TapRow(
                        key: const ValueKey('room-spot-row'),
                        value: _selectedSpot?.name ?? '',
                        onTap: _pickSpot,
                      ),
                    const SizedBox(height: AppSpacing.s2),
                    _FieldLabel('出发时间'),
                    _TapRow(
                      key: const ValueKey('room-start-row'),
                      value: formatRoomDateTime(_startAt),
                      onTap: _pickStartAt,
                    ),
                    const SizedBox(height: AppSpacing.s2),
                    _FieldLabel('距离（可选）'),
                    _SheetTextField(
                      key: const ValueKey('room-distance-input'),
                      controller: _distanceController,
                      placeholder: '如 3.0 km',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s2),
                    _FieldLabel('配速（可选）'),
                    _SheetTextField(
                      key: const ValueKey('room-pace-input'),
                      controller: _paceController,
                      placeholder: '如 6\'00"',
                    ),
                    const SizedBox(height: AppSpacing.s2),
                    Row(
                      children: [
                        const Expanded(child: _FieldLabel('人数上限')),
                        _RoundIconButton(
                          key: const ValueKey('room-max-minus'),
                          icon: CupertinoIcons.minus_circle,
                          onTap: _submitting || _maxMembers <= _minMembers
                              ? null
                              : () => setState(() => _maxMembers--),
                        ),
                        SizedBox(
                          width: 72,
                          child: Text(
                            '$_maxMembers 人',
                            key: const ValueKey('room-max-value'),
                            textAlign: TextAlign.center,
                            style: AppText.body.copyWith(color: c.textPrimary),
                          ),
                        ),
                        _RoundIconButton(
                          key: const ValueKey('room-max-plus'),
                          icon: CupertinoIcons.plus_circle,
                          onTap: _submitting || _maxMembers >= 20
                              ? null
                              : () => setState(() => _maxMembers++),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.s2),
                    if (_isEdit && _minMembers > 2) ...[
                      Text(
                        '已匹配 $_minMembers 人，人数上限不能低于 $_minMembers 人',
                        key: const ValueKey('room-max-min-hint'),
                        style: AppText.caption.copyWith(color: c.textSecondary),
                      ),
                      const SizedBox(height: AppSpacing.s2),
                    ],
                    _FieldLabel('备注（可选）'),
                    _SheetTextField(
                      key: const ValueKey('room-note-input'),
                      controller: _noteController,
                      placeholder: '如 慢跑 3 公里',
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: AppSpacing.s1),
                      Text(
                        _error!,
                        key: ValueKey(
                          _isEdit ? 'room-edit-error' : 'room-create-error',
                        ),
                        style: AppText.caption.copyWith(color: c.textPrimary),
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

class _TapRow extends StatelessWidget {
  const _TapRow({super.key, required this.value, required this.onTap});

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

class _SheetTextField extends StatelessWidget {
  const _SheetTextField({
    super.key,
    required this.controller,
    required this.placeholder,
    this.keyboardType,
  });

  final TextEditingController controller;
  final String placeholder;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return SizedBox(
      height: AppSpacing.minTouch,
      child: CupertinoTextField(
        controller: controller,
        keyboardType: keyboardType,
        textAlignVertical: TextAlignVertical.center,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s2),
        style: AppText.body.copyWith(color: c.textPrimary),
        placeholder: placeholder,
        placeholderStyle: AppText.body.copyWith(color: c.textTertiary),
        decoration: BoxDecoration(
          color: c.bgSecondary,
          borderRadius: BorderRadius.circular(AppRadius.s),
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
