import 'package:flutter/services.dart';

import '../domain/campus.dart';

/// 校区数据入口：M2 只读内置 JSON 资产。
class CampusRepository {
  const CampusRepository();

  static const String bundledAssetPath = 'assets/data/campuses.json';

  Future<CampusDataset> loadBundled() async {
    final raw = await rootBundle.loadString(bundledAssetPath);
    return CampusDataset.decode(raw);
  }
}