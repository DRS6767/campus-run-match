import 'package:flutter/cupertino.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/tab_page_scaffold.dart';
import '../../campus/application/campus_selection_controller.dart';
import '../../campus/domain/campus.dart';
import '../../campus/presentation/location_page.dart';
import '../../location/data/location_service.dart';
import '../../room/data/room_repository.dart';
import '../../run/application/run_list_controller.dart';
import 'about_page.dart';

enum _CampusAction { switchCampus, reset }

/// 设置 tab：已确认校区（切换 / 重置）、清除本地数据、关于。
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.controller,
    this.locationService,
    this.runController,
    this.roomRepository,
  });

  final CampusSelectionController controller;
  final LocationService? locationService;
  final RunListController? runController;
  final RoomRepository? roomRepository;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = AppColors.of(context);
        final campus = controller.selectedCampus;
        return TabPageScaffold(
          title: '设置',
          child: ListView(
            padding: const EdgeInsets.only(top: AppSpacing.s3),
            children: [
              _SettingsRow(
                label: '已确认校区',
                detail: campus?.displayName ?? '未设置',
                trailing: Icon(
                  CupertinoIcons.chevron_forward,
                  size: 20,
                  color: c.textTertiary,
                ),
                onTap: () => _openCampusActions(context, campus),
              ),
              _Separator(color: c.separator),
              _SettingsRow(
                label: '清除本地数据',
                onTap: () => _confirmClearLocalData(context),
              ),
              _Separator(color: c.separator),
              _SettingsRow(
                label: '关于',
                trailing: Icon(
                  CupertinoIcons.chevron_forward,
                  size: 20,
                  color: c.textTertiary,
                ),
                onTap: () => Navigator.of(context).push(
                  CupertinoPageRoute<void>(builder: (_) => const AboutPage()),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openCampusActions(BuildContext context, Campus? campus) async {
    if (campus == null) {
      _openSwitcher(context);
      return;
    }
    final c = AppColors.of(context);
    final action = await showCupertinoModalPopup<_CampusAction>(
      context: context,
      barrierColor: c.scrim,
      builder: (sheetContext) => CupertinoActionSheet(
        title: Text(campus.displayName),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () =>
                Navigator.of(sheetContext).pop(_CampusAction.switchCampus),
            child: const Text('切换校区'),
          ),
          CupertinoActionSheetAction(
            onPressed: () =>
                Navigator.of(sheetContext).pop(_CampusAction.reset),
            child: const Text('重置校区'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(sheetContext).pop(),
          child: const Text('取消'),
        ),
      ),
    );
    if (!context.mounted) return;
    switch (action) {
      case _CampusAction.switchCampus:
        _openSwitcher(context);
      case _CampusAction.reset:
        await controller.reset();
      case null:
        break;
    }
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

  Future<void> _confirmClearLocalData(BuildContext context) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('清除本地数据'),
        content: const Text('将删除本机保存的校区选择、跑步记录与房间，且不可恢复。'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await controller.clearLocalData();
      await Future.wait<void>([
        if (runController != null) runController!.clearAll(),
        if (roomRepository != null) roomRepository!.clear(),
      ]);
    }
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.label,
    this.detail,
    this.trailing,
    this.onTap,
  });

  final String label;
  final String? detail;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSpacing.minTouch),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.page,
          vertical: AppSpacing.s1,
        ),
        child: Row(
          children: [
            Text(
              label,
              style: AppText.body.copyWith(color: c.textPrimary),
            ),
            if (detail != null) ...[
              const SizedBox(width: AppSpacing.s1),
              Expanded(
                child: Text(
                  detail!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: AppText.caption.copyWith(color: c.textSecondary),
                ),
              ),
            ],
            if (trailing != null) ...[
              const SizedBox(width: AppSpacing.s1),
              trailing!,
            ],
          ],
        ),
      ),
    );

    if (onTap == null) return row;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: row,
      ),
    );
  }
}

class _Separator extends StatelessWidget {
  const _Separator({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
      child: SizedBox(
        height: 0.5,
        child: ColoredBox(color: color),
      ),
    );
  }
}