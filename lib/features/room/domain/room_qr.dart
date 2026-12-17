import 'dart:convert';

import 'lan_room_protocol.dart';
import 'run_room.dart';

/// 房间二维码文本：复用局域网 offer 的 JSON 字段与校验，不带设备 ID。
const String roomQrPrefix = 'campusrun:room:1:';

String encodeRoomQrText({
  required RunRoom room,
  required String campusName,
  Map<String, String>? hostSummary,
  String? hostAddress,
  int? hostPort,
}) {
  final offerJson = utf8.decode(
    encodeLanOffer(
      room: room,
      campusName: campusName,
      summary: hostSummary,
      hostAddress: hostAddress,
      hostPort: hostPort,
    ),
  );
  return '$roomQrPrefix$offerJson';
}

/// 解析扫描到的二维码文本；不是房间二维码或字段非法返回 null。
LanOffer? decodeRoomQrText(String raw) {
  final trimmed = raw.trim();
  if (!trimmed.startsWith(roomQrPrefix)) return null;
  final body = trimmed.substring(roomQrPrefix.length);
  final message = decodeLanMessage(utf8.encode(body));
  return message is LanOffer ? message : null;
}
