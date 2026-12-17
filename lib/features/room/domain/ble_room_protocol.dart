import 'lan_room_protocol.dart';
import 'run_room.dart';

/// 蓝牙前台近场发现 / 加入协议（v1.2）：
/// - 广播只暴露自定义 Service UUID（不含校区、房间码、设备 ID）；
/// - 房间信息放在 offer GATT 特征里（动态值，人数变化后读取即最新），按当前校区过滤；
/// - 加入 / 退出通过向可写 join 特征写入 join / leave JSON，再读回 ack；
/// - 载荷复用局域网消息 JSON，单次 GATT 读取上限 480 字节，超长备注自动截断。
const String bleRoomServiceUuid = '6d2f6a1e-7b3c-4c8e-9f42-0a1b2c3d4e5f';
const String bleRoomOfferCharacteristicUuid =
    '6d2f6a1f-7b3c-4c8e-9f42-0a1b2c3d4e5f';
const String bleRoomJoinCharacteristicUuid =
    '6d2f6a20-7b3c-4c8e-9f42-0a1b2c3d4e5f';
const int bleMaxOfferBytes = 480;
const Duration bleScanTimeout = Duration(seconds: 4);

/// 把房间编码成 BLE 特征值；备注过长时逐步截断，仍放不下则抛 [ArgumentError]。
List<int> encodeBleRoomOffer({
  required RunRoom room,
  required String campusName,
}) {
  final note = room.note;
  if (note == null || note.isEmpty) {
    final bytes = encodeLanOffer(
      room: room.copyWith(note: ''),
      campusName: campusName,
    );
    if (bytes.length <= bleMaxOfferBytes) return bytes;
    throw ArgumentError('房间内容过长，无法通过蓝牙共享');
  }

  final runes = note.runes.toList();
  var length = runes.length;
  while (true) {
    final candidate = length <= 0
        ? ''
        : String.fromCharCodes(runes.take(length));
    final bytes = encodeLanOffer(
      room: room.copyWith(note: candidate),
      campusName: campusName,
    );
    if (bytes.length <= bleMaxOfferBytes) return bytes;
    if (length == 0) {
      throw ArgumentError('房间内容过长，无法通过蓝牙共享');
    }
    final overflow = bytes.length - bleMaxOfferBytes;
    length = (length - (overflow ~/ 3 + 1)).clamp(0, length - 1);
  }
}

/// 解析 BLE offer 特征值；超长、非 offer 或字段非法返回 null。
LanOffer? decodeBleRoomOffer(List<int> bytes) {
  if (bytes.isEmpty || bytes.length > bleMaxOfferBytes) return null;
  final message = decodeLanMessage(bytes);
  if (message is! LanOffer) return null;
  return message;
}

/// 解析中心设备写入 join 特征的 join / leave 指令。
LanMessage? decodeBleControlMessage(List<int> bytes) {
  if (bytes.isEmpty || bytes.length > bleMaxOfferBytes) return null;
  final message = decodeLanMessage(bytes);
  if (message is LanJoinRequest || message is LanLeave) return message;
  return null;
}