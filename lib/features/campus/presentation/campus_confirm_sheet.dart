import 'package:flutter/cupertino.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/primary_button.dart';
import '../domain/campus.dart';

/// 确认 sheet（蓝图 §7.5 B）：校区名 + 距离 + 主按钮「在此校区约跑」。
///
/// 只有用户点按主按钮才返回 true；点遮罩 / 下滑关闭都算未确认。
Future<bool?> showCampusConfirmSheet(
  BuildContext context, {
  required Campus campus,
  double? edgeDistanceM,
  double? accuracyM,
}) {
  final colors = AppColors.of(context);
  return showCupertinoModalPopup<bool>(
    context: context,
    barrierColor: colors.scrim,
    builder: (sheetContext) => _CampusConfirmSheet(
      campus: campus,
      edgeDistanceM: edgeDistanceM,
      accuracyM: accuracyM,
    ),
  );
}

class _CampusConfirmSheet extends StatelessWidget {
  const _CampusConfirmSheet({
    required this.campus,
    this.edgeDistanceM,
    this.accuracyM,
  });

  final Campus campus;
  final double? edgeDistanceM;
  final double? accuracyM;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final hasDistance = edgeDistanceM != null && accuracyM != null;
    return Align(
      alignment: Alignment.bottomCenter,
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
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.s3,
              AppSpacing.page,
              AppSpacing.s2,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  campus.displayName,
                  style: AppText.title.copyWith(color: c.textPrimary),
                ),
                if (hasDistance) ...[
                  const SizedBox(height: AppSpacing.s1),
                  Text(
                    '距你约 ${edgeDistanceM!.round()} m'
                    '（定位精度 ±${accuracyM!.round()} m）',
                    style: AppText.caption.copyWith(color: c.textSecondary),
                  ),
                ],
                const SizedBox(height: AppSpacing.s3),
                PrimaryButton(
                  label: '在此校区约跑',
                  onPressed: () => Navigator.of(context).pop(true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}