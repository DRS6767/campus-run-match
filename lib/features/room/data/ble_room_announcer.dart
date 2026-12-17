import 'dart:convert';

import '../domain/ble_room_protocol.dart';
import '../domain/lan_room_protocol.dart';
import '../domain/room_chat.dart';
import 'ble_room_transport.dart';
import 'local_room_host.dart';

/// 蓝牙前台广播 / 加入服务端（房间详情页前台自动运行）。
abstract interface class BleRoomAnnouncer {
  Future<void> start();
  Future<void> stop();
}

class BluetoothBleRoomAnnouncer implements BleRoomAnnouncer {
  BluetoothBleRoomAnnouncer({
    required this.session,
    BleRoomTransport Function()? transportFactory,
  }) : _transportFactory = transportFactory ?? PlatformBleRoomTransport.new;

  final LocalRoomHostSession session;
  final BleRoomTransport Function() _transportFactory;

  BleRoomTransport? _transport;

  /// 房间聊天消息流（会话内有效，不落盘）。
  Stream<RoomChatMessage> get chatMessages => session.chat.messages;

  /// 房主通过蓝牙通道发送聊天消息：排队到各成员，等成员下一次轮询取走。
  ChatSendResult sendChat(String text, {ChatLimits limits = ChatLimits.ble}) {
    if (_transport == null) {
      return const ChatSendResult.failure('蓝牙共享尚未开启，暂时无法发送。');
    }
    return session.chat.postHostMessage(
      text,
      limits: limits,
      recipientTokens: session.memberTokens.toList(),
    );
  }

  List<int> _onMessage(List<int> payload) {
    final message = decodeBleControlMessage(payload);
    if (message is LanJoinRequest) {
      final ack = session.handleJoin(message.token, profile: message.profile);
      if (message.chat.isNotEmpty && session.isMember(message.token)) {
        for (final encoded in message.chat) {
          try {
            final frame = decodeChatFrame(base64Decode(encoded));
            if (frame == null) continue;
            session.chat.receiveMemberFrame(message.token, frame);
          } catch (_) {
            // 忽略单个坏分片。
          }
        }
      }
      final outbound = session.isMember(message.token)
          ? session.chat.drainMemberFrames(message.token)
          : const <String>[];
      return encodeLanJoinAck(
        code: ack.code,
        accepted: ack.accepted,
        reason: ack.reason,
        joinedCount: ack.joinedCount,
        maxMembers: ack.maxMembers,
        chat: outbound,
      );
    }
    if (message is LanLeave) {
      final ack = session.handleLeave(message.token);
      return encodeLanJoinAck(
        code: ack.code,
        accepted: ack.accepted,
        reason: ack.reason,
        joinedCount: ack.joinedCount,
        maxMembers: ack.maxMembers,
      );
    }
    return const [];
  }

  @override
  Future<void> start() async {
    if (_transport != null) return;
    session.startSweeping();
    // 先编码一次，内容过长立即暴露错误，避免半开状态。
    session.bleOfferPayload();
    final transport = _transportFactory();
    _transport = transport;
    try {
      await transport.startAdvertising(
        offerPayload: session.bleOfferPayload,
        onMessage: _onMessage,
      );
    } catch (_) {
      _transport = null;
      try {
        await transport.stopAdvertising();
      } catch (_) {}
      rethrow;
    }
  }

  @override
  Future<void> stop() async {
    final transport = _transport;
    _transport = null;
    if (transport == null) return;
    await transport.stopAdvertising();
  }
}