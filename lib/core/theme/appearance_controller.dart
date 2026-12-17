import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 应用外观偏好：跟随系统 / 浅色 / 深色。
enum AppAppearance {
  system('跟随系统'),
  light('浅色'),
  dark('深色');

  const AppAppearance(this.label);

  final String label;

  static AppAppearance parse(String? raw) {
    for (final value in AppAppearance.values) {
      if (value.name == raw) return value;
    }
    return AppAppearance.system;
  }
}

/// 外观偏好的本地持久化（只存一个枚举名，不含个人信息）。
class AppearanceStore {
  const AppearanceStore();

  static const String storageKey = 'appearance_v1';

  Future<AppAppearance?> read() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storageKey);
    if (raw == null) return null;
    return AppAppearance.parse(raw);
  }

  Future<void> save(AppAppearance appearance) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, appearance.name);
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(storageKey);
  }
}

/// 外观状态：不引状态管理库，一个 [ChangeNotifier] 够用。
class AppearanceController extends ChangeNotifier {
  AppearanceController({this.store = const AppearanceStore()});

  final AppearanceStore store;

  AppAppearance _mode = AppAppearance.system;
  bool _loaded = false;
  bool _disposed = false;
  int _revision = 0;
  Future<void>? _loading;

  AppAppearance get mode => _mode;
  bool get isLoaded => _loaded;

  /// 按当前偏好把系统明暗解析成实际使用的明暗。
  Brightness resolveBrightness(Brightness platformBrightness) {
    return switch (_mode) {
      AppAppearance.light => Brightness.light,
      AppAppearance.dark => Brightness.dark,
      AppAppearance.system => platformBrightness,
    };
  }

  /// 幂等：重复调用共用同一次加载；读取失败保持默认「跟随系统」。
  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    final startRevision = _revision;
    try {
      final stored = await store.read();
      if (stored != null && _revision == startRevision) _mode = stored;
    } catch (_) {
      // 读不到偏好时保持默认。
    }
    _loaded = true;
    _notify();
  }

  /// 立即生效并写本机；写入失败不打断界面切换。
  Future<void> setMode(AppAppearance mode) async {
    if (_mode == mode) return;
    _revision++;
    _mode = mode;
    _notify();
    try {
      await store.save(mode);
    } catch (_) {
      // 本次仍按新偏好显示，下次启动回退默认。
    }
  }

  /// 清除本地数据时恢复为「跟随系统」并删除本机偏好。
  Future<void> reset() async {
    _revision++;
    if (_mode != AppAppearance.system) {
      _mode = AppAppearance.system;
      _notify();
    }
    try {
      await store.clear();
    } catch (_) {
      // 删除失败时本次仍恢复默认，下次启动重新读取。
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
