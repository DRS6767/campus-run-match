import 'package:flutter/cupertino.dart';

import '../../../core/theme/app_tokens.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return CupertinoPageScaffold(
      backgroundColor: c.bg,
      navigationBar: CupertinoNavigationBar(
        backgroundColor: c.bg,
        border: Border(bottom: BorderSide(color: c.separator, width: 0.5)),
        middle: Text(
          '关于',
          style: AppText.title.copyWith(color: c.textPrimary),
        ),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.page),
          children: [
            Text(
              '校园跑组团匹配软件',
              style: AppText.title.copyWith(color: c.textPrimary),
            ),
            const SizedBox(height: AppSpacing.s1),
            Text(
              '定位给出附近校区候选，由你确认或修正后进入对应校区匹配池，再通过房间码约跑。',
              style: AppText.body.copyWith(color: c.textPrimary),
            ),
            const SizedBox(height: AppSpacing.s3),
            Text(
              '开源 · 自用 · 无账号 · 无商业化',
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: AppSpacing.s1),
            Text(
              '不提供任何校园跑成绩相关功能。',
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: AppSpacing.s3),
            Text(
              '地图数据 © OpenStreetMap contributors（ODbL）',
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: AppSpacing.s1),
            Text(
              '版本 0.1.0',
              style: AppText.caption.copyWith(color: c.textTertiary),
            ),
          ],
        ),
      ),
    );
  }
}