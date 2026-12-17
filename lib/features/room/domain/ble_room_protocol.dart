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
  Map<String, String>? summary,
}) {
  final note = room.note ?? '';
  final summaryMap = <String, String>{...?summary};

  List<int>? tryFit(String noteText, Map<String, String> summaryText) {
    final bytes = encodeLanOffer(
      room: room.copyWith(note: noteText),
      campusName: campusName,
      summary: summaryText.isEmpty ? null : summaryText,
    );
    return bytes.length <= bleMaxOfferBytes ? bytes : null;
  }

  // 先尝试用完整备注 + 摘要；放不下时优先保留备注，逐项裁短摘要。
  final direct = tryFit(note, summaryMap);
  if (direct != null) return direct;

  final noteRunes = note.runes.toList();
  var length = noteRunes.length;
  while (true) {
    final String candidate = length <= 0
        ? ''
        : String.fromCharCodes(noteRunes.take(length));
    // 摘要整体放不下时逐项去掉最短 / 截断，直到符合 480 字节上限。
    final trimmedSummary = <String, String>{...summaryMap};
    var summaryFit = tryFit(candidate, trimmedSummary);
    while (summaryFit == null && trimmedSummary.isNotEmpty) {
      final keys = trimmedSummary.keys.toList();
      var drop = keys.last;
      for (final key in keys) {
        if (trimmedSummary[key]!.length < trimmedSummary[drop]!.length) {
          drop = key;
        }
      }
      final value = trimmedSummary[drop]!;
      if (value.length <= 2) {
        trimmedSummary.remove(drop);
      } else {
        trimmedSummary[drop] = value.substring(0, value.length - 1);
      }
      summaryFit = tryFit(candidate, trimmedSummary);
    }
    if (summaryFit != null) return summaryFit;
    if (length == 0) {
      throw ArgumentError('房间内容过长，无法通过蓝牙共享');
    }
    final probe = encodeLanOffer(
      room: room.copyWith(note: candidate),
      campusName: campusName,
    );
    final overflow = probe.length - bleMaxOfferBytes;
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