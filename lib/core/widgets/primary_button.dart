import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../theme/app_tokens.dart';
import 'glass.dart';

/// 主按钮：唯一使用强调色玻璃底的按钮，高度固定 44。
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.padding = const EdgeInsets.symmetric(horizontal: AppSpacing.s3),
  });

  final String label;
  final VoidCallback? onPressed;

  /// 按钮内边距，默认水平 24（[AppSpacing.s3]）。
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final enabled = onPressed != null;
    const radius = AppSpacing.minTouch / 2;
    return SizedBox(
      height: AppSpacing.minTouch,
      child: GlassSurface(
        level: enabled ? GlassLevel.strong : GlassLevel.subtle,
        borderRadius: radius,
        padding: EdgeInsets.zero,
        tintColor: enabled ? c.accent : null,
        tintStrength: 1.0,
        borderColor: enabled ? c.glassAccentBorder : c.glassBorder,
        highlightColor: enabled ? c.glassAccentHighlight : c.glassHighlight,
        blurSigma: 14,
        shadow: true,
        child: CupertinoButton(
          padding: padding,
          borderRadius: BorderRadius.circular(radius),
          onPressed: onPressed == null
              ? null
              : () {
                  HapticFeedback.mediumImpact();
                  onPressed!();
                },
          child: Text(
            label,
            style: AppText.body.copyWith(
              color: enabled ? c.onAccent : c.textTertiary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
