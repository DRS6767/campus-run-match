import 'package:flutter/cupertino.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/ios_form_card.dart';
import '../../../core/widgets/ios_list.dart';
import '../../../core/widgets/liquid_glass_page.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return LiquidGlassPage(
      title: '关于',
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.s2,
            AppSpacing.page,
            AppSpacing.s4 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            GlassCard(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s3,
                vertical: AppSpacing.s3,
              ),
              child: Column(
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: c.accentSoft,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Icon(
                      CupertinoIcons.location_fill,
                      size: 34,
                      color: c.accent,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s2),
                  Text(
                    '校园跑组团匹配软件',
                    textAlign: TextAlign.center,
                    style: AppText.title.copyWith(color: c.textPrimary),
                  ),
                  const SizedBox(height: AppSpacing.s1),
                  Text(
                    '版本 1.0.0',
                    textAlign: TextAlign.center,
                    style: AppText.caption.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: AppSpacing.s1),
                  Text(
                    '开源 · 自用 · 无账号 · 无商业化',
                    textAlign: TextAlign.center,
                    style: AppText.caption.copyWith(color: c.accent),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.s3),
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: AppSpacing.s1),
              child: Text(
                '功能说明',
                style: AppText.caption.copyWith(color: c.textSecondary),
              ),
            ),
            IosFormCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  const _AboutRow(
                    icon: CupertinoIcons.location_fill,
                    title: '选校区与约跑',
                    body: '定位给出附近校区候选，由你确认或修正后进入对应校区匹配池；可以快速匹配自动进房，也可以用房间码约跑。',
                  ),
                  const IosFormSeparator(),
                  const _AboutRow(
                    icon: CupertinoIcons.info_circle_fill,
                    title: '使用边界',
                    body: '不提供任何校园跑成绩相关功能。',
                  ),
                  const IosFormSeparator(),
                  _AboutRow(
                    icon: CupertinoIcons.circle_lefthalf_fill,
                    body: '地图数据 © OpenStreetMap contributors（ODbL）',
                    muted: true,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AboutRow extends StatelessWidget {
  const _AboutRow({
    required this.icon,
    required this.body,
    this.title,
    this.muted = false,
  });

  final IconData icon;
  final String? title;
  final String body;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s2,
        vertical: AppSpacing.s2,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IosIconTile(icon),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title!,
                    style: AppText.body.copyWith(
                      color: c.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  body,
                  style: (muted ? AppText.caption : AppText.body).copyWith(
                    color: muted ? c.textSecondary : c.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
