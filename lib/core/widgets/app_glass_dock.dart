import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

import '../theme/app_tokens.dart';

/// 底部 Dock 的单个页签。
class AppDockItem {
  const AppDockItem({required this.icon, required this.label, this.iconKey});

  final IconData icon;
  final String label;

  /// 图标上的测试 / 定位 Key（保留既有 `tab-*` 约定）。
  final Key? iconKey;
}

/// 紧凑悬浮液态玻璃 Dock，比例对齐「耄耋阅读」的 GlassDock：
///
/// - 外胶囊高 64，内格高 56，四周内边距 4；
/// - 单格最小宽 76，宽度由格数撑开（3 格 = 3 × 76 + 8 = 236），
///   居中悬浮，左右最多各留 12，绝不拉满整行；
/// - 距底部安全区 8，与屏幕底部保持呼吸感；
/// - 选中滑块与图标同格宽（76 × 56 胶囊），静息态是 10% 黑白叠色；
/// - 图标 24、标签 11，选中用系统蓝，未选中用正文黑 / 白。
///
/// 玻璃本体仍由 `liquid_glass_widgets` 的真实着色器驱动（premium 档，
/// 模糊 / 折射 / 色散 / 菲涅尔高光），只是外轮廓按上述比例收紧。
class AppGlassDock extends StatelessWidget {
  const AppGlassDock({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<AppDockItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// 外胶囊高度（对齐耄耋阅读 DockGlass.barHeight）。
  static const double barHeight = 64;

  /// 图标格 / 选中滑块高度（dockInner）。
  static const double innerHeight = 56;

  /// 胶囊内边距（四边各 4）。
  static const double outerPadding = 4;

  /// 单格最小宽度（耄耋阅读 dockTabMinWidth）。
  static const double tabMinWidth = 76;

  /// 屏幕左右最小留白。
  static const double sideGap = 12;

  /// 距底部安全区的间距。
  static const double bottomGap = 8;

  /// 由格数撑开的内容宽度：3 格 → 236；窄屏再按可用宽度收紧。
  static double widthFor(int tabCount, double availableWidth) {
    final want = tabCount * tabMinWidth + outerPadding * 2;
    final fit = math.max(0.0, availableWidth - sideGap * 2);
    return math.min(want, fit);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final width = widthFor(items.length, screenWidth);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: bottomGap),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: sideGap),
        child: Center(
          child: SizedBox(
            key: const ValueKey('app-glass-dock-bar'),
            width: width,
            height: barHeight,
            child: RepaintBoundary(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(barHeight / 2),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: const Color(0xFF000000)
                          .withValues(alpha: dark ? 0.2 : 0.1),
                      blurRadius: 10,
                    ),
                  ],
                ),
                child: lg.GlassContainer(
                  shape: const lg.LiquidRoundedSuperellipse(
                    borderRadius: barHeight / 2,
                  ),
                  quality: lg.GlassQuality.premium,
                  useOwnLayer: true,
                  clipBehavior: Clip.antiAlias,
                  settings: lg.LiquidGlassSettings(
                    thickness: 22,
                    blur: 4.4,
                    glassColor: dark
                        ? const Color(0x66121212)
                        : const Color(0x66FAFAFA),
                    chromaticAberration: 0.02,
                    lightIntensity: 1.0,
                    refractiveIndex: 1.3,
                    saturation: 1.5,
                    shadowElevation: 0,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(outerPadding),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final tabWidth =
                            constraints.maxWidth / math.max(1, items.length);
                        return Stack(
                          clipBehavior: Clip.none,
                          children: <Widget>[
                            AnimatedPositioned(
                              duration: const Duration(milliseconds: 280),
                              curve: Curves.easeOutCubic,
                              left: selectedIndex * tabWidth,
                              top: 0,
                              width: tabWidth,
                              height: innerHeight,
                              child: DecoratedBox(
                                decoration: ShapeDecoration(
                                  shape: const lg.LiquidRoundedSuperellipse(
                                    borderRadius: innerHeight / 2,
                                  ),
                                  color: dark
                                      ? const Color(0x1AFFFFFF)
                                      : const Color(0x1A000000),
                                ),
                              ),
                            ),
                            Row(
                              children: <Widget>[
                                for (var i = 0; i < items.length; i++)
                                  Expanded(
                                    child: _DockTab(
                                      item: items[i],
                                      selected: i == selectedIndex,
                                      dark: dark,
                                      accent: c.accent,
                                      onTap: () => onSelected(i),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockTab extends StatelessWidget {
  const _DockTab({
    required this.item,
    required this.selected,
    required this.dark,
    required this.accent,
    required this.onTap,
  });

  final AppDockItem item;
  final bool selected;
  final bool dark;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const white = Color(0xFFFFFFFF);
    const black = Color(0xFF000000);
    final base = dark ? white : black;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (!selected) {
            HapticFeedback.selectionClick();
          }
          onTap();
        },
        child: SizedBox(
          height: AppGlassDock.innerHeight,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              KeyedSubtree(
                key: item.iconKey,
                child: Icon(
                  item.icon,
                  size: 24,
                  color: selected ? accent : base.withValues(alpha: 0.88),
                ),
              ),
              const SizedBox(height: 1),
              Text(
                item.label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11,
                  height: 1,
                  fontWeight: FontWeight.w500,
                  color: selected ? accent : base.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
