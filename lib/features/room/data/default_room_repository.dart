import '../../../core/config/app_config.dart';
import 'cloud_room_api.dart';
import 'hybrid_room_repository.dart';
import 'local_room_repository.dart';
import 'room_repository.dart';

/// 默认房间仓库：配置了 `CLOUD_ROOM_API_BASE` 时启用轻云房间，否则保持纯本地。
RoomRepository createDefaultRoomRepository({String? apiBase}) {
  final local = LocalRoomRepository();
  final base = (apiBase ?? AppConfig.cloudRoomApiBase).trim();
  if (base.isEmpty) return local;
  return HybridRoomRepository(
    local: local,
    cloud: CloudRoomApi(baseUrl: base),
  );
}
