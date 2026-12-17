import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/core/theme/app_tokens.dart';
import 'package:campus_run_match/core/widgets/app_glass_dock.dart';
import 'package:campus_run_match/core/widgets/app_wallpaper.dart';
import 'package:campus_run_match/core/widgets/glass.dart';
import 'package:campus_run_match/core/widgets/primary_button.dart';
import 'package:campus_run_match/core/widgets/secondary_button.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

/// 把玻璃组件放在液态玻璃壁纸和深色底之上，验证真实玻璃层已经接管。
Widget _host(Widget child, {Brightness brightness = Brightness.light}) {
  return lg.LiquidGlassWidgets.wrap(
    theme: const lg.GlassThemeData.ios27(),
    respectSystemAccessibility: false,
    child: CupertinoApp(
      debugShowCheckedModeBanner: false,
      theme: brightness == Brightness.light
          ? AppTheme.light()
          : AppTheme.dark(),
      home: CupertinoPageScaffold(
        backgroundColor: const Color(0xFF2563EB),
        child: Stack(
          children: <Widget>[
            const Positioned.fill(child: AppWallpaper()),
            Center(child: child),
          ],
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('GlassSurface 使用 liquid_glass_widgets 的真实玻璃容器并保留内容', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        GlassSurface(
          borderRadius: AppRadius.l,
          padding: const EdgeInsets.all(AppSpacing.s2),
          child: const Text('玻璃表面'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(GlassSurface), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(GlassSurface),
        matching: find.byType(lg.GlassContainer),
      ),
      findsOneWidget,
    );
    expect(find.text('玻璃表面'), findsOneWidget);
  });

  testWidgets('GlassCard / GlassBar / GlassPill 都渲染真实玻璃容器', (tester) async {
    await tester.pumpWidget(
      _host(
        const Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            GlassCard(child: Text('卡片')),
            GlassBar(child: Text('横条')),
            GlassPill(child: Text('胶囊')),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(lg.GlassContainer), findsNWidgets(3));
    expect(find.text('卡片'), findsOneWidget);
    expect(find.text('横条'), findsOneWidget);
    expect(find.text('胶囊'), findsOneWidget);
  });

  testWidgets('GlassTabBar 为悬浮液态玻璃坞，tab 可正常切换', (tester) async {
    var selected = 0;
    await tester.pumpWidget(
      _host(
        StatefulBuilder(
          builder: (context, setState) => lg.GlassScaffold(
            background: const AppWallpaper(),
            bottomBar: lg.GlassTabBar.bottom(
              selectedIndex: selected,
              onTabSelected: (index) => setState(() => selected = index),
              tabs: const <lg.GlassTab>[
                lg.GlassTab(icon: Icon(CupertinoIcons.location), label: '约跑'),
                lg.GlassTab(icon: Icon(CupertinoIcons.chart_bar), label: '记录'),
                lg.GlassTab(icon: Icon(CupertinoIcons.settings), label: '设置'),
              ],
            ),
            body: Center(child: Text('tab-$selected')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('tab-0'), findsOneWidget);
    expect(find.byType(lg.GlassTabBar), findsOneWidget);

    await tester.tap(find.text('记录').first);
    await tester.pumpAndSettle();
    expect(find.text('tab-1'), findsOneWidget);

    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    expect(find.text('tab-2'), findsOneWidget);
  });

  testWidgets('主 / 次按钮整块可点，禁用态不响应且不崩', (tester) async {
    var primaryTaps = 0;
    var secondaryTaps = 0;

    await tester.pumpWidget(
      _host(
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              PrimaryButton(label: '主按钮', onPressed: () => primaryTaps++),
              const SizedBox(height: AppSpacing.s1),
              SecondaryButton(label: '次按钮', onPressed: () => secondaryTaps++),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(PrimaryButton));
    await tester.pump();
    expect(primaryTaps, 1);

    await tester.tap(find.byType(SecondaryButton));
    await tester.pump();
    expect(secondaryTaps, 1);

    await tester.pumpWidget(
      _host(const PrimaryButton(label: '禁用主按钮', onPressed: null)),
    );
    await tester.pumpAndSettle();
    expect(find.text('禁用主按钮'), findsOneWidget);
    await tester.tap(find.byType(PrimaryButton));
    await tester.pump();
    expect(primaryTaps, 1, reason: '禁用按钮不应触发回调');
  });

  testWidgets('AppWallpaper 是纯净分组灰底，不再绘制装饰光斑', (tester) async {
    await tester.pumpWidget(_host(const SizedBox.expand()));
    await tester.pumpAndSettle();

    final boxes = find.descendant(
      of: find.byType(AppWallpaper),
      matching: find.byType(ColoredBox),
    );
    expect(boxes, findsOneWidget);
    expect(tester.widget<ColoredBox>(boxes).color, AppColors.light.bg);
    expect(
      find.descendant(
        of: find.byType(AppWallpaper),
        matching: find.byType(DecoratedBox),
      ),
      findsNothing,
    );
  });

  testWidgets('AppGlassDock 比例对齐耄耋阅读：3 格 236×64、底部留 8、可切换', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var selected = 0;
    await tester.pumpWidget(
      lg.LiquidGlassWidgets.wrap(
        theme: const lg.GlassThemeData.ios27(),
        respectSystemAccessibility: false,
        child: CupertinoApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: MediaQuery(
            data: const MediaQueryData(size: Size(390, 844)),
            child: CupertinoPageScaffold(
              child: Stack(
                children: <Widget>[
                  const Positioned.fill(child: AppWallpaper()),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: StatefulBuilder(
                      builder: (context, setState) => AppGlassDock(
                        selectedIndex: selected,
                        onSelected: (i) => setState(() => selected = i),
                        items: const <AppDockItem>[
                          AppDockItem(
                            icon: CupertinoIcons.location,
                            iconKey: ValueKey('dock-test-run'),
                            label: '约跑',
                          ),
                          AppDockItem(
                            icon: CupertinoIcons.chart_bar,
                            iconKey: ValueKey('dock-test-records'),
                            label: '记录',
                          ),
                          AppDockItem(
                            icon: CupertinoIcons.settings,
                            iconKey: ValueKey('dock-test-settings'),
                            label: '设置',
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final bar = find.byKey(const ValueKey('app-glass-dock-bar'));
    expect(tester.getSize(bar), const Size(236, 64));
    expect(tester.getBottomLeft(bar).dy, 844 - AppGlassDock.bottomGap);
    expect(tester.getCenter(bar).dx, 390 / 2);

    await tester.tap(find.byKey(const ValueKey('dock-test-records')));
    await tester.pumpAndSettle();
    expect(selected, 1);
    await tester.tap(find.byKey(const ValueKey('dock-test-settings')));
    await tester.pumpAndSettle();
    expect(selected, 2);

    expect(AppGlassDock.widthFor(3, 390), 236);
    expect(AppGlassDock.widthFor(4, 430), 312);
    expect(AppGlassDock.widthFor(3, 320), 236);
    expect(AppGlassDock.widthFor(3, 240), 216);
  });

  testWidgets('浅 / 深色主题下壁纸与玻璃组件都生效，token 随主题切换', (tester) async {
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        _host(const GlassSurface(child: Text('主题玻璃')), brightness: brightness),
      );
      await tester.pumpAndSettle();

      final element = tester.element(find.byType(GlassSurface));
      final colors = AppColors.of(element);
      expect(
        colors.bg,
        brightness == Brightness.light ? AppColors.light.bg : AppColors.dark.bg,
      );
      expect(find.byType(AppWallpaper), findsOneWidget);
      expect(find.byType(lg.GlassContainer), findsOneWidget);
      expect(find.text('主题玻璃'), findsOneWidget);
    }
  });
}
