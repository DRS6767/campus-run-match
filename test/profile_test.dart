import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/profile/application/profile_controller.dart';
import 'package:campus_run_match/features/profile/data/profile_store.dart';
import 'package:campus_run_match/features/profile/domain/user_profile.dart';
import 'package:campus_run_match/features/profile/presentation/profile_setup_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('资料可见性：整体开关 / 逐项开关 / 所属大学 / 空字段都不外发', () {
    const profile = UserProfile(
      username: '阿升',
      university: '广州大学',
      college: '音乐舞蹈学院',
      major: '',
      nickname: 'Risheng',
      qq: '123456',
      wechat: 'wx_ab',
      showOverall: true,
      fieldVisible: <ProfileField, bool>{
        ProfileField.wechat: false,
        ProfileField.qq: false,
      },
    );
    final summary = profile.visibleSummary();
    expect(summary['username'], '阿升');
    expect(summary['university'], '广州大学');
    expect(summary['college'], '音乐舞蹈学院');
    expect(summary['nickname'], 'Risheng');
    expect(summary.containsKey('major'), isFalse);
    expect(summary.containsKey('qq'), isFalse);
    expect(summary.containsKey('wechat'), isFalse);
    expect(profile.hiddenFilledCount, 2);
    expect(UserProfile.displayNameOf(summary), 'Risheng');

    const hiddenAll = UserProfile(
      username: '阿升',
      university: '广州大学',
      showOverall: false,
    );
    expect(hiddenAll.visibleSummary(), {'username': '阿升'});
  });

  test('资料 JSON 本机往返保留所属大学与展示开关', () {
    const profile = UserProfile(
      username: '测试跑友',
      university: '华南师范大学',
      major: '音乐教育',
      showOverall: true,
      fieldVisible: <ProfileField, bool>{ProfileField.major: false},
    );
    final restored = UserProfile.fromJson(profile.toJson());
    expect(restored.username, '测试跑友');
    expect(restored.university, '华南师范大学');
    expect(restored.major, '音乐教育');
    expect(restored.isFieldVisible(ProfileField.major), isFalse);
    expect(restored.isFieldVisible(ProfileField.university), isTrue);
  });

  Future<void> pumpProfile(
    WidgetTester tester,
    ProfileController controller, {
    bool firstRun = false,
  }) async {
    tester.view.physicalSize = const Size(800, 2800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: ProfileSetupPage(
          key: firstRun ? const ValueKey('profile-first-run') : null,
          controller: controller,
          firstRun: firstRun,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('首次启动：用户名必填，保存后写入本机，逐项/整体开关生效', (tester) async {
    final controller = ProfileController();
    addTearDown(controller.dispose);
    await controller.ensureLoaded();
    expect(controller.hasProfile, isFalse);
    await pumpProfile(tester, controller, firstRun: true);

    await tester.tap(find.byKey(const ValueKey('profile-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-username-error')), findsOneWidget);
    expect(controller.hasProfile, isFalse);

    await tester.enterText(
      find.byKey(const ValueKey('profile-username-input')),
      '阿升',
    );
    await tester.enterText(
      find.byKey(const ValueKey('profile-university-input')),
      '广州大学',
    );
    await tester.enterText(
      find.byKey(const ValueKey('profile-wechat-input')),
      'wx_ab',
    );
    await tester.tap(find.byKey(const ValueKey('profile-wechat-visible')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-save')));
    await tester.pumpAndSettle();

    expect(controller.hasProfile, isTrue);
    final loaded = await const ProfileStore().load();
    expect(loaded, isNotNull);
    expect(loaded!.username, '阿升');
    expect(loaded.university, '广州大学');
    expect(loaded.wechat, 'wx_ab');
    expect(loaded.isFieldVisible(ProfileField.wechat), isFalse);
    expect(loaded.visibleSummary().containsKey('wechat'), isFalse);
    expect(loaded.visibleSummary()['university'], '广州大学');
  });

  testWidgets('设置页可再次编辑资料并修改所属大学', (tester) async {
    final controller = ProfileController();
    addTearDown(controller.dispose);
    await controller.save(const UserProfile(username: '阿升', university: '广州大学'));
    await pumpProfile(tester, controller);
    expect(find.text('我的资料'), findsOneWidget);
    final uni = find.byKey(const ValueKey('profile-university-input'));
    await tester.enterText(uni, '中山大学');
    await tester.tap(find.byKey(const ValueKey('profile-save')));
    await tester.pumpAndSettle();
    expect(controller.profile?.university, '中山大学');
  });
}
