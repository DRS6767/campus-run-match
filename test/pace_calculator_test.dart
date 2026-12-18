import 'dart:io';

import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/run/application/run_list_controller.dart';
import 'package:campus_run_match/features/run/data/run_repository.dart';
import 'package:campus_run_match/features/run/domain/pace_math.dart';
import 'package:campus_run_match/features/run/domain/run_session.dart';
import 'package:campus_run_match/features/run/presentation/pace_calculator_page.dart';
import 'package:campus_run_match/features/run/presentation/run_list_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

class _EmptyRunRepository extends RunRepository {
  _EmptyRunRepository()
    : super(directoryProvider: () async => Directory.systemTemp);

  @override
  Future<List<RunSession>> list() async => const [];
}

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data!;

Future<void> _pumpCalculator(WidgetTester tester) async {
  await tester.pumpWidget(
    CupertinoApp(
      key: UniqueKey(),
      theme: AppTheme.light(),
      home: const PaceCalculatorPage(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('PaceMath', () {
    test('算配速：用时 ÷ 距离；距离或用时非法返回 null', () {
      expect(PaceMath.paceSPerKm(distanceKm: 5, durationS: 1500), 300);
      expect(PaceMath.paceSPerKm(distanceKm: 10, durationS: 3030), 303);
      expect(PaceMath.paceSPerKm(distanceKm: 0, durationS: 1500), isNull);
      expect(PaceMath.paceSPerKm(distanceKm: -1, durationS: 1500), isNull);
      expect(PaceMath.paceSPerKm(distanceKm: 5, durationS: 0), isNull);
      expect(
        PaceMath.paceSPerKm(distanceKm: double.nan, durationS: 60),
        isNull,
      );
    });

    test('算用时：距离 × 配速，四舍五入到秒', () {
      expect(PaceMath.durationSeconds(distanceKm: 5, paceSPerKm: 330), 1650);
      expect(PaceMath.durationSeconds(distanceKm: 10, paceSPerKm: 300), 3000);
      expect(PaceMath.durationSeconds(distanceKm: 1.5, paceSPerKm: 301), 452);
      expect(PaceMath.durationSeconds(distanceKm: 0, paceSPerKm: 300), isNull);
      expect(PaceMath.durationSeconds(distanceKm: 5, paceSPerKm: 0), isNull);
      expect(
        PaceMath.durationSeconds(distanceKm: double.infinity, paceSPerKm: 300),
        isNull,
      );
    });

    test('算距离：用时 ÷ 配速；时长或配速非法返回 null', () {
      final km = PaceMath.distanceKm(durationS: 2700, paceSPerKm: 330);
      expect(km, isNotNull);
      expect(km!, closeTo(8.1818, 0.0001));
      expect(PaceMath.distanceKm(durationS: 1800, paceSPerKm: 360), 5);
      expect(PaceMath.distanceKm(durationS: 0, paceSPerKm: 360), isNull);
      expect(PaceMath.distanceKm(durationS: 1800, paceSPerKm: 0), isNull);
      expect(
        PaceMath.distanceKm(durationS: 1800, paceSPerKm: double.nan),
        isNull,
      );
    });
  });

  testWidgets('算配速：实时出结果，非法分秒提示且不编造结果', (tester) async {
    await _pumpCalculator(tester);
    expect(_textOf(tester, 'pace-result'), '--\'--"');

    await tester.enterText(
      find.byKey(const ValueKey('pace-distance-input')),
      '5',
    );
    await tester.pump();
    expect(_textOf(tester, 'pace-result'), '--\'--"');

    await tester.enterText(
      find.byKey(const ValueKey('pace-minutes-input')),
      '25',
    );
    await tester.enterText(
      find.byKey(const ValueKey('pace-seconds-input')),
      '0',
    );
    await tester.pump();
    expect(_textOf(tester, 'pace-result'), '5\'00"');

    await tester.enterText(
      find.byKey(const ValueKey('pace-seconds-input')),
      '30',
    );
    await tester.pump();
    expect(_textOf(tester, 'pace-result'), '5\'06"');

    await tester.enterText(
      find.byKey(const ValueKey('pace-seconds-input')),
      '60',
    );
    await tester.pump();
    expect(find.text('分和秒请填 0–59'), findsOneWidget);
    expect(_textOf(tester, 'pace-result'), '--\'--"');

    await tester.enterText(
      find.byKey(const ValueKey('pace-seconds-input')),
      '0',
    );
    await tester.enterText(
      find.byKey(const ValueKey('pace-distance-input')),
      '0',
    );
    await tester.pump();
    expect(find.text('距离需要大于 0'), findsOneWidget);
    expect(_textOf(tester, 'pace-result'), '--\'--"');
  });

  testWidgets('算用时：距离 + 目标配速 → 预计用时；切换模式保留输入', (tester) async {
    await _pumpCalculator(tester);
    await tester.enterText(
      find.byKey(const ValueKey('pace-distance-input')),
      '5',
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('pace-mode-1')));
    await tester.pump();
    expect(_textOf(tester, 'pace-result'), '--:--');

    await tester.enterText(
      find.byKey(const ValueKey('pace-pace-minutes-input')),
      '5',
    );
    await tester.enterText(
      find.byKey(const ValueKey('pace-pace-seconds-input')),
      '30',
    );
    await tester.pump();
    expect(_textOf(tester, 'pace-result'), '27:30');

    await tester.enterText(
      find.byKey(const ValueKey('pace-distance-input')),
      '10',
    );
    await tester.pump();
    expect(_textOf(tester, 'pace-result'), '55:00');

    await tester.enterText(
      find.byKey(const ValueKey('pace-pace-seconds-input')),
      '60',
    );
    await tester.pump();
    expect(find.text('配速的秒请填 0–59'), findsOneWidget);
    expect(_textOf(tester, 'pace-result'), '--:--');
  });

  testWidgets('算距离：用时 + 目标配速 → 可跑距离', (tester) async {
    await _pumpCalculator(tester);
    await tester.tap(find.byKey(const ValueKey('pace-mode-2')));
    await tester.pump();
    expect(_textOf(tester, 'pace-result'), '--.-- km');

    await tester.enterText(
      find.byKey(const ValueKey('pace-minutes-input')),
      '30',
    );
    await tester.enterText(
      find.byKey(const ValueKey('pace-seconds-input')),
      '0',
    );
    await tester.enterText(
      find.byKey(const ValueKey('pace-pace-minutes-input')),
      '6',
    );
    await tester.enterText(
      find.byKey(const ValueKey('pace-pace-seconds-input')),
      '0',
    );
    await tester.pump();
    expect(_textOf(tester, 'pace-result'), '5.00 km');

    await tester.enterText(
      find.byKey(const ValueKey('pace-pace-minutes-input')),
      '5',
    );
    await tester.enterText(
      find.byKey(const ValueKey('pace-pace-seconds-input')),
      '30',
    );
    await tester.pump();
    expect(_textOf(tester, 'pace-result'), '5.45 km');
  });

  testWidgets('记录页右上角「配速工具」入口可进入计算器（空记录也能进）', (tester) async {
    final controller = RunListController(repository: _EmptyRunRepository());
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RunListPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('还没有跑步记录'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pace-tool-entry')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('pace-mode-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('pace-result')), findsOneWidget);
  });

  testWidgets('配速模式分段控件使用 iOS 按压变淡反馈', (tester) async {
    await _pumpCalculator(tester);
    for (var i = 0; i < 3; i++) {
      final button = tester.widget<CupertinoButton>(
        find.byKey(ValueKey('pace-mode-$i')),
      );
      expect(button.pressedOpacity, 0.55);
      expect(button.onPressed, isNotNull);
    }
  });
}
