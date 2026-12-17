import 'package:shared_preferences/shared_preferences.dart';

import '../domain/campus.dart';

class CachedCampusData {
  const CachedCampusData({required this.dataset, this.etag});

  final CampusDataset dataset;
  final String? etag;
}

/// 最近一次成功拉取的远程校区数据 + ETag，存 SharedPreferences。
///
/// 读取时重新走 [CampusDataset.decode] 校验；缓存损坏当没有缓存处理。
class CampusDataCache {
  const CampusDataCache();

  static const String bodyKey = 'campus_data_body_v1';
  static const String etagKey = 'campus_data_etag_v1';

  Future<CachedCampusData?> read() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(bodyKey);
    if (raw == null) return null;
    try {
      final dataset = CampusDataset.decode(raw);
      return CachedCampusData(dataset: dataset, etag: prefs.getString(etagKey));
    } on FormatException {
      return null;
    }
  }

  Future<void> write({required String body, String? etag}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(bodyKey, body);
    if (etag == null || etag.isEmpty) {
      await prefs.remove(etagKey);
    } else {
      await prefs.setString(etagKey, etag);
    }
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(bodyKey);
    await prefs.remove(etagKey);
  }
}
