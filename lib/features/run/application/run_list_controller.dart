import 'package:flutter/foundation.dart';

import '../data/run_repository.dart';
import '../domain/run_session.dart';

/// 跑步记录列表状态：加载 / 保存 / 删除 / 清空。
class RunListController extends ChangeNotifier {
  RunListController({RunRepository? repository})
    : repository = repository ?? RunRepository();

  final RunRepository repository;

  List<RunSession> _sessions = const <RunSession>[];
  bool _loaded = false;
  bool _loading = false;

  List<RunSession> get sessions => _sessions;
  bool get isLoaded => _loaded;

  Future<void> load() async {
    if (_loading) return;
    _loading = true;
    try {
      final list = await repository.list();
      _sessions = List.unmodifiable(list);
    } catch (_) {
      // 读不到目录（首次运行 / 测试环境无插件）时按空列表处理。
      _sessions = const <RunSession>[];
    } finally {
      _loaded = true;
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> save(RunSession session) async {
    await repository.save(session);
    final next = [session, ..._sessions.where((s) => s.id != session.id)];
    next.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    _sessions = List.unmodifiable(next);
    _loaded = true;
    notifyListeners();
  }

  /// 删除一条记录；失败时回滚列表并返回 false。
  Future<bool> delete(String id) async {
    final previous = _sessions;
    _sessions = List.unmodifiable(_sessions.where((s) => s.id != id));
    notifyListeners();
    try {
      await repository.delete(id);
      return true;
    } catch (_) {
      _sessions = previous;
      notifyListeners();
      return false;
    }
  }

  Future<void> clearAll() async {
    _sessions = const <RunSession>[];
    _loaded = true;
    notifyListeners();
    try {
      await repository.clear();
    } catch (_) {
      // 目录本来就不存在或无权限时，不阻塞设置页的清除流程。
    }
  }
}
