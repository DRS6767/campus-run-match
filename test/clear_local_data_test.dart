import 'dart:convert';
import 'dart:io';

import 'package:campus_run_match/app.dart';
import 'package:campus_run_match/core/theme/appearance_controller.dart';
import 'package:campus_run_match/features/campus/application/campus_selection_controller.dart';
import 'package:campus_run_match/features/campus/data/campus_data_cache.dart';
import 'package:campus_run_match/features/campus/data/campus_data_updater.dart';
import 'package:campus_run_match/features/campus/data/campus_remote_fetcher.dart';
import 'package:campus_run_match/features/campus/data/campus_repository.dart';
import 'package:campus_run_match/features/campus/data/campus_selection_store.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/campus/domain/campus_selection.dart';
import 'package:campus_run_match/features/run/application/run_list_controller.dart';
import 'package:campus_run_match/features/run/data/run_goal_store.dart';
import 'package:campus_run_match/features/run/data/run_repository.dart';
import 'package:campus_run_match/features/run/data/weekly_goal_store.dart';
import 'package:campus_run_match/features/settings/data/local_files_cleaner.dart';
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

class _NotModifiedFetcher implements CampusRemoteFetcher {
  @override
  Future<CampusFetchResult> fetch({String? etag}) async =>
      const CampusFetchNotModified();
}

class _EmptyRunRepository extends RunRepository {
  @override
  Future<void> clear() async {}
}

late String _bundledRaw;
late CampusDataset _bundledDataset;

const String _clearDialogText = '将删除本机保存的校区选择、跑步记录、房间、目标与偏好设置及导出文件，且不可恢复。';


final String _seededProfile = ProfileStore.encode(const UserProfile(username: '测试跑友'));

void main() {
  setUpAll(() {
    _bundledRaw = File('assets/data/campuses.json').readAsStringSync();
    _bundledDataset = CampusDataset.decode(_bundledRaw);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({ProfileStore.storageKey: _seededProfile});
  });

  test('LocalFilesCleaner 只删 exports 目录，保留其它文件；目录不存在不报错', () async {
    final root = await Directory.systemTemp.createTemp('campus_clear_');
    addTearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });
    final exports = Directory('${root.path}${Platform.pathSeparator}exports');
    await exports.create(recursive: true);
    await File('${exports.path}${Platform.pathSeparator}run_1.gpx')
        .writeAsString('<gpx/>');
    final runs = Directory('${root.path}${Platform.pathSeparator}runs');
    await runs.create(recursive: true);
    final run = File('${runs.path}${Platform.pathSeparator}keep.json');
    await run.writeAsString('{}');

    final cleaner = LocalFilesCleaner(directoryProvider: () async => root);
    await cleaner.clearExports();
    expect(await exports.exists(), isFalse);
    expect(await run.exists(), isTrue);

    // 再清一次（目录已不存在）不抛错。
    await cleaner.clearExports();
  });

  testWidgets('设置清除本地数据：目标、外观偏好与校区缓存一起清掉并恢复默认', (tester) async {
    final map = jsonDecode(_bundledRaw) as Map<String, dynamic>;
    map['updated_at'] = '2099-01-01';
    final cachedBody = jsonEncode(map);
    await const CampusDataCache().write(body: cachedBody, etag: '"v1"');
    final campus = _bundledDataset.campuses.first;
    await const CampusSelectionStore().save(
      CampusSelection(
        campusId: campus.id,
        confirmedAt: DateTime.utc(2026, 12, 17, 8),
        manual: true,
      ),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(runGoalCacheKey, 5);
    await prefs.setInt(runPaceGoalCacheKey, 330);
    await prefs.setDouble(weeklyGoalCacheKey, 20);
    await prefs.setString(AppearanceStore.storageKey, 'dark');

    final campusController = CampusSelectionController(
      repository: _FakeCampusRepository(_bundledDataset),
      updater: CampusDataUpdater(fetcher: _NotModifiedFetcher()),
    );
    addTearDown(campusController.dispose);
    await campusController.ensureLoaded();
    expect(campusController.selectedCampus?.id, campus.id);
    expect(campusController.dataOrigin, CampusDataOrigin.cache);

    final appearance = AppearanceController();
    addTearDown(appearance.dispose);
    await appearance.ensureLoaded();
    expect(appearance.mode, AppAppearance.dark);

    final runController = RunListController(repository: _EmptyRunRepository());
    addTearDown(runController.dispose);

    await tester.pumpWidget(
      CampusRunApp(
        campusController: campusController,
        appearanceController: appearance,
        runController: runController,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('tab-settings')).first);
    await tester.pumpAndSettle();
    expect(find.text('深色'), findsOneWidget);

    await tester.tap(find.text('清除本地数据'));
    await tester.pumpAndSettle();
    expect(find.text(_clearDialogText), findsOneWidget);
    await tester.tap(find.text('清除'));
    await tester.pumpAndSettle();

    expect(campusController.selectedCampus, isNull);
    expect(campusController.dataOrigin, CampusDataOrigin.bundled);
    expect(campusController.dataUpdatedAt, _bundledDataset.updatedAt);
    expect(appearance.mode, AppAppearance.system);
    expect(prefs.getDouble(runGoalCacheKey), isNull);
    expect(prefs.getInt(runPaceGoalCacheKey), isNull);
    expect(prefs.getDouble(weeklyGoalCacheKey), isNull);
    expect(prefs.getString(AppearanceStore.storageKey), isNull);
    expect(prefs.getString(CampusDataCache.bodyKey), isNull);
    expect(prefs.getString(CampusDataCache.etagKey), isNull);
    expect(find.text('跟随系统'), findsOneWidget);
    expect(find.textContaining('内置'), findsOneWidget);
  });
}
