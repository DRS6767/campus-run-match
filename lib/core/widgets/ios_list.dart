import 'package:flutter/cupertino.dart';

import '../theme/app_tokens.dart';

/// 28×28 圆角 7 强调色图标底（分组列表 leading），对齐耄耋阅读设置 / 列表行。
class IosIconTile extends StatelessWidget {
  const IosIconTile(
    this.icon, {
    super.key,
    this.backgroundColor,
    this.foregroundColor,
  });

  final IconData icon;
  final Color? backgroundColor;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: backgroundColor ?? c.accentSoft,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Icon(icon, size: 17, color: foregroundColor ?? c.accent),
    );
  }
}

/// 分组列表内的缩进 0.5pt 分隔线（默认缩进 56，与图标后的文字起始对齐）。
class IosInsetSeparator extends StatelessWidget {
  const IosInsetSeparator({super.key, this.indent = 56});

  final double indent;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: EdgeInsets.only(left: indent),
      child: SizedBox(height: 0.5, child: ColoredBox(color: c.separator)),
    );
  }
}
