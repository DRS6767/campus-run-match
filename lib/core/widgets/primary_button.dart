import 'package:flutter/cupertino.dart';

import '../theme/app_tokens.dart';

/// 主按钮：唯一使用强调色作底色的按钮，高度固定 44。
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final enabled = onPressed != null;
    return SizedBox(
      height: AppSpacing.minTouch,
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s3),
        color: c.accent,
        disabledColor: c.bgSecondary,
        borderRadius: BorderRadius.circular(AppRadius.s),
        onPressed: onPressed,
        child: Text(
          label,
          style: AppText.body.copyWith(
            color: enabled ? c.onAccent : c.textTertiary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}