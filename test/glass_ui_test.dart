import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/core/theme/app_tokens.dart';
import 'package:campus_run_match/core/widgets/glass.dart';
import 'package:campus_run_match/core/widgets/primary_button.dart';
import 'package:campus_run_match/core/widgets/secondary_button.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

/// 把玻璃组件放在一块彩色背景之上，模拟“底层内容透出”的场景。
Widget _host(Widget child, {Brightness brightness = Brightness.light}) {
  final colors = brightness == Brightness.light
      ? AppColors.light
      : AppColors.dark;
  return CupertinoApp(
    debugShowCheckedModeBanner: false,
    theme: brightness == Brightness.light
        ? AppTheme.light()
        : AppTheme.dark(),
    home: CupertinoPageScaffold(
      backgroundColor: colors.bg,
      child: Stack(
        children: <Widget>[
          const Positioned.fill(
            child: ColoredBox(color: Color(0xFF2563EB)),
          ),
          Center(child: child),
        ],
      ),
    ),
  );
}

void main() {
  testWidgets('GlassSurface 具备模糊 / 裁剪 / 渐变高光 / 描边 painter，且背景层不拦截点击', (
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

    // 真实背景模糊层。
    expect(find.byType(BackdropFilter), findsOneWidget);
    // 圆角裁剪。
    expect(find.byType(ClipRRect), findsOneWidget);
    // 边缘折射 / 内外描边 / 顶部高光 painter。
    expect(find.byType(CustomPaint), findsWidgets);
    // 镜面渐变高光层（DecoratedBox + LinearGradient）。
    final decorated = tester.widgetList<DecoratedBox>(
      find.descendant(
        of: find.byType(GlassSurface),
        matching: find.byType(DecoratedBox),
      ),
    );
    final hasGradient = decorated.any((box) {
      final decoration = box.decoration;
      return decoration is BoxDecoration && decoration.gradient != null;
    });
    expect(hasGradient, isTrue, reason: '玻璃表面必须包含渐变高光层');

    // 模糊层与高光层都被 IgnorePointer 包裹，不挡内容点击。
    expect(
      find.ancestor(
        of: find.byType(BackdropFilter),
        matching: find.byType(IgnorePointer),
      ),
      findsWidgets,
    );
    expect(
      find.descendant(
        of: find.byType(GlassSurface),
        matching: find.byType(IgnorePointer),
      ),
      findsWidgets,
    );

    expect(find.text('玻璃表面'), findsOneWidget);
  });

  testWidgets('关闭 highlight 时不绘制边缘 painter（可配置）', (tester) async {
    await tester.pumpWidget(
      _host(
        const GlassSurface(
          highlight: false,
          child: Text('无描边'),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(GlassSurface),
        matching: find.byType(CustomPaint),
      ),
      findsNothing,
    );
  });

  testWidgets('GlassCard / GlassBar / GlassPill 都渲染玻璃层', (tester) async {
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

    expect(find.byType(BackdropFilter), findsNWidgets(3));
    expect(find.byType(CustomPaint), findsNWidgets(3));
    expect(find.text('卡片'), findsOneWidget);
    expect(find.text('横条'), findsOneWidget);
    expect(find.text('胶囊'), findsOneWidget);
  });

  testWidgets('GlassTabBar 默认是悬浮玻璃坞：内含 GlassSurface，tab 可正常切换', (
    tester,
  ) async {
    await tester.pumpWidget(
      CupertinoApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: CupertinoTabScaffold(
          tabBar: GlassTabBar(
            activeColor: AppColors.light.accent,
            inactiveColor: AppColors.light.textSecondary,
            items: const <BottomNavigationBarItem>[
              BottomNavigationBarItem(
                icon: Icon(CupertinoIcons.location),
                label: '约跑',
              ),
              BottomNavigationBarItem(
                icon: Icon(CupertinoIcons.chart_bar),
                label: '记录',
              ),
              BottomNavigationBarItem(
                icon: Icon(CupertinoIcons.settings),
                label: '设置',
              ),
            ],
          ),
          tabBuilder: (context, index) => CupertinoPageScaffold(
            child: Center(child: Text('tab-$index')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('tab-0'), findsOneWidget);

    // 坞内是玻璃容器。
    expect(
      find.descendant(
        of: find.byType(GlassTabBar),
        matching: find.byType(GlassSurface),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(GlassTabBar),
        matching: find.byType(BackdropFilter),
      ),
      findsWidgets,
    );
    // 悬浮外边距（Padding 包裹玻璃坞）。
    expect(
      find.ancestor(
        of: find.byType(GlassSurface),
        matching: find.byType(Padding),
      ),
      findsWidgets,
    );
    // 坞的边缘 painter 存在。
    expect(
      find.descendant(
        of: find.byType(GlassTabBar),
        matching: find.byType(CustomPaint),
      ),
      findsWidgets,
    );

    // 切换到记录 tab。
    await tester.tap(find.byIcon(CupertinoIcons.chart_bar));
    await tester.pumpAndSettle();
    expect(find.text('tab-1'), findsOneWidget);

    // 切换到设置 tab。
    await tester.tap(find.byIcon(CupertinoIcons.settings));
    await tester.pumpAndSettle();
    expect(find.text('tab-2'), findsOneWidget);

    // 切回约跑。
    await tester.tap(find.byIcon(CupertinoIcons.location));
    await tester.pumpAndSettle();
    expect(find.text('tab-0'), findsOneWidget);
  });

  testWidgets('GlassTabBar dock=false 回退通栏样式且仍可切换', (tester) async {
    await tester.pumpWidget(
      CupertinoApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: CupertinoTabScaffold(
          tabBar: GlassTabBar(
            dock: false,
            items: const <BottomNavigationBarItem>[
              BottomNavigationBarItem(
                icon: Icon(CupertinoIcons.location),
                label: '约跑',
              ),
              BottomNavigationBarItem(
                icon: Icon(CupertinoIcons.chart_bar),
                label: '记录',
              ),
            ],
          ),
          tabBuilder: (context, index) =>
              Center(child: Text('legacy-$index')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('legacy-0'), findsOneWidget);
    await tester.tap(find.byIcon(CupertinoIcons.chart_bar));
    await tester.pumpAndSettle();
    expect(find.text('legacy-1'), findsOneWidget);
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
              PrimaryButton(
                label: '主按钮',
                onPressed: () => primaryTaps++,
              ),
              const SizedBox(height: AppSpacing.s1),
              SecondaryButton(
                label: '次按钮',
                onPressed: () => secondaryTaps++,
              ),
            ],
          ),
        ),
      ),
    );

    // 点按钮组件中心（不是只点文字），验证整块可点。
    await tester.tap(find.byType(PrimaryButton));
    await tester.pump();
    expect(primaryTaps, 1);

    await tester.tap(find.byType(SecondaryButton));
    await tester.pump();
    expect(secondaryTaps, 1);

    // 禁用态：onPressed 为 null，构建正常。
    await tester.pumpWidget(
      _host(const PrimaryButton(label: '禁用主按钮', onPressed: null)),
    );
    expect(find.text('禁用主按钮'), findsOneWidget);
    await tester.tap(find.byType(PrimaryButton));
    await tester.pump();
    expect(primaryTaps, 1, reason: '禁用按钮不应触发回调');
  });

  testWidgets('浅 / 深色主题下玻璃组件都生效，token 随主题切换', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        _host(
          const GlassSurface(child: Text('主题玻璃')),
          brightness: brightness,
        ),
      );

      final element = tester.element(find.byType(GlassSurface));
      final colors = AppColors.of(element);
      expect(
        colors.bg,
        brightness == Brightness.light
            ? AppColors.light.bg
            : AppColors.dark.bg,
      );
      expect(
        colors.glassSheen,
        brightness == Brightness.light
            ? AppColors.light.glassSheen
            : AppColors.dark.glassSheen,
      );
      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);
      expect(find.text('主题玻璃'), findsOneWidget);
    }
  });
}
