import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/primary_button.dart';
import '../../location/data/location_service.dart';
import '../../run/application/run_list_controller.dart';
import '../../run/presentation/run_tracking_page.dart';
import '../application/campus_selection_controller.dart';
import '../domain/campus.dart';
import 'campus_map.dart';
import 'location_page.dart';

/// 校区主页（已确认校区后的约跑 tab）。
///
/// 头部「‹ 切换校区 + 校区名」→ 校区地图（中心圈 + 集合点 marker + 署名）
/// → 集合点列表。房间 / 跑步在 M6–M7 接入。
class CampusHomePage extends StatelessWidget {
  const CampusHomePage({
    super.key,
    required this.campus,
    required this.controller,
    this.locationService,
    this.tileProvider,
    this.runController,
  });

  final Campus campus;
  final CampusSelectionController controller;
  final LocationService? locationService;

  /// 测试注入假瓦片源；正常启动为 null。
  final TileProvider? tileProvider;

  /// 跑步记录 controller（由 HomeShell 共享；直接构造页面时可为 null）。
  final RunListController? runController;

  void _startRun(BuildContext context) {
    final shared = runController;
    final controller = shared ?? RunListController();
    Navigator.of(context)
        .push(
          CupertinoPageRoute<void>(
            builder: (_) => RunTrackingPage(
              runController: controller,
              locationService: locationService,
              tileProvider: tileProvider,
              initialCenter: campus.center,
            ),
          ),
        )
        .whenComplete(() {
          if (shared == null) controller.dispose();
        });
  }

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
            CampusMap(campus: campus, tileProvider: tileProvider),
            const SizedBox(height: AppSpacing.s3),
            Text('集合点', style: AppText.title.copyWith(color: c.textPrimary)),
            const SizedBox(height: AppSpacing.s1),
            if (campus.spots.isEmpty)
              Text(
                '这个校区还没有集合点。',
                style: AppText.caption.copyWith(color: c.textSecondary),
              )
            else
              for (final spot in campus.spots)
                ConstrainedBox(
                  key: ValueKey('spot-row-${spot.id}'),
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.minTouch,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '· ${spot.name}',
                      style: AppText.body.copyWith(color: c.textPrimary),
                    ),
                  ),
                ),
            const SizedBox(height: AppSpacing.s3),
            PrimaryButton(label: '开始跑步', onPressed: () => _startRun(context)),
          ],
        ),
      ),
    );
  }
}
