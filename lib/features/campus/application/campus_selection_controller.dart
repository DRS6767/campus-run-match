import 'package:flutter/foundation.dart';

import '../data/campus_repository.dart';
import '../data/campus_selection_store.dart';
import '../domain/campus.dart';
import '../domain/campus_selection.dart';

/// 校区选择状态：校区数据 + 本机已确认校区。
///
/// 不引状态管理库，一个 [ChangeNotifier] 够用。
class CampusSelectionController extends ChangeNotifier {
  CampusSelectionController({
    this.store = const CampusSelectionStore(),
    this.repository = const CampusRepository(),
  });

  final CampusSelectionStore store;
  final CampusRepository repository;

  CampusSelection? _selection;
  List<Campus> _campuses = const <Campus>[];
  bool _loaded = false;
  Future<void>? _loading;

  CampusSelection? get selection => _selection;
  List<Campus> get campuses => _campuses;
  bool get isLoaded => _loaded;

  /// 已确认且能在内置数据里找到的校区；数据里找不到时当未确认处理。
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
    CampusSelection? selection;
    try {
      selection = await store.read();
    } catch (_) {
      selection = null;
    }

    var campuses = const <Campus>[];
    try {
      campuses = (await repository.loadBundled()).campuses;
    } catch (_) {
      campuses = const <Campus>[];
    }

    _selection = selection;
    _campuses = campuses;
    _loaded = true;
    notifyListeners();
  }

  /// 用户点按确认（或改选）后才调用：写内存 + 写本地。
  Future<void> confirm(Campus campus) async {
    final selection = CampusSelection(
      campusId: campus.id,
      confirmedAt: DateTime.now(),
      manual: true,
    );
    _selection = selection;
    notifyListeners();
    await store.save(selection);
  }

  /// 重置校区（只清已确认校区，不删其它本地数据）。
  Future<void> reset() async {
    _selection = null;
    notifyListeners();
    await store.clear();
  }

  /// 设置页「清除本地数据」：清已确认校区；跑步记录由 RunListController.clearAll 一起清。
  Future<void> clearLocalData() => reset();
}