import 'local_room_repository.dart';
import 'room_repository.dart';

/// 默认房间仓库：纯本地 + 局域网（UDP）/ 蓝牙（BLE）附近组队，不依赖任何云端服务。
RoomRepository createDefaultRoomRepository() => LocalRoomRepository();