import 'package:flutter/cupertino.dart';

import '../theme/app_tokens.dart';

/// 带大标题的 tab 页骨架：安全区 + 大标题 + 内容区。
class TabPageScaffold extends StatelessWidget {
  const TabPageScaffold({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
  });

  final String title;
  final Widget child;

  /// 标题右侧可选操作（如记录页的「配速工具」入口）。
  final Widget? trailing;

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
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: AppText.display.copyWith(color: c.textPrimary),
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: AppSpacing.s2),
                    trailing!,
                  ],
                ],
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}
