import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import '../domain/lan_room_protocol.dart';
import '../domain/room_chat.dart';
import 'ble_room_announcer.dart';
import 'ble_room_transport.dart';
import 'lan_room_announcer.dart';
import 'lan_transport.dart';
import 'local_room_host.dart';

/// 房间聊天室通道抽象（纯本地直连：UDP / BLE，不经过服务器，不持久化上传）。
abstract interface class RoomChatChannel {
  Stream<RoomChatMessage> get messages;

  /// 仅在当前会话内保留的消息记录。
  List<RoomChatMessage> get history;

  Future<void> start();
  Future<void> stop();
  Future<ChatSendResult> send(String text);
}

/// 房主侧聊天通道：局域网 UDP 单播广播 + 蓝牙 BLE 轮询队列共用同一份会话消息。
class HostRoomChatChannel implements RoomChatChannel {
  HostRoomChatChannel({
    required this.session,
    this.lanAnnouncer,
    this.bleAnnouncer,
  });

  final LocalRoomHostSession session;
  UdpLanRoomAnnouncer? lanAnnouncer;
  BluetoothBleRoomAnnouncer? bleAnnouncer;
  bool _lanActive = false;
  bool _bleActive = false;

  void setActive({required bool lan, required bool ble}) {
    _lanActive = lan;
    _bleActive = ble;
  }

  @override
  Stream<RoomChatMessage> get messages => session.chat.messages;

  @override
  List<RoomChatMessage> get history => session.chat.history;

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<ChatSendResult> send(String text) async {
    if (_lanActive && lanAnnouncer != null) {
      return lanAnnouncer!.sendChat(text, limits: ChatLimits.lan);
    }
    if (_bleActive && bleAnnouncer != null) {
      return bleAnnouncer!.sendChat(text, limits: ChatLimits.ble);
    }
    return const ChatSendResult.failure('房间共享尚未开启，暂时无法发送。');
  }
}

/// 成员侧局域网（UDP 直连）聊天：向房主单播分片，房主转发给其他成员。
class LanRoomChatService implements RoomChatChannel {
  LanRoomChatService({
    required this.code,
    required this.token,
    required this.hostAddress,
    required this.hostPort,
    required this.senderName,
    this.transportFactory = UdpLanTransport.bind,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final String code;
  final String token;
  final InternetAddress hostAddress;
  final int hostPort;
  final String senderName;
  final LanTransportFactory transportFactory;
  final DateTime Function() _clock;

  LanTransport? _transport;
  StreamSubscription<LanDatagram>? _subscription;
  final ChatReassembler _reassembler = ChatReassembler();
  final StreamController<RoomChatMessage> _controller =
      StreamController<RoomChatMessage>.broadcast();
  final List<RoomChatMessage> _history = <RoomChatMessage>[];
  List<RoomChatMessage>? _historyView;
  bool _running = false;

  @override
  Stream<RoomChatMessage> get messages => _controller.stream;

  @override
  List<RoomChatMessage> get history =>
      _historyView ??= UnmodifiableListView<RoomChatMessage>(_history);

  @override
  Future<void> start() async {
    if (_running) return;
    final transport = await transportFactory(0);
    _transport = transport;
    _running = true;
    _subscription = transport.datagrams.listen((datagram) {
      if (!_running) return;
      final frame = decodeChatFrame(datagram.bytes);
      if (frame == null) return;
      if (frame.code != code) return;
      if (frame.token == token) return;
      final packet = _reassembler.add(frame, now: _clock());
      if (packet == null) return;
      final message = RoomChatMessage(
        id: packet.id,
        from: packet.from,
        text: packet.text,
        at: _clock(),
      );
      _history.add(message);
      if (!_controller.isClosed) _controller.add(message);
    });
    // 向房主上报本服务的聊天监听端点。
    try {
      transport.send(
        encodeLanChatRegister(code: code, token: token),
        hostAddress,
        hostPort,
      );
    } catch (_) {
      // 上报失败不影响后续发送（发送时房主也能从来源地址更新端点）。
    }
  }

  @override
  Future<ChatSendResult> send(String text) async {
    final transport = _transport;
    if (!_running || transport == null) {
      return const ChatSendResult.failure('聊天室尚未连接，暂时无法发送。');
    }
    final trimmed = text.trim();
    if (trimmed.isEmpty) return const ChatSendResult.failure('消息不能为空');
    final id = newChatMessageId(_clock());
    final ChatFrameBatch batch;
    try {
      batch = encodeChatFrames(
        code: code,
        token: token,
        id: id,
        from: senderName,
        text: trimmed,
        limits: ChatLimits.lan,
      );
    } on ChatTooLongException catch (error) {
      return ChatSendResult.failure(error.message);
    } on FormatException {
      return const ChatSendResult.failure('消息不能为空');
    }
    final message = RoomChatMessage(
      id: id,
      from: senderName,
      text: batch.text,
      at: _clock(),
      mine: true,
    );
    _history.add(message);
    if (!_controller.isClosed) _controller.add(message);
    for (final frame in batch.frames) {
      try {
        transport.send(frame, hostAddress, hostPort);
      } catch (_) {}
    }
    return ChatSendResult(ok: true, message: message);
  }

  @override
  Future<void> stop() async {
    _running = false;
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
    final transport = _transport;
    _transport = null;
    await transport?.close();
    _reassembler.clear();
  }
}

/// 成员侧蓝牙（BLE）聊天：复用 join 特征轮询携带分片；
/// 受 BLE 单包 / GATT 读取上限限制，单条消息超过 [ChatLimits.ble.maxChars] 字时截断并提示。
class BleRoomChatService implements RoomChatChannel {
  BleRoomChatService({
    required this.code,
    required this.token,
    required this.peripheralId,
    required this.senderName,
    Map<String, String> profile = const <String, String>{},
    BleRoomTransport Function()? transportFactory,
    this.pollInterval = const Duration(milliseconds: 1200),
    this.exchangeTimeout = const Duration(seconds: 5),
    DateTime Function()? clock,
  }) : _profile = Map<String, String>.unmodifiable(profile),
       _transportFactory = transportFactory ?? PlatformBleRoomTransport.new,
       _clock = clock ?? DateTime.now;

  final String code;
  final String token;
  final String peripheralId;
  final String senderName;
  final Map<String, String> _profile;
  final BleRoomTransport Function() _transportFactory;
  final Duration pollInterval;
  final Duration exchangeTimeout;
  final DateTime Function() _clock;

  final ChatReassembler _reassembler = ChatReassembler();
  final StreamController<RoomChatMessage> _controller =
      StreamController<RoomChatMessage>.broadcast();
  final List<RoomChatMessage> _history = <RoomChatMessage>[];
  List<RoomChatMessage>? _historyView;
  final List<String> _outbox = <String>[];
  bool _running = false;
  bool _polling = false;
  Timer? _timer;
  BleRoomTransport? _transport;

  @override
  Stream<RoomChatMessage> get messages => _controller.stream;

  @override
  List<RoomChatMessage> get history =>
      _historyView ??= UnmodifiableListView<RoomChatMessage>(_history);

  @override
  Future<void> start() async {
    if (_running) return;
    _running = true;
    _timer = Timer.periodic(pollInterval, (_) => unawaited(_poll()));
    unawaited(_poll());
  }

  List<String> _takeOutgoingFrames() {
    if (_outbox.isEmpty) return const <String>[];
    final selected = <String>[];
    for (final frame in _outbox) {
      // 控制写入载荷保持在 BLE 单包上限内：profile + chat 帧总字节 ≤ 460。
      final probe = encodeLanJoin(
        code: code,
        token: token,
        profile: _profile,
        chat: [...selected, frame],
      );
      if (probe.length > 460 && selected.isNotEmpty) break;
      selected.add(frame);
      if (selected.length >= 2) break;
    }
    return selected;
  }

  Future<void> _poll() async {
    if (!_running || _polling) return;
    _polling = true;
    try {
      final outgoing = _takeOutgoingFrames();
      final payload = encodeLanJoin(
        code: code,
        token: token,
        profile: _profile,
        chat: outgoing,
      );
      final transport = _transport ??= _transportFactory();
      final response = await transport.exchange(
        id: peripheralId,
        payload: payload,
        timeout: exchangeTimeout,
      );
      if (response == null) return;
      final message = decodeLanMessage(response);
      if (message is! LanJoinAck || message.code != code) return;
      // 写入成功：移除已发出的分片。
      if (outgoing.isNotEmpty) {
        for (final frame in outgoing) {
          _outbox.remove(frame);
        }
      }
      for (final encoded in message.chat) {
        try {
          final frame = decodeChatFrame(base64Decode(encoded));
          if (frame == null) continue;
          if (frame.token == token) continue;
          final packet = _reassembler.add(frame, now: _clock());
          if (packet == null) continue;
          final chat = RoomChatMessage(
            id: packet.id,
            from: packet.from,
            text: packet.text,
            at: _clock(),
          );
          _history.add(chat);
          if (!_controller.isClosed) _controller.add(chat);
        } catch (_) {
          // 忽略单个坏分片。
        }
      }
    } catch (_) {
      // 轮询失败静默处理，下次再试。
    } finally {
      _polling = false;
    }
  }

  @override
  Future<ChatSendResult> send(String text) async {
    if (!_running) {
      return const ChatSendResult.failure('蓝牙聊天尚未连接，暂时无法发送。');
    }
    final trimmed = text.trim();
    if (trimmed.isEmpty) return const ChatSendResult.failure('消息不能为空');
    final id = newChatMessageId(_clock());
    final ChatFrameBatch batch;
    try {
      batch = encodeChatFrames(
        code: code,
        token: token,
        id: id,
        from: senderName,
        text: trimmed,
        limits: ChatLimits.ble,
        truncate: true,
      );
    } on FormatException {
      return const ChatSendResult.failure('消息不能为空');
    }
    final hint = batch.truncated
        ? '蓝牙 BLE 单条最多 ${ChatLimits.ble.maxChars} 字，已截断后分段发送。'
        : null;
    final message = RoomChatMessage(
      id: id,
      from: senderName,
      text: batch.text,
      at: _clock(),
      mine: true,
      truncated: batch.truncated,
      hint: hint,
    );
    _history.add(message);
    if (!_controller.isClosed) _controller.add(message);
    for (final item in batch.frames) {
      _outbox.add(base64Encode(item));
    }
    // 限制待发队列，避免离线期间积压过多。
    while (_outbox.length > 12) {
      _outbox.removeAt(0);
    }
    unawaited(_poll());
    return ChatSendResult(
      ok: true,
      message: message,
      truncated: batch.truncated,
      hint: hint,
    );
  }

  @override
  Future<void> stop() async {
    _running = false;
    _timer?.cancel();
    _timer = null;
    _outbox.clear();
    _transport = null;
    _reassembler.clear();
  }
}
