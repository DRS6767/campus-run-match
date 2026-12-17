import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../theme/app_tokens.dart';
import 'glass.dart';

/// 次要按钮：玻璃底 + 描边 + textPrimary 文字，高度固定 44。
/// [destructive] 为 true 时文字与描边使用 danger 红，用于退出 / 删除等不可逆操作。
class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.padding = const EdgeInsets.symmetric(horizontal: AppSpacing.s3),
    this.destructive = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final EdgeInsetsGeometry padding;
  final bool destructive;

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
        tintColor: destructive && enabled ? c.danger : null,
        tintStrength: destructive && enabled ? 0.16 : 1.0,
        borderColor: destructive && enabled
            ? c.danger.withValues(alpha: 0.38)
            : null,
        blurSigma: 14,
        shadow: true,
        child: CupertinoButton(
          padding: padding,
          borderRadius: BorderRadius.circular(radius),
          onPressed: destructive && enabled
              ? () {
                  HapticFeedback.mediumImpact();
                  onPressed!();
                }
              : onPressed,
          child: Text(
            label,
            style: AppText.body.copyWith(
              color: enabled
                  ? (destructive ? c.danger : c.textPrimary)
                  : c.textTertiary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
