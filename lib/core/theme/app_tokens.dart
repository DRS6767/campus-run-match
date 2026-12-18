import 'package:flutter/cupertino.dart';

/// 设计令牌唯一出处（docs/v1-blueprint.md §7）。
///
/// 规矩：
/// - 全站只允许出现 [AppText] 里的 4 档字号；
/// - 颜色一律从 [AppColors] 取，不写零散 hex；
/// - 间距只用 8 的倍数（最小触控 44 是唯一的例外）。
abstract final class AppTextSize {
  static const double display = 28;
  static const double title = 20;
  static const double body = 17;
  static const double caption = 13;
}

abstract final class AppText {
  static const TextStyle display = TextStyle(
    fontSize: AppTextSize.display,
    height: 34 / AppTextSize.display,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.6,
  );

  static const TextStyle title = TextStyle(
    fontSize: AppTextSize.title,
    height: 26 / AppTextSize.title,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
  );

  static const TextStyle body = TextStyle(
    fontSize: AppTextSize.body,
    height: 24 / AppTextSize.body,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.2,
  );

  static const TextStyle caption = TextStyle(
    fontSize: AppTextSize.caption,
    height: 18 / AppTextSize.caption,
    fontWeight: FontWeight.w400,
  );

  /// 仅用于测试断言：全站字号恰好这 4 档。
  static const List<TextStyle> all = [display, title, body, caption];
}

@immutable
class AppColors {
  const AppColors({
    required this.bg,
    required this.bgSecondary,
    required this.separator,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.onAccent,
    required this.scrim,
    required this.qrBackground,
    required this.qrForeground,
    this.glassFill = const Color(0x99FFFFFF),
    this.glassFillStrong = const Color(0xB3FFFFFF),
    this.glassFillSubtle = const Color(0x80FFFFFF),
    this.glassBorder = const Color(0x1A0A0A0B),
    this.glassHighlight = const Color(0xF2FFFFFF),
    this.glassAccentFill = const Color(0xE60088FF),
    this.glassAccentBorder = const Color(0x660088FF),
    this.glassAccentHighlight = const Color(0xB3FFFFFF),
    this.glassShadow = const Color(0x14000000),
    this.glassSheen = const Color(0x38FFFFFF),
    this.glassRimLight = const Color(0xE6FFFFFF),
    this.glassRimShade = const Color(0x1F0A0A0B),
    this.accentSoft = const Color(0xFFD6EAFF),
    this.danger = const Color(0xFFFF3B30),
    this.chatBg = const Color(0xFFEDEDED),
    this.chatBar = const Color(0xFFF7F7F7),
    this.chatBubbleMine = const Color(0xFF95EC69),
    this.chatBubbleOther = const Color(0xFFFFFFFF),
    this.chatBubbleMineText = const Color(0xFF111111),
    this.chatBubbleOtherText = const Color(0xFF111111),
    this.chatSend = const Color(0xFF07C160),
    this.toastBackground = const Color(0xE61C1C1E),
    this.toastForeground = const Color(0xFFFFFFFF),
  });

  /// 页面背景。
  final Color bg;

  /// 分组底、输入框底。
  final Color bgSecondary;

  /// 0.5 pt 分隔线。
  final Color separator;

  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;

  /// 唯一主色：只用于主按钮、选中态、关键操作。
  final Color accent;
  final Color onAccent;

  /// sheet 遮罩。
  final Color scrim;

  /// 房间二维码专用高对比配色：黑白两套主题一致，保证扫码可识别。
  final Color qrBackground;
  final Color qrForeground;

  /// 液态玻璃常规填充。
  final Color glassFill;

  /// 液态玻璃强填充，用于按钮、导航栏等需要更稳底色的表面。
  final Color glassFillStrong;

  /// 液态玻璃弱填充，用于悬浮层、禁用态等轻量表面。
  final Color glassFillSubtle;

  /// 1px 玻璃描边。
  final Color glassBorder;

  /// 顶部 / 左上边缘高光。
  final Color glassHighlight;

  /// 强调色玻璃填充，仅用于主操作。
  final Color glassAccentFill;

  /// 强调色玻璃描边。
  final Color glassAccentBorder;

  /// 强调色玻璃的边缘高光。
  final Color glassAccentHighlight;

  /// 玻璃表面的柔和投影。
  final Color glassShadow;

  /// 玻璃面斜向镜面高光（渐变层起始色，模拟透镜反射）。
  final Color glassSheen;

  /// 玻璃边缘折射亮带（透镜受光侧边缘）。
  final Color glassRimLight;

  /// 玻璃边缘折射暗带（透镜背光侧边缘）。
  final Color glassRimShade;

  /// 强调色浅底：分组列表图标底、选中态底色（耄耋阅读 accentSoft）。
  final Color accentSoft;

  /// 破坏性操作 / 左滑删除（iOS systemRed）。
  final Color danger;

  /// 微信风格群聊：页面底色 / 输入栏底色。
  final Color chatBg;
  final Color chatBar;

  /// 聊天气泡：自己绿色、对方白色（深色模式反转）。
  final Color chatBubbleMine;
  final Color chatBubbleOther;
  final Color chatBubbleMineText;
  final Color chatBubbleOtherText;

  /// 微信绿发送按钮。
  final Color chatSend;

  /// 轻提示。
  final Color toastBackground;
  final Color toastForeground;

  static const AppColors light = AppColors(
    bg: Color(0xFFF2F2F7),
    bgSecondary: Color(0xFFFFFFFF),
    separator: Color(0xFFE6E6E6),
    textPrimary: Color(0xFF000000),
    textSecondary: Color(0xFF6E6E73),
    textTertiary: Color(0xFFB0B0B5),
    accent: Color(0xFF0088FF),
    onAccent: Color(0xFFFFFFFF),
    scrim: Color(0x33000000),
    qrBackground: Color(0xFFFFFFFF),
    qrForeground: Color(0xFF000000),
    glassFill: Color(0xA3F8F8FA),
    glassFillStrong: Color(0xB8F8F8FA),
    glassFillSubtle: Color(0x80F8F8FA),
    glassBorder: Color(0x1A0A0A0B),
    glassHighlight: Color(0xF2FFFFFF),
    glassAccentFill: Color(0xE60088FF),
    glassAccentBorder: Color(0x660088FF),
    glassAccentHighlight: Color(0xB3FFFFFF),
    glassShadow: Color(0x14000000),
    glassSheen: Color(0x38FFFFFF),
    glassRimLight: Color(0xE6FFFFFF),
    glassRimShade: Color(0x1F0A0A0B),
    accentSoft: Color(0xFFD6EAFF),
    danger: Color(0xFFFF3B30),
  );

  static const AppColors dark = AppColors(
    bg: Color(0xFF000000),
    bgSecondary: Color(0xFF1C1C1E),
    separator: Color(0xFF3A3A3C),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFFB3B3B8),
    textTertiary: Color(0xFF6E6E73),
    accent: Color(0xFF0091FF),
    onAccent: Color(0xFFFFFFFF),
    scrim: Color(0x66000000),
    qrBackground: Color(0xFFFFFFFF),
    qrForeground: Color(0xFF000000),
    glassFill: Color(0x8A1C1C1E),
    glassFillStrong: Color(0x991C1C1E),
    glassFillSubtle: Color(0x661C1C1E),
    glassBorder: Color(0x26FFFFFF),
    glassHighlight: Color(0x40FFFFFF),
    glassAccentFill: Color(0xD90091FF),
    glassAccentBorder: Color(0x590091FF),
    glassAccentHighlight: Color(0x66FFFFFF),
    glassShadow: Color(0x66000000),
    glassSheen: Color(0x26FFFFFF),
    glassRimLight: Color(0x99FFFFFF),
    glassRimShade: Color(0x59000000),
    accentSoft: Color(0x330091FF),
    danger: Color(0xFFFF453A),
    chatBg: Color(0xFF111111),
    chatBar: Color(0xFF1C1C1E),
    chatBubbleMine: Color(0xFF3EB575),
    chatBubbleOther: Color(0xFF2C2C2E),
    chatBubbleMineText: Color(0xFFFFFFFF),
    chatBubbleOtherText: Color(0xFFFFFFFF),
    toastBackground: Color(0xE6F2F2F7),
    toastForeground: Color(0xFF111111),
  );

  static AppColors of(BuildContext context) =>
      CupertinoTheme.brightnessOf(context) == Brightness.dark ? dark : light;
}

abstract final class AppSpacing {
  static const double s1 = 8;
  static const double s2 = 16;
  static const double s3 = 24;
  static const double s4 = 32;

  /// 页面左右边距（= s2）。
  static const double page = s2;

  /// 区块之间的间距（= s3）。
  static const double section = s3;

  /// 最小触控目标（iOS 惯例 44，不参与 8 的倍数约束）。
  static const double minTouch = 44;
}

abstract final class AppRadius {
  /// 按钮、输入框。
  static const double s = 8;

  /// sheet 顶部、地图容器。
  static const double l = 16;
}
