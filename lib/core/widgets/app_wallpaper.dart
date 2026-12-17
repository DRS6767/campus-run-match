import 'package:flutter/cupertino.dart';

import '../theme/app_tokens.dart';

/// 分组灰底：参考「耄耋阅读」的 iOS 27 设计语言。
///
/// 不再绘制渐变光斑、色环或高光圆片——那些装饰与内容无关，还会把页面
/// 衬得花哨。底色固定为分组灰 `#F2F2F7`（暗色 `#000000`），玻璃的折射、
/// 模糊与高光由 `liquid_glass_widgets` 在内容滚动到玻璃下方时真实采样。
class AppWallpaper extends StatelessWidget {
  const AppWallpaper({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return RepaintBoundary(
      child: ColoredBox(color: c.bg, child: const SizedBox.expand()),
    );
  }
}
