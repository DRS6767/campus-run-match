import 'package:flutter/cupertino.dart';

import '../theme/app_tokens.dart';

/// 带大标题的 tab 页骨架：安全区 + 大标题 + 内容区。
class TabPageScaffold extends StatelessWidget {
  const TabPageScaffold({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return CupertinoPageScaffold(
      backgroundColor: c.bg,
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                AppSpacing.s1,
                AppSpacing.page,
                0,
              ),
              child: Text(
                title,
                style: AppText.display.copyWith(color: c.textPrimary),
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}