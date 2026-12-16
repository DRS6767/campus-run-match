import 'package:flutter/cupertino.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/tab_page_scaffold.dart';
import 'about_page.dart';

/// 设置 tab（M1 骨架：已确认校区 / 清除本地数据 / 关于）。
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return TabPageScaffold(
      title: '设置',
      child: ListView(
        padding: const EdgeInsets.only(top: AppSpacing.s3),
        children: [
          const _SettingsRow(label: '已确认校区', detail: '未设置'),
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
  }
}

Future<void> _confirmClearLocalData(BuildContext context) {
  return showCupertinoDialog<void>(
    context: context,
    builder: (dialogContext) => CupertinoAlertDialog(
      title: const Text('清除本地数据'),
      content: const Text('将删除本机保存的校区选择与跑步记录，且不可恢复。'),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('取消'),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('清除'),
        ),
      ],
    ),
  );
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
            Expanded(
              child: Text(
                label,
                style: AppText.body.copyWith(color: c.textPrimary),
              ),
            ),
            if (detail != null)
              Text(
                detail!,
                style: AppText.caption.copyWith(color: c.textSecondary),
              ),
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