import 'package:flutter/cupertino.dart';

import '../theme/app_tokens.dart';

/// iOS 设置式表单分组卡片：白色圆角底 + 细描边 + 轻投影。
///
/// 用于玻璃 sheet 内的表单（创建 / 编辑房间、快速匹配）：表单行本身不再各自
/// 套一层玻璃或独立输入框底色，而是像系统「设置」一样收进一张分组卡片，
/// 行间用 [IosFormSeparator] 分隔。
class IosFormCard extends StatelessWidget {
  const IosFormCard({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final radius = BorderRadius.circular(AppRadius.l);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.bgSecondary,
        borderRadius: radius,
        border: Border.all(
          color: c.separator.withValues(alpha: 0.55),
          width: 0.5,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: c.glassShadow,
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// 表单卡片内的 0.5pt 分隔线，左右与行内边距对齐。
class IosFormSeparator extends StatelessWidget {
  const IosFormSeparator({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: AppSpacing.s2, right: AppSpacing.s2),
      child: SizedBox(height: 0.5, child: ColoredBox(color: c.separator)),
    );
  }
}

/// 表单行左侧标题（固定宽度，保证右侧值与输入框纵向对齐）。
class IosFormLabel extends StatelessWidget {
  const IosFormLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return SizedBox(
      width: 108,
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppText.body.copyWith(color: c.textPrimary),
      ),
    );
  }
}
