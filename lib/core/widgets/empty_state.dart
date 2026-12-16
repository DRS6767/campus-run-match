import 'package:flutter/cupertino.dart';

import '../theme/app_tokens.dart';
import 'primary_button.dart';

/// 空状态：一个标题 + 至多一行说明 + 主操作（可选一个次要操作），不塞长文。
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    this.icon,
    required this.title,
    this.message,
    this.primaryLabel,
    this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
  });

  final IconData? icon;
  final String title;
  final String? message;
  final String? primaryLabel;
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.page),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 44, color: c.textTertiary),
              const SizedBox(height: AppSpacing.s2),
            ],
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
            if (primaryLabel != null) ...[
              const SizedBox(height: AppSpacing.s3),
              PrimaryButton(label: primaryLabel!, onPressed: onPrimary),
            ],
            if (secondaryLabel != null) ...[
              const SizedBox(height: AppSpacing.s1),
              SizedBox(
                height: AppSpacing.minTouch,
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s2,
                  ),
                  onPressed: onSecondary,
                  child: Text(
                    secondaryLabel!,
                    style: AppText.body.copyWith(color: c.accent),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}