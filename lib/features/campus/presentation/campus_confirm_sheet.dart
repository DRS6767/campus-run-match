import 'package:flutter/cupertino.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/ios_list.dart';
import '../../../core/widgets/primary_button.dart';
import '../domain/campus.dart';

/// 确认 sheet（蓝图 §7.5 B）：校区名 + 距离 + 主按钮「在此校区约跑」。
///
/// 使用 liquid_glass_widgets 的 `GlassModalSheet`（fitted detent），玻璃面板
/// 随内容高度贴合底部并保留真实折射；只有用户点按主按钮才返回 true，
/// 点遮罩 / 下滑关闭都算未确认。
Future<bool?> showCampusConfirmSheet(
  BuildContext context, {
  required Campus campus,
  double? edgeDistanceM,
  double? accuracyM,
}) {
  return GlassModalSheet.show<bool>(
    context: context,
    detents: const {GlassSheetDetent.fitted},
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
    return InheritedGlassSurfaceStyle(
      surfaceStyle: GlassSurfaceStyle.solid,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.s1,
            AppSpacing.page,
            AppSpacing.s2,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const IosIconTile(CupertinoIcons.location_fill),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          campus.displayName,
                          style: AppText.title.copyWith(color: c.textPrimary),
                        ),
                        if (hasDistance) ...[
                          const SizedBox(height: 2),
                          Text(
                            '距你约 ${edgeDistanceM!.round()} m'
                            '（定位精度 ±${accuracyM!.round()} m）',
                            style: AppText.caption.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.s3),
              PrimaryButton(
                label: '在此校区约跑',
                onPressed: () => Navigator.of(context).pop(true),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
