import 'dart:io';

import 'package:campus_run_match/app.dart';
import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/core/theme/app_tokens.dart';
import 'package:campus_run_match/core/widgets/empty_state.dart';
import 'package:campus_run_match/features/campus/application/campus_selection_controller.dart';
import 'package:campus_run_match/features/campus/data/campus_repository.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/profile/data/profile_store.dart';
import 'package:campus_run_match/features/profile/domain/user_profile.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeCampusRepository extends CampusRepository {
  const _FakeCampusRepository(this.dataset);

  final CampusDataset dataset;

  @override
  Future<CampusDataset> loadBundled() async => dataset;
}

CampusSelectionController _controller() {
  final dataset = CampusDataset.decode(
    File('assets/data/campuses.json').readAsStringSync(),
  );
  return CampusSelectionController(repository: _FakeCampusRepository(dataset));
}

final String _seededProfile = ProfileStore.encode(
  const UserProfile(username: '测试跑友'),
);

void main() {
  testWidgets('三个 tab 可以切换，各自显示空状态', (tester) async {
    SharedPreferences.setMockInitialValues({
      ProfileStore.storageKey: _seededProfile,
    });
    final controller = _controller();
    addTearDown(controller.dispose);
    await tester.pumpWidget(CampusRunApp(campusController: controller));
    await tester.pumpAndSettle();

    expect(find.text('还没有定位'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tab-records')).first);
    await tester.pumpAndSettle();
    expect(find.text('还没有跑步记录'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tab-settings')).first);
    await tester.pumpAndSettle();
    expect(find.text('已确认校区'), findsOneWidget);
    expect(find.text('未设置'), findsOneWidget);
  });

  testWidgets('隐藏 tab 暂停动画并隔离重绘', (tester) async {
    SharedPreferences.setMockInitialValues({
      ProfileStore.storageKey: _seededProfile,
    });
    final controller = _controller();
    addTearDown(controller.dispose);
    await tester.pumpWidget(CampusRunApp(campusController: controller));
    await tester.pumpAndSettle();

    TickerMode tickerFor(int i) => tester.widget<TickerMode>(
      find.byKey(ValueKey('home-tab-ticker-$i'), skipOffstage: false),
    );

    expect(tickerFor(0).enabled, isTrue);
    expect(tickerFor(1).enabled, isFalse);
    expect(tickerFor(2).enabled, isFalse);
    expect(find.byKey(const ValueKey('home-tab-page-0')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tab-records')).first);
    await tester.pumpAndSettle();
    expect(tickerFor(0).enabled, isFalse);
    expect(tickerFor(1).enabled, isTrue);
    expect(tickerFor(2).enabled, isFalse);
    expect(find.byKey(const ValueKey('home-tab-page-1')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tab-records')).first);
    await tester.pump();
    expect(tickerFor(1).enabled, isTrue);
  });

  testWidgets('EmptyState 显示标题，主操作可点', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: CupertinoPageScaffold(
          child: EmptyState(
            title: '还没有定位',
            primaryLabel: '获取定位',
            onPrimary: () => taps++,
          ),
        ),
      ),
    );

    expect(find.text('还没有定位'), findsOneWidget);
    await tester.tap(find.text('获取定位'));
    expect(taps, 1);
  });

  test('字号恰好 4 档：28 / 20 / 17 / 13', () {
    final sizes = AppText.all.map((s) => s.fontSize).toSet();
    expect(sizes, {28.0, 20.0, 17.0, 13.0});
    expect(AppText.all, hasLength(4));
  });

  test('iOS 27 标题字重与语义色对齐耄耋阅读', () {
    expect(AppText.display.fontWeight, FontWeight.w800);
    expect(AppText.title.fontWeight, FontWeight.w700);
    expect(AppColors.light.accentSoft, const Color(0xFFD6EAFF));
    expect(AppColors.light.danger, const Color(0xFFFF3B30));
    expect(AppColors.dark.danger, const Color(0xFFFF453A));
  });

  test('间距 token 都是 8 的倍数（触控 44 除外）', () {
    const values = [
      AppSpacing.s1,
      AppSpacing.s2,
      AppSpacing.s3,
      AppSpacing.s4,
      AppSpacing.page,
      AppSpacing.section,
      AppRadius.s,
      AppRadius.l,
    ];
    for (final v in values) {
      expect(v % 8, 0, reason: '$v 不是 8 的倍数');
    }
    expect(AppSpacing.minTouch, 44);
  });
}
