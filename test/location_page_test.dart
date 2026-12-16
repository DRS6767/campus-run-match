import 'dart:io';

import 'package:campus_run_match/core/geo/geo_utils.dart';
import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/application/campus_selection_controller.dart';
import 'package:campus_run_match/features/campus/data/campus_repository.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/campus/domain/location_fix.dart';
import 'package:campus_run_match/features/campus/presentation/location_page.dart';
import 'package:campus_run_match/features/location/data/location_service.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 直接同步读内置 JSON，避免 widget 测试的 FakeAsync 卡在资产通道上。
class _FakeCampusRepository extends CampusRepository {
  const _FakeCampusRepository(this.dataset);

  final CampusDataset dataset;

  @override
  Future<CampusDataset> loadBundled() async => dataset;
}

class _FakeLocationService implements LocationService {
  _FakeLocationService(this.responses);

  /// 依次返回的结果：LocationFix 或 LocationException；用完后重复最后一个。
  final List<Object> responses;

  int fixCalls = 0;
  int appSettingsCalls = 0;
  int locationSettingsCalls = 0;

  @override
  Future<LocationFix> getCurrentFix() async {
    final index = fixCalls < responses.length
        ? fixCalls
        : responses.length - 1;
    fixCalls++;
    final response = responses[index];
    if (response is LocationException) throw response;
    return response as LocationFix;
  }

  @override
  Future<bool> openAppSettings() async {
    appSettingsCalls++;
    return true;
  }

  @override
  Future<bool> openLocationSettings() async {
    locationSettingsCalls++;
    return true;
  }

  @override
  Stream<LocationFix> watchForeground() => const Stream<LocationFix>.empty();
}

/// 广州美术学院大学城校区中心（与 assets/data/campuses.json 一致）。
const _gafaCenter = Coordinate(23.041452, 113.377235);

LocationFix _gafaFix({double accuracyM = 12}) => LocationFix(
  coordinate: _gafaCenter,
  accuracyM: accuracyM,
  source: LocationSource.gps,
  at: DateTime.utc(2026, 12, 17, 8),
);

CampusDataset _loadDataset() =>
    CampusDataset.decode(File('assets/data/campuses.json').readAsStringSync());

Future<CampusSelectionController> _pumpPage(
  WidgetTester tester,
  LocationService service, {
  CampusSelectionController? controller,
}) async {
  SharedPreferences.setMockInitialValues({});
  final ctrl =
      controller ??
      CampusSelectionController(
        repository: _FakeCampusRepository(_loadDataset()),
      );
  await tester.pumpWidget(
    CupertinoApp(
      theme: AppTheme.light(),
      home: LocationPage(controller: ctrl, locationService: service),
    ),
  );
  await tester.pumpAndSettle();
  return ctrl;
}

void main() {
  testWidgets('初始是未定位空状态，不主动请求定位', (tester) async {
    final fake = _FakeLocationService([_gafaFix()]);
    await _pumpPage(tester, fake);

    expect(find.text('约跑'), findsOneWidget);
    expect(find.text('还没有定位'), findsOneWidget);
    expect(find.text('仅用于给出附近校区候选，仅本机使用'), findsOneWidget);
    expect(find.text('获取定位'), findsOneWidget);
    expect(find.textContaining('°N'), findsNothing);
    expect(fake.fixCalls, 0);
  });

  testWidgets('点获取定位：显示经纬度、±精度和校区候选', (tester) async {
    final fake = _FakeLocationService([_gafaFix()]);
    await _pumpPage(tester, fake);

    await tester.tap(find.text('获取定位'));
    await tester.pumpAndSettle();

    expect(fake.fixCalls, 1);
    expect(find.text('纬度 23.041452°N'), findsOneWidget);
    expect(find.text('经度 113.377235°E'), findsOneWidget);
    expect(find.text('±12 m'), findsOneWidget);
    expect(find.text('重新定位'), findsOneWidget);
    expect(find.text('附近校区'), findsOneWidget);

    // 广美中心：4 个校区都在 1000 m 候选内，按 matcher 顺序展示。
    expect(find.textContaining('距边界'), findsNWidgets(4));
    expect(find.text('广州美术学院 · 大学城校区'), findsOneWidget);
    expect(find.text('广东工业大学 · 大学城校区'), findsOneWidget);
    expect(find.text('广州大学 · 大学城校区'), findsOneWidget);
    expect(find.text('华南师范大学 · 大学城校区'), findsOneWidget);
    expect(find.text('距边界 0 m'), findsOneWidget);
    expect(find.text('都不是？搜索校区 →'), findsOneWidget);
    // 高精度时不出现低精度提示。
    expect(find.textContaining('定位精度较低'), findsNothing);
  });

  testWidgets('精度 > 100 m 时列表上方提示定位精度较低', (tester) async {
    final fake = _FakeLocationService([_gafaFix(accuracyM: 180)]);
    await _pumpPage(tester, fake);

    await tester.tap(find.text('获取定位'));
    await tester.pumpAndSettle();

    expect(find.text('±180 m'), findsOneWidget);
    expect(find.text('定位精度较低 ±180 m'), findsOneWidget);
  });

  testWidgets('权限被拒：显示未开启定位权限，去设置能调起 App 设置', (tester) async {
    final fake = _FakeLocationService([
      const LocationException(LocationFailureKind.permissionDenied),
    ]);
    await _pumpPage(tester, fake);

    await tester.tap(find.text('获取定位'));
    await tester.pumpAndSettle();

    expect(find.text('未开启定位权限'), findsOneWidget);
    expect(find.text('去设置'), findsOneWidget);
    expect(find.textContaining('°N'), findsNothing);

    await tester.tap(find.text('去设置'));
    await tester.pump();
    expect(fake.appSettingsCalls, 1);
  });

  testWidgets('系统定位关闭：显示定位服务已关闭，打开设置能调起系统定位设置', (tester) async {
    final fake = _FakeLocationService([
      const LocationException(LocationFailureKind.serviceDisabled),
    ]);
    await _pumpPage(tester, fake);

    await tester.tap(find.text('获取定位'));
    await tester.pumpAndSettle();

    expect(find.text('定位服务已关闭'), findsOneWidget);
    expect(find.text('打开设置'), findsOneWidget);

    await tester.tap(find.text('打开设置'));
    await tester.pump();
    expect(fake.locationSettingsCalls, 1);
  });

  testWidgets('定位超时：显示定位失败，重试后可成功显示读数', (tester) async {
    final fake = _FakeLocationService([
      const LocationException(LocationFailureKind.timeout),
      _gafaFix(),
    ]);
    await _pumpPage(tester, fake);

    await tester.tap(find.text('获取定位'));
    await tester.pumpAndSettle();

    expect(find.text('定位失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('搜索校区'), findsOneWidget);

    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();

    expect(fake.fixCalls, 2);
    expect(find.text('纬度 23.041452°N'), findsOneWidget);
    expect(find.text('±12 m'), findsOneWidget);
  });

  testWidgets('定位失败空状态的搜索校区入口进入搜索页', (tester) async {
    final fake = _FakeLocationService([
      const LocationException(LocationFailureKind.unknown),
    ]);
    await _pumpPage(tester, fake);

    await tester.tap(find.text('获取定位'));
    await tester.pumpAndSettle();
    expect(find.text('定位失败'), findsOneWidget);

    await tester.tap(find.text('搜索校区'));
    await tester.pumpAndSettle();

    expect(find.text('搜索校区'), findsOneWidget);
    expect(find.text('广州美术学院 · 大学城校区'), findsOneWidget);
  });
}