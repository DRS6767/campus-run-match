import 'dart:async';

import '../domain/lan_room_protocol.dart';
import '../domain/room_chat.dart';
import 'lan_transport.dart';
import 'local_room_host.dart';
import 'mdns_discovery.dart';

/// 在局域网回应发现 / 加入请求的共享端（房间详情页前台自动运行）。
abstract interface class LanRoomAnnouncer {
  Future<void> start();
  Future<void> stop();
}

class UdpLanRoomAnnouncer implements LanRoomAnnouncer {
  UdpLanRoomAnnouncer({
    required this.session,
    this.port = lanDiscoveryPort,
    this.transportFactory = UdpLanTransport.bind,
    this.clock,
  });

  final LocalRoomHostSession session;
  final int port;
  final LanTransportFactory transportFactory;
  final DateTime Function()? clock;

  LanTransport? _transport;
  StreamSubscription<LanDatagram>? _subscription;
  MdnsRoomAdvertiser? _mdns;
  bool _running = false;

  /// 房间聊天消息流（会话内有效，不落盘）。
  Stream<RoomChatMessage> get chatMessages => session.chat.messages;

  /// 房主发送聊天消息：先记录到本机会话，再通过 UDP 单播发给所有已加入成员。
  ChatSendResult sendChat(String text, {ChatLimits limits = ChatLimits.lan}) {
    final transport = _transport;
    if (transport == null || !_running) {
      return const ChatSendResult.failure('房间共享尚未开启，暂时无法发送。');
    }
    final endpoints = session.memberEndpoints;
    final result = session.chat.postHostMessage(
      text,
      limits: limits,
      recipientTokens: session.memberTokens.toList(),
    );
    final message = result.message;
    if (!result.ok || message == null) return result;
    try {
      final frames = encodeChatFrames(
        code: session.room.code,
        token: 'host-owner',
        id: message.id,
        from: message.from,
        text: message.text,
        limits: limits,
        truncate: true,
      ).frames;
      for (final endpoint in endpoints) {
        for (final frame in frames) {
          transport.send(frame, endpoint.address, endpoint.port);
        }
      }
    } catch (_) {
      // 发送失败不影响本机会话内展示。
    }
    return result;
  }

  @override
  Future<void> start() async {
    if (_running) return;
    session.startSweeping();
    final transport = await transportFactory(port);
    _transport = transport;
    _running = true;
    // 仅在真实 UDP 传输下启用 mDNS 广播；测试注入假传输时不打开组播端口。
    if (identical(transportFactory, UdpLanTransport.bind)) {
      try {
        final mdns = MdnsRoomAdvertiser(
          codeProvider: () => session.room.code,
          port: port,
        );
        _mdns = mdns;
        await mdns.start();
      } catch (_) {
        _mdns = null;
      }
    }
    _subscription = transport.datagrams.listen((datagram) {
      if (!_running) return;
      try {
        final message = decodeLanMessage(datagram.bytes);
        switch (message) {
          case LanProbe():
            if (session.room.isExpiredAt((clock ?? DateTime.now)())) return;
            transport.send(
              session.offerPayload(),
              datagram.address,
              datagram.port,
            );
          case LanJoinRequest(:final token, :final profile):
            final ack = session.handleJoin(
              token,
              profile: profile,
              address: datagram.address,
              port: datagram.port,
            );
            transport.send(
              encodeLanJoinAck(
                code: ack.code,
                accepted: ack.accepted,
                reason: ack.reason,
                joinedCount: ack.joinedCount,
                maxMembers: ack.maxMembers,
              ),
              datagram.address,
              datagram.port,
            );
          case LanLeave(:final token):
            session.handleLeave(token);
          case LanChatRegister(:final token):
            session.updateEndpoint(token, datagram.address, datagram.port);
          case LanChatFrame(:final frame):
            _handleChatFrame(frame, datagram, transport);
          default:
            return;
        }
      } catch (_) {
        // 忽略单个坏包或发送失败，不影响后续请求。
      }
    });
  }

  void _handleChatFrame(
    ChatFrame frame,
    LanDatagram datagram,
    LanTransport transport,
  ) {
    if (frame.code != session.room.code) return;
    if (!session.isMember(frame.token)) return;
    // 记录成员当前聊天端点（成员聊天服务每次发送都可能从同一临时端口发出）。
    session.updateEndpoint(frame.token, datagram.address, datagram.port);
    session.chat.receiveMemberFrame(frame.token, frame);
    // 原样转发分片给其他已加入成员（不发给发送者本人）。
    for (final endpoint in session.memberEndpoints) {
      if (endpoint.token == frame.token) continue;
      transport.send(datagram.bytes, endpoint.address, endpoint.port);
    }
  }

  @override
  Future<void> stop() async {
    _running = false;
    final mdns = _mdns;
    _mdns = null;
    try {
      await mdns?.stop();
    } catch (_) {}
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
    final transport = _transport;
    _transport = null;
    await transport?.close();
  }
}