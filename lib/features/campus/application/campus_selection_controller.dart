import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/campus_data_updater.dart';
import '../data/campus_repository.dart';
import '../data/campus_selection_store.dart';
import '../domain/campus.dart';
import '../domain/campus_selection.dart';

/// 当前校区数据来自哪里。
enum CampusDataOrigin { bundled, cache, remote }

/// 一次「检查校区数据更新」的结果（给设置页提示用）。
enum CampusRefreshOutcome { updated, upToDate, failed, unavailable }

/// 校区选择状态：校区数据 + 本机已确认校区。
///
/// 不引状态管理库，一个 [ChangeNotifier] 够用。
class CampusSelectionController extends ChangeNotifier {
  CampusSelectionController({
    this.store = const CampusSelectionStore(),
    this.repository = const CampusRepository(),
    this.updater,
  });

  final CampusSelectionStore store;
  final CampusRepository repository;

  /// 远程更新器；null 时不联网（测试 / 未注入）。
  final CampusDataUpdater? updater;

  CampusSelection? _selection;
  List<Campus> _campuses = const <Campus>[];
  CampusDataOrigin _dataOrigin = CampusDataOrigin.bundled;
  String _dataUpdatedAt = '';
  String? _currentEtag;
  bool _loaded = false;
  bool _isRefreshing = false;
  bool _disposed = false;
  Future<void>? _loading;
  Future<CampusRefreshOutcome>? _refreshFuture;

  CampusSelection? get selection => _selection;
  List<Campus> get campuses => _campuses;
  bool get isLoaded => _loaded;
  CampusDataOrigin get dataOrigin => _dataOrigin;
  String get dataUpdatedAt => _dataUpdatedAt;
  bool get isRefreshing => _isRefreshing;

  /// 已确认且能在当前校区数据里找到的校区；数据里找不到时当未确认处理。
  Campus? get selectedCampus {
    final id = _selection?.campusId;
    if (id == null) return null;
    for (final campus in _campuses) {
      if (campus.id == id) return campus;
    }
    return null;
  }

  /// 幂等：重复调用共用同一次加载。
  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    // 本地选择、内置校区数据、远程缓存互不依赖，三路同时发起以缩短启动等待。
    final selectionFuture = _readSelection();
    final bundledFuture = _readBundled();
    final cachedFuture = updater?.readCache();
    final selection = await selectionFuture;
    final bundled = await bundledFuture;
    final cached = cachedFuture == null ? null : await cachedFuture;
    // 只有缓存版本严格晚于内置数据才优先用缓存：同一天的多个数据批次
    // （updated_at 只精确到日期）升级后应先用随包带来的最新数据，
    // 后台再带缓存 ETag 检查远程，避免旧缓存把新内置校区挡掉。
    final useCached =
        cached != null &&
        (bundled == null ||
            cached.dataset.updatedAt.compareTo(bundled.updatedAt) > 0);

    _selection = selection;
    if (useCached) {
      _campuses = cached.dataset.campuses;
      _dataUpdatedAt = cached.dataset.updatedAt;
      _dataOrigin = CampusDataOrigin.cache;
    } else {
      _campuses = bundled?.campuses ?? const <Campus>[];
      _dataUpdatedAt = bundled?.updatedAt ?? '';
      _dataOrigin = CampusDataOrigin.bundled;
    }
    _currentEtag = cached?.etag;
    _loaded = true;
    _notify();

    // 启动时后台静默检查更新；失败不影响当前数据。
    if (updater != null) unawaited(refreshCampusData());
  }

  Future<CampusSelection?> _readSelection() async {
    try {
      return await store.read();
    } catch (_) {
      return null;
    }
  }

  Future<CampusDataset?> _readBundled() async {
    try {
      return await repository.loadBundled();
    } catch (_) {
      return null;
    }
  }

  /// 手动 / 启动时检查远程校区数据更新（并发调用共用同一次请求）。
  Future<CampusRefreshOutcome> refreshCampusData() async {
    if (updater == null) return CampusRefreshOutcome.unavailable;
    final running = _refreshFuture;
    if (running != null) return running;
    final future = _refreshCampusData();
    _refreshFuture = future;
    try {
      return await future;
    } finally {
      if (identical(_refreshFuture, future)) _refreshFuture = null;
    }
  }

  Future<CampusRefreshOutcome> _refreshCampusData() async {
    if (!_loaded) await ensureLoaded();
    return _refreshRemote();
  }

  Future<CampusRefreshOutcome> _refreshRemote() async {
    final updater = this.updater;
    if (updater == null) return CampusRefreshOutcome.unavailable;
    _isRefreshing = true;
    _notify();
    try {
      final result = await updater.refresh(
        knownEtag: _currentEtag,
        minimumUpdatedAt: _dataUpdatedAt,
      );
      switch (result) {
        case CampusRemoteNotModified():
          return CampusRefreshOutcome.upToDate;
        case CampusRemoteUpdated(:final dataset, :final etag):
          _campuses = dataset.campuses;
          _dataUpdatedAt = dataset.updatedAt;
          _dataOrigin = CampusDataOrigin.remote;
          _currentEtag = etag;
          _notify();
          return CampusRefreshOutcome.updated;
        case CampusRemoteFailed():
          return CampusRefreshOutcome.failed;
      }
    } catch (_) {
      return CampusRefreshOutcome.failed;
    } finally {
      _isRefreshing = false;
      _notify();
    }
  }

  /// 用户点按确认（或改选）后才调用：写内存 + 写本地。
  Future<void> confirm(Campus campus) async {
    final selection = CampusSelection(
      campusId: campus.id,
      confirmedAt: DateTime.now(),
      manual: true,
    );
    _selection = selection;
    _notify();
    await store.save(selection);
  }

  /// 重置校区（只清已确认校区，不删其它本地数据）。
  Future<void> reset() async {
    _selection = null;
    _notify();
    await store.clear();
  }

  /// 设置页「清除本地数据」：清已确认校区、远程校区缓存并回到内置校区数据；
  /// 跑步记录由 RunListController.clearAll 一起清。
  Future<void> clearLocalData() async {
    await reset();
    final updater = this.updater;
    if (updater == null) return;
    await updater.clearCache();
    try {
      final bundled = await repository.loadBundled();
      _campuses = bundled.campuses;
      _dataUpdatedAt = bundled.updatedAt;
      _dataOrigin = CampusDataOrigin.bundled;
      _currentEtag = null;
      _notify();
    } catch (_) {
      // 内置数据不可用时保持当前校区列表，不阻塞清除流程。
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
