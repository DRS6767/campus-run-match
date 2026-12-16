import 'package:flutter/cupertino.dart';

import '../theme/app_tokens.dart';

/// 次要按钮：bgSecondary 底 + textPrimary 文字，高度固定 44。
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
    return SizedBox(
      height: AppSpacing.minTouch,
      child: CupertinoButton(
        padding: padding,
        color: c.bgSecondary,
        disabledColor: c.bgSecondary,
        borderRadius: BorderRadius.circular(AppRadius.s),
        onPressed: onPressed,
        child: Text(
          label,
          style: AppText.body.copyWith(
            color: enabled ? c.textPrimary : c.textTertiary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}