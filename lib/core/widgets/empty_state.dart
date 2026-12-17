import 'package:flutter/cupertino.dart';

import '../theme/app_tokens.dart';
import 'primary_button.dart';
import 'secondary_button.dart';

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
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(icon, size: 30, color: c.accent),
              ),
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
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: SizedBox(
                  width: double.infinity,
                  child: PrimaryButton(
                    label: primaryLabel!,
                    onPressed: onPrimary,
                  ),
                ),
              ),
            ],
            if (secondaryLabel != null) ...[
              const SizedBox(height: AppSpacing.s1),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: SizedBox(
                  width: double.infinity,
                  child: SecondaryButton(
                    label: secondaryLabel!,
                    onPressed: onSecondary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s2,
                    ),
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
