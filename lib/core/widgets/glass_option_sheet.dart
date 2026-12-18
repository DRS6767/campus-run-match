import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../theme/app_tokens.dart';

/// 玻璃单选表中的一个选项。
class GlassSheetOption<T> {
  const GlassSheetOption({
    required this.label,
    required this.value,
    this.optionKey,
    this.selected = false,
  });

  final String label;
  final T value;
  final Key? optionKey;
  final bool selected;
}

/// 真实液态玻璃单选弹层：`GlassModalSheet` 贴合内容高度，内部可滚动，
/// 适合集合点（42 个）、目标配速、跑量目标等可能很长的列表。
///
/// 选项保留调用方传入的 `optionKey`，返回被点中的值；取消或下滑关闭返回 null。
Future<T?> showGlassOptionSheet<T>(
  BuildContext context, {
  required String title,
  String? message,
  required List<GlassSheetOption<T>> options,
  String cancelLabel = '取消',
}) {
  return GlassModalSheet.show<T>(
    context: context,
    detents: const {GlassSheetDetent.fitted},
    builder: (sheetContext) => _GlassOptionSheetBody<T>(
      title: title,
      message: message,
      options: options,
      cancelLabel: cancelLabel,
    ),
  );
}

class _GlassOptionSheetBody<T> extends StatelessWidget {
  const _GlassOptionSheetBody({
    required this.title,
    required this.message,
    required this.options,
    required this.cancelLabel,
  });

  final String title;
  final String? message;
  final List<GlassSheetOption<T>> options;
  final String cancelLabel;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;
    return InheritedGlassSurfaceStyle(
      surfaceStyle: GlassSurfaceStyle.solid,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.page,
                  AppSpacing.s2,
                  AppSpacing.page,
                  AppSpacing.s1,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: AppText.title.copyWith(color: c.textPrimary),
                    ),
                    if (message != null) ...[
                      const SizedBox(height: AppSpacing.s1),
                      Text(
                        message!,
                        textAlign: TextAlign.center,
                        style: AppText.caption.copyWith(color: c.textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final option in options)
                        _OptionRow<T>(option: option),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.page,
                  AppSpacing.s1,
                  AppSpacing.page,
                  AppSpacing.s2,
                ),
                child: CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, AppSpacing.minTouch),
                  pressedOpacity: 0.55,
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    Navigator.of(context).pop();
                  },
                  child: Container(
                    width: double.infinity,
                    height: AppSpacing.minTouch,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.bgSecondary,
                      borderRadius: BorderRadius.circular(AppRadius.l),
                    ),
                    child: Text(
                      cancelLabel,
                      style: AppText.body.copyWith(
                        color: c.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OptionRow<T> extends StatelessWidget {
  const _OptionRow({required this.option});

  final GlassSheetOption<T> option;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Semantics(
      button: true,
      selected: option.selected,
      child: CupertinoButton(
        key: option.optionKey,
        padding: EdgeInsets.zero,
        minimumSize: const Size(0, AppSpacing.minTouch),
        pressedOpacity: 0.55,
        onPressed: () {
          HapticFeedback.selectionClick();
          Navigator.of(context).pop(option.value);
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: AppSpacing.minTouch),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.separator, width: 0.5)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  option.label,
                  style: AppText.body.copyWith(
                    color: option.selected ? c.accent : c.textPrimary,
                    fontWeight: option.selected
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ),
              if (option.selected)
                Icon(CupertinoIcons.check_mark, size: 18, color: c.accent),
            ],
          ),
        ),
      ),
    );
  }
}
