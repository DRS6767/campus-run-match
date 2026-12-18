import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/appearance_controller.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/glass_dialogs.dart';
import '../../../core/widgets/tab_page_scaffold.dart';
import '../../campus/application/campus_selection_controller.dart';
import '../../campus/domain/campus.dart';
import '../../campus/presentation/location_page.dart';
import '../../location/data/location_service.dart';
import '../../profile/application/profile_controller.dart';
import '../../profile/presentation/profile_setup_page.dart';
import '../../room/data/room_repository.dart';
import '../../run/application/run_list_controller.dart';
import '../../run/data/run_goal_store.dart';
import '../../run/data/weekly_goal_store.dart';
import '../data/local_files_cleaner.dart';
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
    this.appearanceController,
    this.filesCleaner,
  });

  final CampusSelectionController controller;
  final LocationService? locationService;
  final RunListController? runController;
  final RoomRepository? roomRepository;
  final AppearanceController? appearanceController;
  final LocalFilesCleaner? filesCleaner;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final appearance = appearanceController;
        if (appearance == null) return _buildPage(context);
        return ListenableBuilder(
          listenable: appearance,
          builder: (context, _) => _buildPage(context),
        );
      },
    );
  }

  Widget _buildPage(BuildContext context) {
    final c = AppColors.of(context);
    final campus = controller.selectedCampus;
    final appearance = appearanceController;
    return TabPageScaffold(
      title: '设置',
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.page,
          AppSpacing.s3,
          AppSpacing.page,
          104 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          GlassCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _SettingsRow(
                  icon: CupertinoIcons.location_fill,
                  label: '已确认校区',
                  detail: campus?.displayName ?? '未设置',
                  trailing: Icon(
                    CupertinoIcons.chevron_forward,
                    size: 18,
                    color: c.textTertiary,
                  ),
                  onTap: () => _openCampusActions(context, campus),
                ),
                _Separator(color: c.separator),
                _SettingsRow(
                  key: const ValueKey('campus-data-row'),
                  icon: CupertinoIcons.arrow_2_circlepath,
                  label: '校区数据',
                  detail: _campusDataDetail(controller),
                  trailing: controller.isRefreshing
                      ? const CupertinoActivityIndicator()
                      : Icon(
                          CupertinoIcons.chevron_forward,
                          size: 18,
                          color: c.textTertiary,
                        ),
                  onTap: controller.isRefreshing
                      ? null
                      : () => _checkCampusUpdates(context),
                ),
                _Separator(color: c.separator),
                const _ProfileRow(),
                if (appearance != null) ...[
                  _Separator(color: c.separator),
                  _SettingsRow(
                    key: const ValueKey('appearance-row'),
                    icon: CupertinoIcons.circle_lefthalf_fill,
                    label: '外观',
                    detail: appearance.mode.label,
                    trailing: Icon(
                      CupertinoIcons.chevron_forward,
                      size: 18,
                      color: c.textTertiary,
                    ),
                    onTap: () => _openAppearanceActions(context),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.s3),
          GlassCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _SettingsRow(
                  icon: CupertinoIcons.trash_fill,
                  tintColor: c.danger,
                  labelColor: c.danger,
                  label: '清除本地数据',
                  onTap: () => _confirmClearLocalData(context),
                ),
                _Separator(color: c.separator),
                _SettingsRow(
                  icon: CupertinoIcons.info_circle_fill,
                  label: '关于',
                  trailing: Icon(
                    CupertinoIcons.chevron_forward,
                    size: 18,
                    color: c.textTertiary,
                  ),
                  onTap: () => Navigator.of(context).push(
                    CupertinoPageRoute<void>(builder: (_) => const AboutPage()),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openAppearanceActions(BuildContext context) async {
    final appearance = appearanceController;
    if (appearance == null) return;
    final selected = await showGlassActionPicker<AppAppearance>(
      context,
      title: '选择外观',
      options: {for (final mode in AppAppearance.values) mode.label: mode},
    );
    if (!context.mounted || selected == null) return;
    await appearance.setMode(selected);
  }

  Future<void> _openCampusActions(BuildContext context, Campus? campus) async {
    if (campus == null) {
      _openSwitcher(context);
      return;
    }
    final action = await showGlassActionPicker<_CampusAction>(
      context,
      title: campus.displayName,
      options: {
        '切换校区': _CampusAction.switchCampus,
        '重置校区': _CampusAction.reset,
      },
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

  String _campusDataDetail(CampusSelectionController controller) {
    if (controller.isRefreshing) return '正在检查…';
    final version = controller.dataUpdatedAt;
    final prefix = controller.dataOrigin == CampusDataOrigin.bundled
        ? '内置'
        : '已更新';
    return version.isEmpty ? prefix : '$prefix · $version';
  }

  Future<void> _checkCampusUpdates(BuildContext context) async {
    final outcome = await controller.refreshCampusData();
    if (!context.mounted) return;
    final version = controller.dataUpdatedAt;
    final (title, message) = switch (outcome) {
      CampusRefreshOutcome.updated => (
        '校区数据已更新',
        version.isEmpty ? '已更新到最新版本。' : '已更新到 $version 版本。',
      ),
      CampusRefreshOutcome.upToDate => (
        '已是最新版本',
        version.isEmpty ? '当前校区数据已是最新。' : '当前校区数据为 $version 版本。',
      ),
      CampusRefreshOutcome.failed => ('更新失败', '未能获取远程校区数据，继续使用本地数据。'),
      CampusRefreshOutcome.unavailable => ('未配置更新源', '当前使用内置校区数据。'),
    };
    await showGlassAlert(context, title: title, message: message);
  }

  Future<void> _confirmClearLocalData(BuildContext context) async {
    final confirmed = await showGlassConfirm(
      context,
      title: '清除本地数据',
      message: '将删除本机保存的校区选择、跑步记录、房间、目标与偏好设置及导出文件，且不可恢复。',
      confirmLabel: '清除',
      destructive: true,
    );
    if (confirmed == true) {
      await controller.clearLocalData();
      await Future.wait<void>([
        if (runController != null) runController!.clearAll(),
        if (roomRepository != null) roomRepository!.clear(),
        RunGoalStore().clear(),
        WeeklyGoalStore().clear(),
        if (appearanceController != null) appearanceController!.reset(),
        (filesCleaner ?? const LocalFilesCleaner()).clearExports(),
      ]);
    }
  }
}

/// 「我的资料」入口：显示当前用户名，点击进入资料编辑（只存本机）。
class _ProfileRow extends StatefulWidget {
  const _ProfileRow();

  @override
  State<_ProfileRow> createState() => _ProfileRowState();
}

class _ProfileRowState extends State<_ProfileRow> {
  final ProfileController _controller = ProfileController();

  @override
  void initState() {
    super.initState();
    _controller.ensureLoaded();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final profile = _controller.profile;
        final String detail;
        if (profile == null) {
          detail = '未设置';
        } else if (profile.hiddenFilledCount > 0) {
          detail = '${profile.username} · ${profile.hiddenFilledCount} 项不展示';
        } else {
          detail = profile.username;
        }
        return _SettingsRow(
          key: const ValueKey('profile-row'),
          icon: CupertinoIcons.person_fill,
          label: '我的资料',
          detail: detail,
          trailing: Icon(
            CupertinoIcons.chevron_forward,
            size: 18,
            color: c.textTertiary,
          ),
          onTap: () async {
            if (!_controller.isLoaded) await _controller.ensureLoaded();
            if (!context.mounted) return;
            await Navigator.of(context).push(
              CupertinoPageRoute<Object?>(
                builder: (_) => ProfileSetupPage(controller: _controller),
              ),
            );
          },
        );
      },
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    super.key,
    required this.label,
    this.detail,
    this.trailing,
    this.onTap,
    this.icon,
    this.tintColor,
    this.labelColor,
  });

  final String label;
  final String? detail;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// 左侧 28×28 图标底（对齐耄耋阅读设置项）。
  final IconData? icon;

  /// 图标底色；null 时用强调色浅底 + 强调色图标。
  final Color? tintColor;

  /// 行标题颜色；用于破坏性操作的红色文字。
  final Color? labelColor;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final tint = tintColor ?? c.accent;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s2,
          vertical: 4,
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tintColor == null
                      ? c.accentSoft
                      : tint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(icon, size: 17, color: tint),
              ),
              const SizedBox(width: 12),
            ],
            Text(
              label,
              style: AppText.body.copyWith(color: labelColor ?? c.textPrimary),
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
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(0, 52),
      pressedOpacity: 0.55,
      onPressed: () {
        HapticFeedback.selectionClick();
        onTap!.call();
      },
      child: row,
    );
  }
}

class _Separator extends StatelessWidget {
  const _Separator({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 56),
      child: SizedBox(height: 0.5, child: ColoredBox(color: color)),
    );
  }
}
