import 'package:flutter/foundation.dart';

import '../data/profile_store.dart';
import '../domain/user_profile.dart';

/// 本机资料控制器：负责加载、保存与通知界面。
class ProfileController extends ChangeNotifier {
  ProfileController({ProfileStore? store}) : _store = store ?? const ProfileStore();

  final ProfileStore _store;
  UserProfile? _profile;
  bool _loaded = false;
  bool _disposed = false;

  UserProfile? get profile => _profile;
  bool get isLoaded => _loaded;
  bool get hasProfile => _profile != null;

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    final loaded = await _store.load();
    if (_disposed) return;
    _profile = loaded;
    _loaded = true;
    notifyListeners();
  }

  Future<void> save(UserProfile profile) async {
    _profile = profile;
    _loaded = true;
    await _store.save(profile);
    if (!_disposed) notifyListeners();
  }

  Future<void> clear() async {
    _profile = null;
    await _store.clear();
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}