import 'package:flutter/services.dart';

import '../domain/campus.dart';

/// 校区数据入口：读取内置 JSON 资产（远程更新见 `campus_data_updater.dart`）。
class CampusRepository {
  const CampusRepository();

  static const String bundledAssetPath = 'assets/data/campuses.json';
  static Future<CampusDataset>? _bundledCache;

  /// 内置校区数据解析结果在进程内复用：资产字符串只读一次、JSON 只解析一次，
  /// 避免控制器重建 / 清除本地数据时重复解码整份校区数据。
  Future<CampusDataset> loadBundled() async {
    final cached = _bundledCache;
    if (cached != null) return cached;
    final future = _loadBundled();
    _bundledCache = future;
    try {
      return await future;
    } catch (_) {
      if (identical(_bundledCache, future)) _bundledCache = null;
      rethrow;
    }
  }

  Future<CampusDataset> _loadBundled() async {
    final raw = await rootBundle.loadString(bundledAssetPath);
    return CampusDataset.decode(raw);
  }
}
