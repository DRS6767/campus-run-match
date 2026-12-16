import 'package:flutter/services.dart';

import '../domain/campus.dart';

/// 校区数据入口：读取内置 JSON 资产（远程更新见 `campus_data_updater.dart`）。
class CampusRepository {
  const CampusRepository();

  static const String bundledAssetPath = 'assets/data/campuses.json';

  Future<CampusDataset> loadBundled() async {
    final raw = await rootBundle.loadString(bundledAssetPath);
    return CampusDataset.decode(raw);
  }
}
