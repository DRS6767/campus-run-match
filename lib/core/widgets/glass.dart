import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';

import '../theme/app_tokens.dart';

/// 玻璃表面强度。
enum GlassLevel {
  /// 最轻的玻璃填充，适合禁用态、悬浮提示、悬浮 dock。
  subtle,

  /// 常规玻璃填充，适合卡片、普通容器。
  regular,

  /// 更稳的玻璃填充，适合按钮、导航栏。
  strong,
}

/// 轻量液态玻璃表面：原生 [BackdropFilter] 模糊 + 半透明填充 +
/// 斜向镜面高光 + 边缘折射带 + 内外双层描边 + 柔和投影。
///
/// 不使用第三方依赖，也不使用 Impeller 专属 Shader；所有光学层均为
/// [CustomPainter] / 渐变 / [BackdropFilter] 模拟，测试环境可正常构建。
///
/// 背景层（模糊、高光、描边）全部包 [IgnorePointer]，[Stack] 使用
/// [StackFit.passthrough]，保证内容（按钮等）在紧约束下整块可点。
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
    this.sheen = true,
    this.refraction = true,
    this.innerBorder = true,
    this.shadow = false,
    this.clipBehavior = Clip.antiAlias,
  });

  /// 玻璃内容。
  final Widget child;

  /// 填充强度档位。
  final GlassLevel level;

  /// 圆角半径，默认 [AppRadius.l]（16）。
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

  /// 是否绘制边缘折射带、内外描边与顶部高光。
  final bool highlight;

  /// 是否绘制斜向镜面渐变高光层。
  final bool sheen;

  /// 是否绘制边缘折射亮/暗带（透镜边缘模拟）。
  final bool refraction;

  /// 是否绘制内侧细描边（与外描边组成双层描边）。
  final bool innerBorder;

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
    final resolvedRimLight =
        isAccentTint ? colors.glassAccentHighlight : colors.glassRimLight;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shadow ? _glassShadows(colors.glassShadow) : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        clipBehavior: clipBehavior,
        child: Stack(
          fit: StackFit.passthrough,
          children: <Widget>[
            // 1) 背景模糊 + 玻璃底色：唯一的模糊层，不参与命中。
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
            // 2) 斜向镜面渐变高光：模拟玻璃面反射，不参与命中。
            if (sheen)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: const Alignment(-0.8, -1),
                        end: const Alignment(0.8, 1),
                        colors: <Color>[
                          colors.glassSheen,
                          colors.glassSheen.withValues(
                            alpha: colors.glassSheen.a * 0.32,
                          ),
                          colors.glassSheen.withValues(alpha: 0),
                        ],
                        stops: const <double>[0, 0.3, 0.66],
                      ),
                    ),
                  ),
                ),
              ),
            // 3) 内容层：不包 IgnorePointer，按钮等可正常点击。
            Padding(padding: padding ?? EdgeInsets.zero, child: child),
            // 4) 边缘折射带 + 内外双层描边 + 顶部镜面亮线，不参与命中。
            if (highlight)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _GlassRimPainter(
                      borderColor: resolvedBorderColor,
                      highlightColor: resolvedHighlightColor,
                      rimLightColor: resolvedRimLight,
                      rimShadeColor: colors.glassRimShade,
                      innerLineColor: colors.glassRimLight,
                      radius: borderRadius,
                      strokeWidth: borderWidth,
                      refraction: refraction,
                      innerBorder: innerBorder,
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

  /// 两层柔和投影：近层贴地阴影 + 远层弥散阴影。
  List<BoxShadow> _glassShadows(Color color) {
    return <BoxShadow>[
      BoxShadow(color: color, blurRadius: 12, offset: const Offset(0, 4)),
      BoxShadow(color: color, blurRadius: 28, offset: const Offset(0, 10)),
    ];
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

/// 玻璃底部导航栏：保留 [CupertinoTabBar] 的三 tab 布局、点击和语义行为。
///
/// 默认 [dock] = true：渲染为悬浮玻璃坞——外层 16/8 边距悬浮，内部
/// [GlassSurface] 承担模糊、镜面高光、折射边缘、内外描边与柔影，
/// [CupertinoTabBar] 自身背景置透明，tab 点击逻辑完全沿用框架。
/// [dock] = false 时回退为旧版通栏玻璃条（仅顶部边缘高光）。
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
    this.dock = true,
    this.dockMargin,
    this.dockBorderRadius = AppRadius.l,
    this.dockBlurSigma = 22,
  });

  /// 是否绘制玻璃描边与高光（dock 模式下控制 GlassSurface 边缘层）。
  final bool showRim;

  /// 是否渲染为悬浮玻璃坞；false 时使用旧版通栏样式。
  final bool dock;

  /// 悬浮坞外边距；null 时使用水平 16、底部 8 的 token 间距。
  final EdgeInsetsGeometry? dockMargin;

  /// 悬浮坞圆角，默认 [AppRadius.l]（16）。
  final double dockBorderRadius;

  /// 悬浮坞背景模糊 sigma。
  final double dockBlurSigma;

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
      dock: dock,
      dockMargin: dockMargin,
      dockBorderRadius: dockBorderRadius,
      dockBlurSigma: dockBlurSigma,
    );
  }

  @override
  bool opaque(BuildContext context) {
    // 悬浮坞永远是半透明玻璃：内容可以滑到坞后，模糊才有东西可透。
    if (dock) {
      return false;
    }
    return super.opaque(context);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    // 旧版通栏路径：CupertinoTabBar 自身背景 + 顶部边缘高光。
    if (!dock) {
      final bar = super.build(context);
      if (!showRim) {
        return bar;
      }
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

    // 悬浮玻璃坞路径：内部 tab bar 透明底，玻璃质感全部由 GlassSurface 承担。
    final innerBar = CupertinoTabBar(
      items: items,
      onTap: onTap,
      currentIndex: currentIndex,
      backgroundColor: colors.bg.withValues(alpha: 0),
      activeColor: activeColor,
      inactiveColor: inactiveColor,
      iconSize: iconSize,
      height: height,
      border: const Border(),
    );

    return Padding(
      padding:
          dockMargin ??
          const EdgeInsets.fromLTRB(
            AppSpacing.s2,
            0,
            AppSpacing.s2,
            AppSpacing.s1,
          ),
      child: GlassSurface(
        level: GlassLevel.subtle,
        borderRadius: dockBorderRadius,
        padding: EdgeInsets.zero,
        blurSigma: dockBlurSigma,
        shadow: true,
        highlight: showRim,
        borderColor: colors.glassBorder,
        highlightColor: colors.glassHighlight,
        child: innerBar,
      ),
    );
  }
}

/// 玻璃边缘光学 painter：外描边 + 折射渐变带 + 顶部镜面亮线 + 内描边。
class _GlassRimPainter extends CustomPainter {
  const _GlassRimPainter({
    required this.borderColor,
    required this.highlightColor,
    required this.rimLightColor,
    required this.rimShadeColor,
    required this.innerLineColor,
    required this.radius,
    required this.strokeWidth,
    required this.refraction,
    required this.innerBorder,
  });

  final Color borderColor;
  final Color highlightColor;
  final Color rimLightColor;
  final Color rimShadeColor;
  final Color innerLineColor;
  final double radius;
  final double strokeWidth;
  final bool refraction;
  final bool innerBorder;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final outerRRect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(radius),
    ).deflate(strokeWidth / 2);

    // 1) 外描边：定义玻璃轮廓。
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = borderColor;
    canvas.drawRRect(outerRRect, borderPaint);

    // 2) 折射边缘带：沿轮廓的渐变宽描边，左上受光、右下背光，
    //    模拟透镜边缘对背景的折射/色散观感（纯 Canvas 模拟，无 shader）。
    if (refraction) {
      final bandWidth = (strokeWidth * 3.6).clamp(2.5, 5.0).toDouble();
      final bandRRect = RRect.fromRectAndRadius(
        rect,
        Radius.circular(radius),
      ).deflate(bandWidth / 2 + strokeWidth * 0.5);
      final bandPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = bandWidth
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            rimLightColor,
            rimLightColor.withValues(alpha: rimLightColor.a * 0.28),
            rimShadeColor,
          ],
          stops: const <double>[0, 0.4, 1],
        ).createShader(rect);
      canvas.drawRRect(bandRRect, bandPaint);

      // 透镜背光侧内阴影：沿下缘的暗色渐变带，强化边缘厚度与折射感。
      final shadeRRect = RRect.fromRectAndRadius(
        rect,
        Radius.circular(radius),
      ).deflate(strokeWidth + 1.5);
      final shadePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            rimShadeColor.withValues(alpha: 0),
            rimShadeColor,
          ],
          stops: const <double>[0.55, 1],
        ).createShader(rect);
      canvas.drawRRect(shadeRRect, shadePaint);
    }

    // 3) 顶部镜面亮线：纵向渐变让上缘最亮、向下快速衰减。
    final glintPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth + 0.5
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          highlightColor,
          highlightColor.withValues(alpha: highlightColor.a * 0.18),
          highlightColor.withValues(alpha: 0),
        ],
        stops: const <double>[0, 0.32, 0.72],
      ).createShader(rect);
    canvas.drawRRect(outerRRect, glintPaint);

    // 4) 内侧细描边：与外描边组成双层描边，强化玻璃厚度感。
    if (innerBorder) {
      final innerRRect = RRect.fromRectAndRadius(
        rect,
        Radius.circular(radius),
      ).deflate(strokeWidth + 1.0);
      final innerPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = innerLineColor.withValues(alpha: innerLineColor.a * 0.45);
      canvas.drawRRect(innerRRect, innerPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _GlassRimPainter oldDelegate) {
    return oldDelegate.borderColor != borderColor ||
        oldDelegate.highlightColor != highlightColor ||
        oldDelegate.rimLightColor != rimLightColor ||
        oldDelegate.rimShadeColor != rimShadeColor ||
        oldDelegate.innerLineColor != innerLineColor ||
        oldDelegate.radius != radius ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.refraction != refraction ||
        oldDelegate.innerBorder != innerBorder;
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
