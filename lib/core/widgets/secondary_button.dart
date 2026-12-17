import 'package:flutter/cupertino.dart';

import '../theme/app_tokens.dart';
import 'glass.dart';

/// 次要按钮：玻璃底 + 描边 + textPrimary 文字，高度固定 44。
class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.padding = const EdgeInsets.symmetric(horizontal: AppSpacing.s3),
  });

  final String label;
  final VoidCallback? onPressed;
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
        blurSigma: 14,
        shadow: true,
        child: CupertinoButton(
          padding: padding,
          borderRadius: BorderRadius.circular(radius),
          onPressed: onPressed,
          child: Text(
            label,
            style: AppText.body.copyWith(
              color: enabled ? c.textPrimary : c.textTertiary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
