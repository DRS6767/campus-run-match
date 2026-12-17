import 'package:flutter/cupertino.dart';

import '../theme/app_tokens.dart';

/// 带大标题的 tab 页骨架：透明内容区 + 大标题 + 内容。
/// 背景与液态玻璃 TabBar 由 [HomeShell] 的 GlassScaffold 提供。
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
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.s1,
              AppSpacing.page,
              AppSpacing.s1,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: AppText.display.copyWith(
                      color: c.textPrimary,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                    ),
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
    );
  }
}