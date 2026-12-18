import 'dart:convert';
import 'dart:io';

import 'package:campus_run_match/app.dart';
import 'package:campus_run_match/core/geo/geo_utils.dart';
import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/application/campus_selection_controller.dart';
import 'package:campus_run_match/features/campus/data/campus_repository.dart';
import 'package:campus_run_match/features/campus/data/campus_selection_store.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/campus/domain/campus_selection.dart';
import 'package:campus_run_match/features/campus/domain/location_fix.dart';
import 'package:campus_run_match/features/campus/presentation/campus_search_page.dart';
import 'package:campus_run_match/features/location/data/location_service.dart';
import 'package:campus_run_match/features/profile/data/profile_store.dart';
import 'package:campus_run_match/features/profile/domain/user_profile.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class _FakeCampusRepository extends CampusRepository {
  const _FakeCampusRepository(this.dataset);

  final CampusDataset dataset;

  @override
  Future<CampusDataset> loadBundled() async => dataset;
}

class _FakeLocationService implements LocationService {
  _FakeLocationService(this.responses);

  final List<Object> responses;
  int fixCalls = 0;

  @override
  Future<LocationFix> getCurrentFix() async {
    final index = fixCalls < responses.length ? fixCalls : responses.length - 1;
    fixCalls++;
    final response = responses[index];
    if (response is LocationException) throw response;
    return response as LocationFix;
  }

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> openLocationSettings() async => true;

  @override
  Stream<LocationFix> watchForeground() => const Stream<LocationFix>.empty();
}

const _gafaCenter = Coordinate(23.041452, 113.377235);
const _gzdxCenter = Coordinate(23.044662, 113.367198);

LocationFix _fixAt(Coordinate coordinate, {double accuracyM = 12}) =>
    LocationFix(
      coordinate: coordinate,
      accuracyM: accuracyM,
      source: LocationSource.gps,
      at: DateTime.utc(2026, 12, 17, 8),
    );

late CampusDataset _dataset;

CampusSelectionController _newController() =>
    CampusSelectionController(repository: _FakeCampusRepository(_dataset));

void _seedSelection(String campusId) {
  SharedPreferences.setMockInitialValues({
    ProfileStore.storageKey: _seededProfile,
    CampusSelectionStore.storageKey: jsonEncode(
      CampusSelection(
        campusId: campusId,
        confirmedAt: DateTime.utc(2026, 12, 17, 8),
      ).toJson(),
    ),
  });
}

Future<void> _pumpApp(
  WidgetTester tester,
  CampusSelectionController controller,
  LocationService service,
) async {
  await tester.pumpWidget(
    CampusRunApp(
      key: UniqueKey(),
      campusController: controller,
      locationService: service,
      tileProvider: _FakeTileProvider(),
    ),
  );
  await tester.pumpAndSettle();
}

final String _seededProfile = ProfileStore.encode(
  const UserProfile(username: '测试跑友'),
);

void main() {
  setUpAll(() {
    _dataset = CampusDataset.decode(
      File('assets/data/campuses.json').readAsStringSync(),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({
      ProfileStore.storageKey: _seededProfile,
    });
  });

  testWidgets('候选 → 确认 sheet → 校区主页；重启后仍记住且不自动定位 / 不弹窗', (tester) async {
    final fake = _FakeLocationService([_fixAt(_gafaCenter)]);
    final c1 = _newController();
    addTearDown(c1.dispose);
    await _pumpApp(tester, c1, fake);

    await tester.tap(find.text('获取定位'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('candidate-gafa-dxc')));
    await tester.pumpAndSettle();

    // 确认 sheet：校区名 + 距离 + 精度 + 主按钮。
    expect(find.text('在此校区约跑'), findsOneWidget);
    expect(find.text('距你约 0 m（定位精度 ±12 m）'), findsOneWidget);

    // 只点遮罩 / 不点主按钮不会落盘。
    await tester.tapAt(const Offset(200, 100));
    await tester.pumpAndSettle();
    expect(find.text('在此校区约跑'), findsNothing);
    expect(c1.selection, isNull);

    await tester.tap(find.byKey(const ValueKey('candidate-gafa-dxc')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('在此校区约跑'));
    await tester.pumpAndSettle();

    expect(c1.selectedCampus?.id, 'gafa-dxc');
    expect(find.text('切换校区'), findsOneWidget);
    expect(find.text('广州美术学院 · 大学城校区'), findsOneWidget);
    expect(find.text('在此校区约跑'), findsNothing);

    // 模拟重启：新建 controller，从同一份本地存储读回。
    final c2 = _newController();
    addTearDown(c2.dispose);
    await _pumpApp(tester, c2, fake);

    expect(c2.selectedCampus?.id, 'gafa-dxc');
    expect(find.text('切换校区'), findsOneWidget);
    expect(find.text('广州美术学院 · 大学城校区'), findsOneWidget);
    expect(find.text('在此校区约跑'), findsNothing);
    expect(find.text('还没有定位'), findsNothing);
    // 重启不会自动定位 / 弹确认 sheet。
    expect(fake.fixCalls, 1);
  });

  testWidgets('切换校区：已确认校区置顶并打 ✓，不自动弹窗；改选后主页与设置同步', (tester) async {
    _seedSelection('gzdx-dxc');
    final fake = _FakeLocationService([_fixAt(_gafaCenter)]);
    final controller = _newController();
    addTearDown(controller.dispose);
    await _pumpApp(tester, controller, fake);

    // 开机直接是校区主页。
    expect(find.text('广州大学 · 大学城校区'), findsOneWidget);
    expect(find.text('切换校区'), findsOneWidget);

    await tester.tap(find.text('切换校区'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('获取定位'));
    await tester.pumpAndSettle();

    // 在广美定位：广大不是最近的，但作为已确认校区被界面置顶并打 ✓。
    final gzdxRow = find.byKey(const ValueKey('candidate-gzdx-dxc'));
    final gafaRow = find.byKey(const ValueKey('candidate-gafa-dxc'));
    expect(gzdxRow, findsOneWidget);
    expect(gafaRow, findsOneWidget);
    expect(
      tester.getTopLeft(gzdxRow).dy,
      lessThan(tester.getTopLeft(gafaRow).dy),
    );
    expect(
      find.descendant(
        of: gzdxRow,
        matching: find.byIcon(CupertinoIcons.checkmark),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: gafaRow,
        matching: find.byIcon(CupertinoIcons.checkmark),
      ),
      findsNothing,
    );

    // 新定位只更新候选，不自动改选、不弹 sheet。
    expect(controller.selectedCampus?.id, 'gzdx-dxc');
    expect(find.text('在此校区约跑'), findsNothing);

    // 改选广美。
    await tester.tap(gafaRow);
    await tester.pumpAndSettle();
    expect(find.text('在此校区约跑'), findsOneWidget);
    await tester.tap(find.text('在此校区约跑'));
    await tester.pumpAndSettle();

    expect(controller.selectedCampus?.id, 'gafa-dxc');
    expect(find.text('切换校区'), findsOneWidget);
    expect(find.text('广州美术学院 · 大学城校区'), findsOneWidget);
    expect(find.text('在此校区约跑'), findsNothing);

    // 设置 tab 同步显示新校区。
    await tester.tap(find.byKey(const ValueKey('tab-settings')).first);
    await tester.pumpAndSettle();
    expect(find.text('已确认校区'), findsOneWidget);
    expect(find.text('广州美术学院 · 大学城校区'), findsWidgets);
    expect(find.text('未设置'), findsNothing);
  });

  testWidgets('都不是？搜索校区：搜到并改选，重启仍记住', (tester) async {
    final fake = _FakeLocationService([_fixAt(_gafaCenter)]);
    final c1 = _newController();
    addTearDown(c1.dispose);
    await _pumpApp(tester, c1, fake);

    await tester.tap(find.text('获取定位'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('都不是？搜索校区 →'));
    await tester.pumpAndSettle();

    expect(find.text('搜索校区'), findsOneWidget);
    await tester.enterText(find.byType(CupertinoSearchTextField), '华南师范');
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('search-result-scnu-dxc')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('search-result-gzdx-dxc')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('search-result-scnu-dxc')));
    await tester.pumpAndSettle();
    expect(find.text('在此校区约跑'), findsOneWidget);
    expect(find.textContaining('（定位精度 ±12 m）'), findsOneWidget);

    await tester.tap(find.text('在此校区约跑'));
    await tester.pumpAndSettle();

    expect(c1.selectedCampus?.id, 'scnu-dxc');
    expect(find.text('切换校区'), findsOneWidget);
    expect(find.text('华南师范大学 · 大学城校区'), findsOneWidget);

    final c2 = _newController();
    addTearDown(c2.dispose);
    await _pumpApp(tester, c2, fake);
    expect(c2.selectedCampus?.id, 'scnu-dxc');
    expect(find.text('华南师范大学 · 大学城校区'), findsOneWidget);
  });

  testWidgets('搜索无结果时提示没有找到这个校区', (tester) async {
    final controller = _newController();
    addTearDown(controller.dispose);
    await controller.ensureLoaded();

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: CampusSearchPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(CupertinoSearchTextField), '不存在的学校');
    await tester.pumpAndSettle();
    expect(find.text('没有找到这个校区'), findsOneWidget);

    await tester.enterText(find.byType(CupertinoSearchTextField), '华南师范');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('search-result-scnu-dxc')),
      findsOneWidget,
    );
    expect(find.text('没有找到这个校区'), findsNothing);
  });

  testWidgets('搜索页城市筛选：点深圳只看深圳校区，叠加关键词继续收窄', (tester) async {
    final controller = _newController();
    addTearDown(controller.dispose);
    await controller.ensureLoaded();

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: CampusSearchPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('city-filter-all')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('city-filter-深圳市')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('search-result-szu-yuehai')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('search-result-gzdx-dxc')), findsNothing);

    await tester.enterText(find.byType(CupertinoSearchTextField), '南方科技');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search-result-sustech')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('search-result-szu-yuehai')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('city-filter-all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search-result-sustech')), findsOneWidget);
    expect(find.byKey(const ValueKey('search-result-gzdx-dxc')), findsNothing);
  });

  testWidgets('搜索页省份筛选：切换省份会重置城市并联动城市胶囊', (tester) async {
    final controller = _newController();
    addTearDown(controller.dispose);
    await controller.ensureLoaded();

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: CampusSearchPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('province-filter-all')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('province-filter-广西壮族自治区')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('city-filter-南宁市')), findsOneWidget);
    expect(find.byKey(const ValueKey('city-filter-桂林市')), findsOneWidget);
    expect(find.byKey(const ValueKey('city-filter-广州市')), findsNothing);
    expect(
      find.byKey(const ValueKey('search-result-gxu-main')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('search-result-gzdx-dxc')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('city-filter-桂林市')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('search-result-gxnu-yanshan')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('search-result-guet-huajiang')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('search-result-gxu-main')), findsNothing);

    // 切换到海南：旧的城市筛选应自动清空，只看海南两个校区。
    await tester.tap(find.byKey(const ValueKey('province-filter-海南省')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('search-result-hainu-haidian')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('search-result-hainnu-longkunnan')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('search-result-gxnu-yanshan')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('province-filter-all')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('search-result-gzdx-dxc')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('city-filter-all')), findsOneWidget);
  });

  testWidgets('搜索页有定位时按距离排序、显示距离与结果数量', (tester) async {
    final controller = _newController();
    addTearDown(controller.dispose);
    await controller.ensureLoaded();

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: CampusSearchPage(
          controller: controller,
          lastFix: _fixAt(_gzdxCenter),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('search-result-count')), findsOneWidget);
    expect(find.text('共 191 个校区'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('search-sorted-by-distance')),
      findsOneWidget,
    );
    expect(find.text('已按距离排序'), findsOneWidget);
    expect(find.text('0 m'), findsOneWidget);

    final gzdxTop = tester
        .getTopLeft(find.byKey(const ValueKey('search-result-gzdx-dxc')))
        .dy;
    final gafaTop = tester
        .getTopLeft(find.byKey(const ValueKey('search-result-gafa-dxc')))
        .dy;
    expect(gzdxTop, lessThan(gafaTop));

    await tester.enterText(find.byType(CupertinoSearchTextField), '广州大学');
    await tester.pumpAndSettle();
    expect(find.text('共 1 个校区'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('search-result-gzdx-dxc')),
      findsOneWidget,
    );
  });

  testWidgets('搜索页支持高校简称与简称 + 校区组合搜索', (tester) async {
    final controller = _newController();
    addTearDown(controller.dispose);
    await controller.ensureLoaded();

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: CampusSearchPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(CupertinoSearchTextField), '华农');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('search-result-scau-wushan')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('search-result-gzdx-dxc')), findsNothing);

    await tester.enterText(find.byType(CupertinoSearchTextField), '深大丽湖');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('search-result-szu-lihu')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('search-result-szu-yuehai')),
      findsNothing,
    );
  });

  testWidgets('设置：重置校区后回到未定位状态', (tester) async {
    _seedSelection('gzdx-dxc');
    final fake = _FakeLocationService([_fixAt(_gzdxCenter)]);
    final controller = _newController();
    addTearDown(controller.dispose);
    await _pumpApp(tester, controller, fake);

    expect(find.text('广州大学 · 大学城校区'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tab-settings')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('已确认校区'));
    await tester.pumpAndSettle();

    expect(find.text('切换校区'), findsOneWidget);
    expect(find.text('重置校区'), findsOneWidget);

    await tester.tap(find.text('重置校区'));
    await tester.pumpAndSettle();

    expect(controller.selection, isNull);
    expect(await const CampusSelectionStore().read(), isNull);
    expect(find.text('未设置'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tab-run')).first);
    await tester.pumpAndSettle();
    expect(find.text('还没有定位'), findsOneWidget);
  });

  testWidgets('设置：清除本地数据二次确认，取消不删，确认后删除', (tester) async {
    _seedSelection('gzdx-dxc');
    final fake = _FakeLocationService([_fixAt(_gzdxCenter)]);
    final controller = _newController();
    addTearDown(controller.dispose);
    await _pumpApp(tester, controller, fake);

    await tester.tap(find.byKey(const ValueKey('tab-settings')).first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('清除本地数据'));
    await tester.pumpAndSettle();
    expect(
      find.text('将删除本机保存的校区选择、跑步记录、房间、目标与偏好设置及导出文件，且不可恢复。'),
      findsOneWidget,
    );

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(controller.selection, isNotNull);

    await tester.tap(find.text('清除本地数据'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除'));
    await tester.pumpAndSettle();

    expect(controller.selection, isNull);
    expect(await const CampusSelectionStore().read(), isNull);
    expect(find.text('未设置'), findsOneWidget);
  });
}
