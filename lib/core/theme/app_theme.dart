import 'package:flutter/cupertino.dart';

import 'app_tokens.dart';

/// 把设计令牌映射到 CupertinoTheme，浅色 / 深色各一套。
abstract final class AppTheme {
  static CupertinoThemeData light() => _build(AppColors.light, Brightness.light);

  static CupertinoThemeData dark() => _build(AppColors.dark, Brightness.dark);

  static CupertinoThemeData _build(AppColors c, Brightness brightness) {
    return CupertinoThemeData(
      brightness: brightness,
      primaryColor: c.accent,
      primaryContrastingColor: c.onAccent,
      scaffoldBackgroundColor: c.bg,
      barBackgroundColor: c.bg,
      textTheme: CupertinoTextThemeData(
        primaryColor: c.accent,
        textStyle: AppText.body.copyWith(color: c.textPrimary),
        actionTextStyle: AppText.body.copyWith(color: c.accent),
        navTitleTextStyle: AppText.title.copyWith(color: c.textPrimary),
        navLargeTitleTextStyle: AppText.display.copyWith(color: c.textPrimary),
        navActionTextStyle: AppText.body.copyWith(color: c.accent),
        tabLabelTextStyle: AppText.caption.copyWith(color: c.textSecondary),
      ),
    );
  }
}