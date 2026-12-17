import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// 底部浮动的真实液态玻璃面板：用于创建/编辑房间、快速匹配等表单弹层。
///
/// 面板四周留 8pt 间距、大圆角悬浮在页面之上，内部由 `liquid_glass_widgets`
/// 的着色器完成背景采样、折射与高光；键盘弹起时整体随 `viewInsets` 上移。
class GlassSheetSurface extends StatelessWidget {
  const GlassSheetSurface({
    super.key,
    required this.child,
    this.maxHeight,
    this.margin = const EdgeInsets.symmetric(horizontal: 8),
  });

  final Widget child;
  final double? maxHeight;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bottom =
        math.max(media.viewInsets.bottom, media.padding.bottom) + 8;
    final height = maxHeight ?? media.size.height * 0.86;
    return Padding(
      padding: margin.copyWith(bottom: bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: height),
          child: GlassContainer(
            shape: const LiquidRoundedSuperellipse(borderRadius: 32),
            clipBehavior: Clip.antiAlias,
            child: MediaQuery.removePadding(
              context: context,
              removeBottom: true,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}