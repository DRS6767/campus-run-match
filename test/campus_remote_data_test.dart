import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/application/campus_selection_controller.dart';
import 'package:campus_run_match/features/campus/data/campus_data_cache.dart';
import 'package:campus_run_match/features/campus/data/campus_data_updater.dart';
import 'package:campus_run_match/features/campus/data/campus_remote_fetcher.dart';
import 'package:campus_run_match/features/campus/data/campus_repository.dart';
import 'package:campus_run_match/features/campus/data/campus_selection_store.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/campus/domain/campus_selection.dart';
import 'package:campus_run_match/features/settings/presentation/settings_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeCampusRepository extends CampusRepository {
  const _FakeCampusRepository(this.dataset);

  final CampusDataset dataset;

  @override
  Future<CampusDataset> loadBundled() async => dataset;
}

class _GatedCampusRepository extends CampusRepository {
  _GatedCampusRepository(this.onLoad);

  final Future<CampusDataset> Function() onLoad;

  @override
  Future<CampusDataset> loadBundled() => onLoad();
}

class _GatedCampusSelectionStore extends CampusSelectionStore {
  _GatedCampusSelectionStore(this.onRead);

  final Future<CampusSelection?> Function() onRead;

  @override
  Future<CampusSelection?> read() => onRead();
}

class _GatedCampusDataCache extends CampusDataCache {
  _GatedCampusDataCache(this.onRead);

  final Future<CachedCampusData?> Function() onRead;

  @override
  Future<CachedCampusData?> read() => onRead();
}

class _FakeRemoteFetcher implements CampusRemoteFetcher {
  _FakeRemoteFetcher(this.handler);

  final Future<CampusFetchResult> Function(String? etag, int call) handler;
  final List<String?> etags = <String?>[];

  @override
  Future<CampusFetchResult> fetch({String? etag}) {
    etags.add(etag);
    return handler(etag, etags.length);
  }
}

late String _bundledRaw;
late CampusDataset _bundledDataset;

String _remoteRaw({String updatedAt = '2026-12-20', String school = '远程测试大学'}) {
  final map = jsonDecode(_bundledRaw) as Map<String, dynamic>;
  map['updated_at'] = updatedAt;
  final campuses = map['campuses'] as List<dynamic>;
  final first = campuses.first as Map<String, dynamic>;
  first['school'] = school;
  return jsonEncode(map);
}

Future<void> _waitForRefresh(CampusSelectionController controller) async {
  for (var i = 0; i < 100 && controller.isRefreshing; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// flutter_test 会拦截默认 HttpClient（一律返回 400），本地 HTTP 测试用真实实现。
class _RealHttpOverrides extends HttpOverrides {}

void main() {
  setUpAll(() {
    _bundledRaw = File('assets/data/campuses.json').readAsStringSync();
    _bundledDataset = CampusDataset.decode(_bundledRaw);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('HttpCampusRemoteFetcher：带 UA 发 GET，ETag 条件请求返回 304，非 200 抛错', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <Map<String, String?>>[];
    server.listen((request) async {
      final ifNoneMatch = request.headers.value(HttpHeaders.ifNoneMatchHeader);
      requests.add({
        'ua': request.headers.value(HttpHeaders.userAgentHeader),
        'ifNoneMatch': ifNoneMatch,
        'path': request.uri.path,
      });
      if (request.uri.path == '/error') {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
        return;
      }
      if (ifNoneMatch == '"v1"') {
        request.response.statusCode = HttpStatus.notModified;
        await request.response.close();
        return;
      }
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.set(HttpHeaders.etagHeader, '"v1"');
      request.response.write('{"ok":true}');
      await request.response.close();
    });

    final base = 'http://${server.address.host}:${server.port}';
    await HttpOverrides.runWithHttpOverrides(() async {
      final fetcher = HttpCampusRemoteFetcher(
        url: '$base/campuses.json',
        timeout: const Duration(seconds: 2),
        userAgent: 'test-agent',
      );

      final first = await fetcher.fetch();
      expect(first, isA<CampusFetchUpdated>());
      final updated = first as CampusFetchUpdated;
      expect(updated.body, '{"ok":true}');
      expect(updated.etag, '"v1"');

      final second = await fetcher.fetch(etag: '"v1"');
      expect(second, isA<CampusFetchNotModified>());
      expect(requests, hasLength(2));
      expect(requests[0]['ua'], 'test-agent');
      expect(requests[0]['path'], '/campuses.json');
      expect(requests[0]['ifNoneMatch'], isNull);
      expect(requests[1]['ifNoneMatch'], '"v1"');

      final failing = HttpCampusRemoteFetcher(
        url: '$base/error',
        timeout: const Duration(seconds: 2),
      );
      await expectLater(failing.fetch(), throwsA(isA<HttpException>()));
    }, _RealHttpOverrides());
  });

  test('启动优先用较新的本地缓存，并拿缓存的 ETag 发条件请求', () async {
    final remote = _remoteRaw();
    SharedPreferences.setMockInitialValues({
      CampusDataCache.bodyKey: remote,
      CampusDataCache.etagKey: '"cached"',
    });
    final fetcher = _FakeRemoteFetcher(
      (etag, call) async => const CampusFetchNotModified(),
    );
    final controller = CampusSelectionController(
      repository: _FakeCampusRepository(_bundledDataset),
      updater: CampusDataUpdater(fetcher: fetcher),
    );
    addTearDown(controller.dispose);

    await controller.ensureLoaded();
    await _waitForRefresh(controller);

    expect(controller.dataOrigin, CampusDataOrigin.cache);
    expect(controller.dataUpdatedAt, '2026-12-20');
    expect(controller.campuses.first.school, '远程测试大学');
    expect(fetcher.etags, ['"cached"']);

    final outcome = await controller.refreshCampusData();
    expect(outcome, CampusRefreshOutcome.upToDate);
    expect(fetcher.etags, ['"cached"', '"cached"']);
  });

  test('同日期旧缓存不覆盖内置新数据，仍带缓存 ETag 检查远程', () async {
    final stale = _remoteRaw(updatedAt: '2026-12-18');
    SharedPreferences.setMockInitialValues({
      CampusDataCache.bodyKey: stale,
      CampusDataCache.etagKey: '"stale"',
    });
    final fetcher = _FakeRemoteFetcher(
      (etag, call) async => const CampusFetchNotModified(),
    );
    final controller = CampusSelectionController(
      repository: _FakeCampusRepository(_bundledDataset),
      updater: CampusDataUpdater(fetcher: fetcher),
    );
    addTearDown(controller.dispose);

    await controller.ensureLoaded();
    await _waitForRefresh(controller);

    expect(controller.dataOrigin, CampusDataOrigin.bundled);
    expect(controller.dataUpdatedAt, '2026-12-18');
    expect(
      controller.campuses.first.school,
      _bundledDataset.campuses.first.school,
    );
    expect(controller.campuses, hasLength(_bundledDataset.campuses.length));
    expect(fetcher.etags, ['"stale"']);
  });

  test('远程旧版本 200 不降级本机新数据，也不污染缓存', () async {
    final staleRemote = _remoteRaw(updatedAt: '2026-12-17', school: '旧远程大学');
    final fetcher = _FakeRemoteFetcher(
      (etag, call) async =>
          CampusFetchUpdated(body: staleRemote, etag: '"old"'),
    );
    final controller = CampusSelectionController(
      repository: _FakeCampusRepository(_bundledDataset),
      updater: CampusDataUpdater(fetcher: fetcher),
    );
    addTearDown(controller.dispose);

    await controller.ensureLoaded();
    await _waitForRefresh(controller);

    expect(controller.dataOrigin, CampusDataOrigin.bundled);
    expect(controller.dataUpdatedAt, '2026-12-18');
    expect(
      controller.campuses.first.school,
      _bundledDataset.campuses.first.school,
    );
    expect(controller.campuses, hasLength(_bundledDataset.campuses.length));
    final cached = await const CampusDataCache().read();
    expect(cached, isNull);
    expect(await controller.refreshCampusData(), CampusRefreshOutcome.upToDate);
  });

  test('远程 200：校验通过后应用并写缓存；下次带新 ETag 收到 304', () async {
    final remote = _remoteRaw();
    final fetcher = _FakeRemoteFetcher((etag, call) async {
      if (etag == null) {
        return CampusFetchUpdated(body: remote, etag: '"v2"');
      }
      if (etag == '"v2"') return const CampusFetchNotModified();
      throw StateError('unexpected etag: $etag');
    });
    final controller = CampusSelectionController(
      repository: _FakeCampusRepository(_bundledDataset),
      updater: CampusDataUpdater(fetcher: fetcher),
    );
    addTearDown(controller.dispose);

    await controller.ensureLoaded();
    await _waitForRefresh(controller);

    expect(controller.dataOrigin, CampusDataOrigin.remote);
    expect(controller.dataUpdatedAt, '2026-12-20');
    expect(controller.campuses.first.school, '远程测试大学');
    expect(controller.isRefreshing, isFalse);
    expect(fetcher.etags, [null]);

    final cached = await const CampusDataCache().read();
    expect(cached, isNotNull);
    expect(cached!.etag, '"v2"');
    expect(cached.dataset.campuses.first.school, '远程测试大学');

    final outcome = await controller.refreshCampusData();
    expect(outcome, CampusRefreshOutcome.upToDate);
    expect(fetcher.etags, [null, '"v2"']);
  });

  test('网络失败静默回退内置数据；非法远程 JSON 不污染缓存', () async {
    final failingFetcher = _FakeRemoteFetcher(
      (etag, call) async => throw const SocketException('offline'),
    );
    final offline = CampusSelectionController(
      repository: _FakeCampusRepository(_bundledDataset),
      updater: CampusDataUpdater(fetcher: failingFetcher),
    );
    addTearDown(offline.dispose);

    await offline.ensureLoaded();
    await _waitForRefresh(offline);
    expect(offline.dataOrigin, CampusDataOrigin.bundled);
    expect(offline.campuses, hasLength(_bundledDataset.campuses.length));
    expect(
      offline.campuses.first.school,
      _bundledDataset.campuses.first.school,
    );
    expect(await offline.refreshCampusData(), CampusRefreshOutcome.failed);

    final badFetcher = _FakeRemoteFetcher(
      (etag, call) async =>
          const CampusFetchUpdated(body: '{not json', etag: '"bad"'),
    );
    final bad = CampusSelectionController(
      repository: _FakeCampusRepository(_bundledDataset),
      updater: CampusDataUpdater(fetcher: badFetcher),
    );
    addTearDown(bad.dispose);

    await bad.ensureLoaded();
    await _waitForRefresh(bad);
    expect(bad.dataOrigin, CampusDataOrigin.bundled);
    expect(bad.campuses.first.school, _bundledDataset.campuses.first.school);
    expect(await bad.refreshCampusData(), CampusRefreshOutcome.failed);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(CampusDataCache.bodyKey), isNull);
    expect(prefs.getString(CampusDataCache.etagKey), isNull);
  });

  test('启动并行读取本地选择、内置校区与远程缓存', () async {
    final selectionGate = Completer<CampusSelection?>();
    final bundledGate = Completer<CampusDataset>();
    final cacheGate = Completer<CachedCampusData?>();
    var selectionStarted = false;
    var bundledStarted = false;
    var cacheStarted = false;
    final controller = CampusSelectionController(
      store: _GatedCampusSelectionStore(() {
        selectionStarted = true;
        return selectionGate.future;
      }),
      repository: _GatedCampusRepository(() {
        bundledStarted = true;
        return bundledGate.future;
      }),
      updater: CampusDataUpdater(
        fetcher: _FakeRemoteFetcher(
          (etag, call) async => const CampusFetchNotModified(),
        ),
        cache: _GatedCampusDataCache(() {
          cacheStarted = true;
          return cacheGate.future;
        }),
      ),
    );
    addTearDown(controller.dispose);

    final loading = controller.ensureLoaded();
    await Future<void>.delayed(Duration.zero);
    expect(selectionStarted, isTrue);
    expect(bundledStarted, isTrue);
    expect(cacheStarted, isTrue);

    cacheGate.complete(null);
    bundledGate.complete(_bundledDataset);
    selectionGate.complete(null);
    await loading;
    await _waitForRefresh(controller);

    expect(controller.isLoaded, isTrue);
    expect(controller.selectedCampus, isNull);
    expect(controller.campuses, hasLength(_bundledDataset.campuses.length));
    expect(controller.dataOrigin, CampusDataOrigin.bundled);
  });

  testWidgets('设置页显示校区数据版本，手动检查可更新 / 失败提示', (tester) async {
    final remote = _remoteRaw();
    final fetcher = _FakeRemoteFetcher((etag, call) async {
      if (call == 1) return const CampusFetchNotModified();
      if (call == 2) return CampusFetchUpdated(body: remote, etag: '"v2"');
      throw const SocketException('offline');
    });
    final controller = CampusSelectionController(
      repository: _FakeCampusRepository(_bundledDataset),
      updater: CampusDataUpdater(fetcher: fetcher),
    );
    addTearDown(controller.dispose);
    await controller.ensureLoaded();
    for (var i = 0; i < 20 && controller.isRefreshing; i++) {
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(controller.isRefreshing, isFalse);

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: SettingsPage(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('校区数据'), findsOneWidget);
    expect(find.text('内置 · 2026-12-18'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('campus-data-row')));
    await tester.pumpAndSettle();
    expect(find.text('校区数据已更新'), findsOneWidget);
    expect(find.text('已更新到 2026-12-20 版本。'), findsOneWidget);
    await tester.tap(find.text('好'));
    await tester.pumpAndSettle();
    expect(find.text('已更新 · 2026-12-20'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('campus-data-row')));
    await tester.pumpAndSettle();
    expect(find.text('更新失败'), findsOneWidget);
    expect(find.text('未能获取远程校区数据，继续使用本地数据。'), findsOneWidget);
    await tester.tap(find.text('好'));
    await tester.pumpAndSettle();
    expect(find.text('已更新 · 2026-12-20'), findsOneWidget);
  });
}
