import 'dart:io';

import 'package:campus_run_match/app.dart';
import 'package:campus_run_match/core/theme/app_tokens.dart';
import 'package:campus_run_match/core/theme/appearance_controller.dart';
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

CampusSelectionController _campusController() {
  final dataset = CampusDataset.decode(
    File('assets/data/campuses.json').readAsStringSync(),
  );
  return CampusSelectionController(repository: _FakeCampusRepository(dataset));
}


final String _seededProfile = ProfileStore.encode(const UserProfile(username: '测试跑友'));

void main() {
  test('外观控制器默认跟随系统，切换后立即生效并写入本地', () async {
    SharedPreferences.setMockInitialValues({ProfileStore.storageKey: _seededProfile});
    final controller = AppearanceController();
    addTearDown(controller.dispose);
    await controller.ensureLoaded();
    expect(controller.mode, AppAppearance.system);
    expect(controller.resolveBrightness(Brightness.dark), Brightness.dark);
    expect(controller.resolveBrightness(Brightness.light), Brightness.light);

    await controller.setMode(AppAppearance.dark);
    expect(controller.resolveBrightness(Brightness.light), Brightness.dark);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(AppearanceStore.storageKey), 'dark');

    final restored = AppearanceController();
    addTearDown(restored.dispose);
    await restored.ensureLoaded();
    expect(restored.mode, AppAppearance.dark);
    expect(restored.resolveBrightness(Brightness.light), Brightness.dark);
  });

  test('无法识别的本地外观值回退为跟随系统', () async {
    SharedPreferences.setMockInitialValues({
      ProfileStore.storageKey: _seededProfile,
      AppearanceStore.storageKey: 'sepia',
    });
    final controller = AppearanceController();
    addTearDown(controller.dispose);
    await controller.ensureLoaded();
    expect(controller.mode, AppAppearance.system);
  });

  testWidgets('设置页可切换外观为深色，主题立即变深并持久化', (tester) async {
    SharedPreferences.setMockInitialValues({ProfileStore.storageKey: _seededProfile});
    final campusController = _campusController();
    addTearDown(campusController.dispose);
    final appearanceController = AppearanceController();
    addTearDown(appearanceController.dispose);

    await tester.pumpWidget(
      CampusRunApp(
        campusController: campusController,
        appearanceController: appearanceController,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(CupertinoIcons.settings));
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('appearance-row'));
    expect(row, findsOneWidget);
    expect(find.text('跟随系统'), findsOneWidget);

    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('appearance-dark')));
    await tester.pumpAndSettle();

    expect(appearanceController.mode, AppAppearance.dark);
    expect(find.text('深色'), findsOneWidget);
    final element = tester.element(row);
    expect(CupertinoTheme.of(element).brightness, Brightness.dark);
    expect(AppColors.of(element).bg, AppColors.dark.bg);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(AppearanceStore.storageKey), 'dark');

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('选择外观'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(appearanceController.mode, AppAppearance.dark);
  });

  testWidgets('系统为深色时，已保存的浅色偏好覆盖系统主题', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    SharedPreferences.setMockInitialValues({
      ProfileStore.storageKey: _seededProfile,
      AppearanceStore.storageKey: 'light',
    });
    final campusController = _campusController();
    addTearDown(campusController.dispose);

    await tester.pumpWidget(CampusRunApp(campusController: campusController));
    await tester.pumpAndSettle();

    final element = tester.element(find.text('还没有定位'));
    expect(CupertinoTheme.of(element).brightness, Brightness.light);
    expect(AppColors.of(element).bg, AppColors.light.bg);
    expect(MediaQuery.platformBrightnessOf(element), Brightness.light);
  });
}
