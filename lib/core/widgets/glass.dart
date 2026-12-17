import 'package:flutter/cupertino.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

import '../theme/app_tokens.dart';

/// 玻璃表面强度（保留旧调用方 API，实际光学效果由 liquid_glass_widgets 驱动）。
enum GlassLevel { subtle, regular, strong }

/// 真正的液态玻璃表面：基于 `liquid_glass_widgets` 的着色器折射、色散、
/// 菲涅尔高光与真实背景采样，不再使用手绘渐变模拟。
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

  final Widget child;
  final GlassLevel level;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final Color? tintColor;
  final double tintStrength;
  final Color? borderColor;
  final Color? highlightColor;
  final double blurSigma;
  final double borderWidth;
  final bool highlight;
  final bool sheen;
  final bool refraction;
  final bool innerBorder;
  final bool shadow;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final accent = tintColor != null && tintColor == c.accent;
    final tint = tintColor;
    final hasCustomTint = tint != null;
    final settings = hasCustomTint
        ? lg.LiquidGlassSettings(
            thickness: switch (level) {
              GlassLevel.subtle => 12,
              GlassLevel.regular => 16,
              GlassLevel.strong => 22,
            },
            blur: 4.5,
            glassColor: tint.withValues(
              alpha: (accent ? 0.86 : 0.38) * tintStrength.clamp(0.0, 1.0),
            ),
            chromaticAberration: accent ? 0.01 : 0.008,
            lightIntensity: accent ? 0.78 : 0.66,
            refractiveIndex: 1.2,
            saturation: accent ? 1.25 : 1.5,
            shadowElevation: shadow ? 1.0 : 0.7,
          )
        : null;
    final shape = lg.LiquidRoundedSuperellipse(borderRadius: borderRadius);
    final container = lg.GlassContainer(
      shape: shape,
      padding: padding,
      settings: settings,
      useOwnLayer: hasCustomTint,
      // 性能分级：输入框 / 禁用态走无着色器 BackdropFilter；其余玻璃卡片与按钮使用
      // standard 单通道着色器；premium 只留给 AppBar / TabBar / 弹层等导航控制层。
      quality: level == GlassLevel.subtle
          ? lg.GlassQuality.minimal
          : hasCustomTint
          ? lg.GlassQuality.standard
          : null,
      clipBehavior: clipBehavior,
      child: child,
    );
    if (!shadow) return container;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: c.glassShadow,
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: container,
    );
  }
}

/// 玻璃卡片。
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

/// 玻璃横条：悬浮顶部工具条、底部操作条等。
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

/// 玻璃小胶囊（8pt 圆角）。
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
