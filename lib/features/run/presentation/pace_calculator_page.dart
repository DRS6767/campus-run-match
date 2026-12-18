import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/ios_form_card.dart';
import '../../../core/widgets/liquid_glass_page.dart';
import '../domain/pace_math.dart';
import '../domain/run_session.dart';

enum _PaceMode { pace, time, distance }

/// 配速工具：算配速 / 算用时 / 算距离，纯本地实时计算。
class PaceCalculatorPage extends StatefulWidget {
  const PaceCalculatorPage({super.key});

  @override
  State<PaceCalculatorPage> createState() => _PaceCalculatorPageState();
}

class _PaceCalculatorPageState extends State<PaceCalculatorPage> {
  final TextEditingController _distanceController = TextEditingController();
  final TextEditingController _hoursController = TextEditingController();
  final TextEditingController _minutesController = TextEditingController();
  final TextEditingController _secondsController = TextEditingController();
  final TextEditingController _paceMinutesController = TextEditingController();
  final TextEditingController _paceSecondsController = TextEditingController();

  _PaceMode _mode = _PaceMode.pace;

  @override
  void dispose() {
    _distanceController.dispose();
    _hoursController.dispose();
    _minutesController.dispose();
    _secondsController.dispose();
    _paceMinutesController.dispose();
    _paceSecondsController.dispose();
    super.dispose();
  }

  double? _parseDistance() {
    final raw = _distanceController.text.trim().replaceAll(',', '.');
    if (raw.isEmpty) return null;
    final value = double.tryParse(raw);
    if (value == null || !value.isFinite || value <= 0) return null;
    return value;
  }

  /// 校验分 / 秒必须落在 0–59；空白按 0 处理。
  bool _partsInRange(Iterable<String> parts) {
    for (final raw in parts) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      final value = int.tryParse(trimmed);
      if (value == null || value < 0 || value > 59) return false;
    }
    return true;
  }

  int? _parseDurationSeconds() {
    if (!_partsInRange([_minutesController.text, _secondsController.text])) {
      return null;
    }
    final hours = int.tryParse(_hoursController.text.trim()) ?? 0;
    final minutes = int.tryParse(_minutesController.text.trim()) ?? 0;
    final seconds = int.tryParse(_secondsController.text.trim()) ?? 0;
    final total = hours * 3600 + minutes * 60 + seconds;
    return total > 0 ? total : null;
  }

  double? _parsePaceSPerKm() {
    if (!_partsInRange([_paceSecondsController.text])) return null;
    final minutes = int.tryParse(_paceMinutesController.text.trim()) ?? 0;
    final seconds = int.tryParse(_paceSecondsController.text.trim()) ?? 0;
    final total = minutes * 60 + seconds;
    return total > 0 ? total.toDouble() : null;
  }

  String? _errorMessage() {
    final needsDistance = _mode != _PaceMode.distance;
    final needsDuration = _mode != _PaceMode.time;
    final needsPace = _mode != _PaceMode.pace;

    if (needsDistance) {
      final raw = _distanceController.text.trim();
      if (raw.isNotEmpty) {
        final normalized = raw.replaceAll(',', '.');
        final value = double.tryParse(normalized);
        if (value == null || !value.isFinite) {
          return '距离请填数字，如 5 或 5.5';
        }
        if (value <= 0) return '距离需要大于 0';
      }
    }
    if (needsDuration &&
        !_partsInRange([_minutesController.text, _secondsController.text])) {
      return '分和秒请填 0–59';
    }
    if (needsPace && !_partsInRange([_paceSecondsController.text])) {
      return '配速的秒请填 0–59';
    }
    return null;
  }

  String? _resultText(String? error) {
    if (error != null) return null;
    switch (_mode) {
      case _PaceMode.pace:
        final distance = _parseDistance();
        final duration = _parseDurationSeconds();
        if (distance == null || duration == null) return null;
        final pace = PaceMath.paceSPerKm(
          distanceKm: distance,
          durationS: duration,
        );
        return pace == null ? null : formatRunPace(pace);
      case _PaceMode.time:
        final distance = _parseDistance();
        final pace = _parsePaceSPerKm();
        if (distance == null || pace == null) return null;
        final seconds = PaceMath.durationSeconds(
          distanceKm: distance,
          paceSPerKm: pace,
        );
        return seconds == null ? null : formatRunDuration(seconds);
      case _PaceMode.distance:
        final duration = _parseDurationSeconds();
        final pace = _parsePaceSPerKm();
        if (duration == null || pace == null) return null;
        final km = PaceMath.distanceKm(durationS: duration, paceSPerKm: pace);
        return km == null ? null : '${km.toStringAsFixed(2)} km';
    }
  }

  String _resultLabel() {
    switch (_mode) {
      case _PaceMode.pace:
        return '配速（每公里）';
      case _PaceMode.time:
        return '预计用时';
      case _PaceMode.distance:
        return '可跑距离';
    }
  }

  String _placeholder() {
    switch (_mode) {
      case _PaceMode.pace:
        return '--\'--"';
      case _PaceMode.time:
        return '--:--';
      case _PaceMode.distance:
        return '--.-- km';
    }
  }

  void _recompute(String _) => setState(() {});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final error = _errorMessage();
    final result = _resultText(error);

    return LiquidGlassPage(
      title: '配速工具',
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.s2,
            AppSpacing.page,
            AppSpacing.s3,
          ),
          children: [
            _buildModeSelector(c),
            const SizedBox(height: AppSpacing.s2),
            IosFormCard(child: Column(children: _buildInputs(c))),
            if (error != null) ...[
              const SizedBox(height: AppSpacing.s1),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s1),
                child: Text(
                  error,
                  key: const ValueKey('pace-error'),
                  style: AppText.caption.copyWith(
                    color: c.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.s3),
            GlassCard(
              padding: const EdgeInsets.all(AppSpacing.s2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _resultLabel(),
                    style: AppText.caption.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: AppSpacing.s1),
                  Text(
                    result ?? _placeholder(),
                    key: const ValueKey('pace-result'),
                    style: AppText.display.copyWith(color: c.textPrimary),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.s2),
            Text(
              '按每公里配速计算；结果四舍五入到秒。空白输入项按 0 处理。',
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModeSelector(AppColors c) {
    Widget tab(_PaceMode mode, String label) {
      final selected = _mode == mode;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: CupertinoButton(
            key: ValueKey('pace-mode-${mode.index}'),
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, AppSpacing.minTouch),
            pressedOpacity: 0.55,
            onPressed: () {
              if (_mode == mode) return;
              HapticFeedback.selectionClick();
              setState(() => _mode = mode);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              height: AppSpacing.minTouch,
              alignment: Alignment.center,
              decoration: selected
                  ? BoxDecoration(
                      color: c.bg,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: const <BoxShadow>[
                        BoxShadow(
                          color: Color(0x12000000),
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ],
                    )
                  : null,
              child: Text(
                label,
                style: AppText.body.copyWith(
                  color: selected ? c.textPrimary : c.textSecondary,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: c.bgSecondary,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: c.separator.withValues(alpha: 0.55),
          width: 0.5,
        ),
      ),
      child: Row(
        children: [
          tab(_PaceMode.pace, '算配速'),
          tab(_PaceMode.time, '算用时'),
          tab(_PaceMode.distance, '算距离'),
        ],
      ),
    );
  }

  List<Widget> _buildInputs(AppColors c) {
    switch (_mode) {
      case _PaceMode.pace:
        return [
          _FormInputRow(label: '距离（km）', child: _distanceField()),
          const IosFormSeparator(),
          _UnitInputSection(
            label: '用时',
            children: [
              _part('时', const ValueKey('pace-hours-input'), _hoursController),
              _part(
                '分',
                const ValueKey('pace-minutes-input'),
                _minutesController,
              ),
              _part(
                '秒',
                const ValueKey('pace-seconds-input'),
                _secondsController,
              ),
            ],
          ),
        ];
      case _PaceMode.time:
        return [
          _FormInputRow(label: '距离（km）', child: _distanceField()),
          const IosFormSeparator(),
          _UnitInputSection(
            label: '目标配速（每公里）',
            children: [
              _part(
                '分',
                const ValueKey('pace-pace-minutes-input'),
                _paceMinutesController,
              ),
              _part(
                '秒',
                const ValueKey('pace-pace-seconds-input'),
                _paceSecondsController,
              ),
            ],
          ),
        ];
      case _PaceMode.distance:
        return [
          _UnitInputSection(
            label: '用时',
            children: [
              _part('时', const ValueKey('pace-hours-input'), _hoursController),
              _part(
                '分',
                const ValueKey('pace-minutes-input'),
                _minutesController,
              ),
              _part(
                '秒',
                const ValueKey('pace-seconds-input'),
                _secondsController,
              ),
            ],
          ),
          const IosFormSeparator(),
          _UnitInputSection(
            label: '目标配速（每公里）',
            children: [
              _part(
                '分',
                const ValueKey('pace-pace-minutes-input'),
                _paceMinutesController,
              ),
              _part(
                '秒',
                const ValueKey('pace-pace-seconds-input'),
                _paceSecondsController,
              ),
            ],
          ),
        ];
    }
  }

  Widget _distanceField() {
    return _InputField(
      key: const ValueKey('pace-distance-input'),
      controller: _distanceController,
      placeholder: '如 5',
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      formatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
        LengthLimitingTextInputFormatter(6),
      ],
      onChanged: _recompute,
    );
  }

  Widget _part(String label, Key key, TextEditingController controller) {
    final c = AppColors.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 4),
            child: Text(
              label,
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
          ),
          _InputField(
            key: key,
            controller: controller,
            placeholder: '0',
            keyboardType: TextInputType.number,
            formatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(2),
            ],
            onChanged: _recompute,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _FormInputRow extends StatelessWidget {
  const _FormInputRow({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s2),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          children: [
            IosFormLabel(label),
            const SizedBox(width: AppSpacing.s1),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}

class _UnitInputSection extends StatelessWidget {
  const _UnitInputSection({required this.label, required this.children});

  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final rowChildren = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) rowChildren.add(const SizedBox(width: AppSpacing.s1));
      rowChildren.add(children[i]);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s2,
        vertical: 12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: AppText.body.copyWith(color: c.textPrimary)),
          const SizedBox(height: AppSpacing.s1),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: rowChildren,
          ),
        ],
      ),
    );
  }
}

class _InputField extends StatelessWidget {
  const _InputField({
    super.key,
    required this.controller,
    required this.placeholder,
    required this.keyboardType,
    required this.formatters,
    required this.onChanged,
    this.textAlign = TextAlign.right,
  });

  final TextEditingController controller;
  final String placeholder;
  final TextInputType keyboardType;
  final List<TextInputFormatter> formatters;
  final ValueChanged<String> onChanged;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return SizedBox(
      height: 40,
      child: CupertinoTextField(
        controller: controller,
        keyboardType: keyboardType,
        inputFormatters: formatters,
        onChanged: onChanged,
        textAlign: textAlign,
        textAlignVertical: TextAlignVertical.center,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        style: AppText.body.copyWith(color: c.textPrimary),
        placeholder: placeholder,
        placeholderStyle: AppText.body.copyWith(color: c.textTertiary),
        cursorColor: c.accent,
        decoration: BoxDecoration(
          color: c.bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: c.separator.withValues(alpha: 0.45),
            width: 0.5,
          ),
        ),
      ),
    );
  }
}
