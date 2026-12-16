import 'package:flutter/cupertino.dart';

import '../../../core/theme/app_tokens.dart';
import '../../location/data/location_service.dart';
import '../application/campus_selection_controller.dart';
import '../domain/campus.dart';
import 'location_page.dart';

/// 校区主页（已确认校区后的约跑 tab）。
///
/// M4 先落头部「‹ 切换校区 + 校区名」与集合点区；地图 / 房间 / 跑步在 M5–M7 接入。
class CampusHomePage extends StatelessWidget {
  const CampusHomePage({
    super.key,
    required this.campus,
    required this.controller,
    this.locationService,
  });

  final Campus campus;
  final CampusSelectionController controller;
  final LocationService? locationService;

  void _openSwitcher(BuildContext context) {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => LocationPage(
          controller: controller,
          locationService: locationService,
          inTab: false,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return CupertinoPageScaffold(
      backgroundColor: c.bg,
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.s1,
            AppSpacing.page,
            AppSpacing.s3,
          ),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                height: AppSpacing.minTouch,
                child: CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, AppSpacing.minTouch),
                  onPressed: () => _openSwitcher(context),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.chevron_back,
                        size: 20,
                        color: c.accent,
                      ),
                      const SizedBox(width: AppSpacing.s1),
                      Text(
                        '切换校区',
                        style: AppText.body.copyWith(color: c.accent),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Text(
              campus.displayName,
              style: AppText.title.copyWith(color: c.textPrimary),
            ),
            const SizedBox(height: AppSpacing.s2),
            Container(height: 0.5, color: c.separator),
            const SizedBox(height: AppSpacing.s3),
            Text('集合点', style: AppText.title.copyWith(color: c.textPrimary)),
            const SizedBox(height: AppSpacing.s1),
            if (campus.spots.isEmpty)
              Text(
                '地图与集合点下一阶段接入。',
                style: AppText.caption.copyWith(color: c.textSecondary),
              )
            else
              for (final spot in campus.spots)
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.minTouch,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      spot.name,
                      style: AppText.body.copyWith(color: c.textPrimary),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}