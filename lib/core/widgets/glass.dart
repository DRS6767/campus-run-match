import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';

import '../theme/app_tokens.dart';

/// 玻璃表面强度。
enum GlassLevel {
  /// 最轻的玻璃填充，适合禁用态、悬浮提示。
  subtle,

  /// 常规玻璃填充，适合卡片、普通容器。
  regular,

  /// 更稳的玻璃填充，适合按钮、导航栏。
  strong,
}

/// 轻量液态玻璃表面：原生 [BackdropFilter] + 半透明填充 + 1px 描边 + 边缘高光。
///
/// 不使用第三方依赖，也不使用 Impeller 专属 Shader；测试环境可正常构建。
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.level = GlassLevel.regular,
    this.borderRadius = AppRadius.l,
    this.padding,
    this.tintColor,
    this.tintStrength = 0.72,
    this.borderColor,
    this.highlightColor,
    this.blurSigma = 16,
    this.borderWidth = 1,
    this.highlight = true,
    this.shadow = false,
    this.clipBehavior = Clip.antiAlias,
  });

  /// 玻璃内容。
  final Widget child;

  /// 填充强度档位。
  final GlassLevel level;

  /// 圆角半径，默认 [AppRadius.l]。
  final double borderRadius;

  /// 内容内边距；为 null 时使用零内边距。
  final EdgeInsetsGeometry? padding;

  /// 可选的叠加色调，例如主按钮传 [AppColors.accent]。
  final Color? tintColor;

  /// [tintColor] 的叠加强度，范围 0–1。
  final double tintStrength;

  /// 自定义描边色；为 null 时按是否使用 accent 色调选择 token。
  final Color? borderColor;

  /// 自定义边缘高光色；为 null 时按是否使用 accent 色调选择 token。
  final Color? highlightColor;

  /// 背景模糊 sigma。
  final double blurSigma;

  /// 描边宽度，默认 1。
  final double borderWidth;

  /// 是否绘制顶部 / 左上边缘高光。
  final bool highlight;

  /// 是否绘制柔和投影。
  final bool shadow;

  /// 裁剪行为。
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final radius = BorderRadius.circular(borderRadius);
    final fill = _resolveFill(colors);
    final isAccentTint = tintColor != null && tintColor == colors.accent;
    final resolvedBorderColor =
        borderColor ??
        (isAccentTint ? colors.glassAccentBorder : colors.glassBorder);
    final resolvedHighlightColor =
        highlightColor ??
        (isAccentTint ? colors.glassAccentHighlight : colors.glassHighlight);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shadow
            ? <BoxShadow>[
                BoxShadow(
                  color: colors.glassShadow,
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        clipBehavior: clipBehavior,
        child: Stack(
          fit: StackFit.passthrough,
          children: <Widget>[
            Positioned.fill(
              child: IgnorePointer(
                child: BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: blurSigma,
                    sigmaY: blurSigma,
                  ),
                  child: ColoredBox(color: fill),
                ),
              ),
            ),
            Padding(padding: padding ?? EdgeInsets.zero, child: child),
            if (highlight)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _GlassRimPainter(
                      borderColor: resolvedBorderColor,
                      highlightColor: resolvedHighlightColor,
                      radius: borderRadius,
                      strokeWidth: borderWidth,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Color _resolveFill(AppColors colors) {
    final base = switch (level) {
      GlassLevel.subtle => colors.glassFillSubtle,
      GlassLevel.regular => colors.glassFill,
      GlassLevel.strong => colors.glassFillStrong,
    };
    if (tintColor == null) {
      return base;
    }
    final strength = tintStrength.clamp(0.0, 1.0).toDouble();
    final tint = tintColor!.withValues(alpha: strength);
    return Color.alphaBlend(tint, base);
  }
}

/// 玻璃卡片：默认 16 内边距、16 圆角和柔和投影。
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.level = GlassLevel.regular,
    this.borderRadius = AppRadius.l,
    this.padding = const EdgeInsets.all(AppSpacing.s2),
    this.tintColor,
    this.tintStrength = 0.72,
    this.blurSigma = 16,
    this.shadow = true,
  });

  final Widget child;
  final GlassLevel level;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final Color? tintColor;
  final double tintStrength;
  final double blurSigma;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      level: level,
      borderRadius: borderRadius,
      padding: padding,
      tintColor: tintColor,
      tintStrength: tintStrength,
      blurSigma: blurSigma,
      shadow: shadow,
      child: child,
    );
  }
}

/// 玻璃横条：适合顶部工具条、底部操作条等横向容器。
class GlassBar extends StatelessWidget {
  const GlassBar({
    super.key,
    required this.child,
    this.level = GlassLevel.strong,
    this.borderRadius = AppRadius.l,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.s2,
      vertical: AppSpacing.s1,
    ),
    this.height,
    this.tintColor,
    this.tintStrength = 0.72,
    this.blurSigma = 18,
  });

  final Widget child;
  final GlassLevel level;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final double? height;
  final Color? tintColor;
  final double tintStrength;
  final double blurSigma;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      level: level,
      borderRadius: borderRadius,
      padding: padding,
      tintColor: tintColor,
      tintStrength: tintStrength,
      blurSigma: blurSigma,
      child: height == null ? child : SizedBox(height: height, child: child),
    );
  }
}

/// 玻璃小胶囊：遵守项目圆角规范，使用 8pt 圆角。
class GlassPill extends StatelessWidget {
  const GlassPill({
    super.key,
    required this.child,
    this.level = GlassLevel.regular,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.s2,
      vertical: AppSpacing.s1,
    ),
    this.tintColor,
    this.tintStrength = 0.72,
    this.blurSigma = 16,
  });

  final Widget child;
  final GlassLevel level;
  final EdgeInsetsGeometry padding;
  final Color? tintColor;
  final double tintStrength;
  final double blurSigma;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      level: level,
      borderRadius: AppRadius.s,
      padding: padding,
      tintColor: tintColor,
      tintStrength: tintStrength,
      blurSigma: blurSigma,
      child: child,
    );
  }
}

/// 玻璃底部导航栏：保留 [CupertinoTabBar] 的三 tab 布局、点击和语义行为，
/// 仅把底色改为半透明玻璃，并补充顶部边缘高光。
class GlassTabBar extends CupertinoTabBar {
  const GlassTabBar({
    super.key,
    required super.items,
    super.onTap,
    super.currentIndex,
    super.backgroundColor,
    super.activeColor,
    super.inactiveColor,
    super.iconSize,
    super.height,
    super.border = const Border(),
    this.showRim = true,
  });

  /// 是否绘制顶部玻璃描边与高光。
  final bool showRim;

  @override
  CupertinoTabBar copyWith({
    Key? key,
    List<BottomNavigationBarItem>? items,
    Color? backgroundColor,
    Color? activeColor,
    Color? inactiveColor,
    double? iconSize,
    double? height,
    Border? border,
    int? currentIndex,
    ValueChanged<int>? onTap,
  }) {
    return GlassTabBar(
      key: key ?? this.key,
      items: items ?? this.items,
      onTap: onTap ?? this.onTap,
      currentIndex: currentIndex ?? this.currentIndex,
      backgroundColor: backgroundColor ?? this.backgroundColor,
      activeColor: activeColor ?? this.activeColor,
      inactiveColor: inactiveColor ?? this.inactiveColor,
      iconSize: iconSize ?? this.iconSize,
      height: height ?? this.height,
      border: border ?? this.border,
      showRim: showRim,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bar = super.build(context);
    if (!showRim) {
      return bar;
    }

    final colors = AppColors.of(context);
    return Stack(
      fit: StackFit.passthrough,
      children: <Widget>[
        bar,
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _GlassTabBarRimPainter(
                borderColor: colors.glassBorder,
                highlightColor: colors.glassHighlight,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _GlassRimPainter extends CustomPainter {
  const _GlassRimPainter({
    required this.borderColor,
    required this.highlightColor,
    required this.radius,
    required this.strokeWidth,
  });

  final Color borderColor;
  final Color highlightColor;
  final double radius;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(radius),
    ).deflate(strokeWidth / 2);

    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = borderColor;
    canvas.drawRRect(rrect, borderPaint);

    final highlightPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          highlightColor,
          highlightColor.withValues(alpha: highlightColor.a * 0.28),
          highlightColor.withValues(alpha: 0),
        ],
        stops: const <double>[0, 0.34, 0.72],
      ).createShader(rect);
    canvas.drawRRect(rrect, highlightPaint);
  }

  @override
  bool shouldRepaint(covariant _GlassRimPainter oldDelegate) {
    return oldDelegate.borderColor != borderColor ||
        oldDelegate.highlightColor != highlightColor ||
        oldDelegate.radius != radius ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}

class _GlassTabBarRimPainter extends CustomPainter {
  const _GlassTabBarRimPainter({
    required this.borderColor,
    required this.highlightColor,
  });

  final Color borderColor;
  final Color highlightColor;

  @override
  void paint(Canvas canvas, Size size) {
    final borderPaint = Paint()
      ..strokeWidth = 1
      ..color = borderColor;
    canvas.drawLine(const Offset(0, 0.5), Offset(size.width, 0.5), borderPaint);

    final highlightPaint = Paint()
      ..strokeWidth = 1
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: <Color>[
          highlightColor.withValues(alpha: 0),
          highlightColor,
          highlightColor.withValues(alpha: 0),
        ],
        stops: const <double>[0, 0.5, 1],
      ).createShader(Rect.fromLTWH(0, 0, size.width, 1));
    canvas.drawLine(
      const Offset(0, 1.5),
      Offset(size.width, 1.5),
      highlightPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _GlassTabBarRimPainter oldDelegate) {
    return oldDelegate.borderColor != borderColor ||
        oldDelegate.highlightColor != highlightColor;
  }
}
