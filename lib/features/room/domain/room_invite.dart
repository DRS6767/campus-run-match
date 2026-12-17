import 'run_room.dart';
import '../presentation/room_text.dart';

/// 生成可发到聊天里的房间邀请文字：只含房间信息，不含设备 ID。
String buildRoomInviteText({
  required RunRoom room,
  required String campusName,
}) {
  final note = room.note?.trim();
  final lines = <String>[
    '【校园跑约伴】',
    '房间码：${room.code}',
    '校区：$campusName',
    '集合点：${room.spotName}',
    '出发时间：${formatRoomDateTime(room.startAt)}',
    '距离 · 配速：${roomDistancePaceText(room)}',
    '人数：1 / ${room.maxMembers} 人',
    if (note != null && note.isNotEmpty) '备注：$note',
    '打开「校园跑组团匹配」输入房间码加入。',
  ];
  return lines.join('\n');
}
