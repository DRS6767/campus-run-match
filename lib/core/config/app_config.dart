/// 全局可配置项：地图瓦片源、署名、User-Agent。
abstract final class AppConfig {
  /// 告诉瓦片服务器的应用标识（对应 Android applicationId）。
  static const String userAgentPackageName = 'com.drs.campus_run_match';

  /// OSM 瓦片源：默认用实测可达的 OSM 社区瓦片（德国），也可在启动时覆盖：
  /// `flutter run --dart-define=OSM_TILE_URL=https://tile.openstreetmap.org/{z}/{x}/{y}.png`
  ///
  /// 只接 OSM 或其社区瓦片，不接高德 / 百度 / 腾讯等商业瓦片；按 usage policy 正常浏览使用。
  static const String osmTileUrlTemplate = String.fromEnvironment(
    'OSM_TILE_URL',
    defaultValue: 'https://tile.openstreetmap.de/{z}/{x}/{y}.png',
  );

  /// 固定显示的 OSM 署名（ODbL 要求）。
  static const String osmAttributionText =
      '© OpenStreetMap contributors (ODbL)';

  static const int osmMaxNativeZoom = 19;
  static const int mapMinZoom = 10;
  static const int mapMaxZoom = 19;

  /// 自动缩放到校区范围时的最大缩放级别。
  static const double mapFitMaxZoom = 17;

  /// 校区主页地图容器高度（8 的倍数）。
  static const double mapHeight = 320;

  /// 跑步轨迹小地图高度（8 的倍数）。
  static const double runMapHeight = 192;

  /// 前台定位流：Android 每 5 s 或位移 ≥ 10 m 才回调一次。
  static const Duration runUpdateInterval = Duration(seconds: 5);
  static const int runUpdateDistanceM = 10;

  /// 轨迹过滤：相邻点太近（抖动）不计距离；精度太差（>100 m）的点直接丢弃。
  static const double runMinPointDistanceM = 2.0;
  static const double runMaxAccuracyM = 100.0;

  /// 本地演示房间默认有效期：24 小时。
  static const Duration roomTtl = Duration(hours: 24);
}
