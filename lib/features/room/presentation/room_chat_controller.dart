import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../data/room_chat_service.dart';
import '../domain/room_chat.dart';

/// 房间聊天室状态：通道、消息列表、发送状态、未读计数。
///
/// 纯会话内状态，不落盘、不上传；房间详情页与全屏群聊共用同一个控制器。
class RoomChatController extends ChangeNotifier {
  RoomChatChannel? _channel;
  StreamSubscription<RoomChatMessage>? _subscription;
  final List<RoomChatMessage> _messages = <RoomChatMessage>[];
  List<RoomChatMessage>? _messagesView;
  final Set<String> _messageIds = <String>{};
  bool _starting = false;
  bool _sending = false;
  bool _viewing = false;
  bool _disposed = false;
  int _unread = 0;
  String? _hint;
  String _selfName = '我';
  final ValueNotifier<int> _connectionRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> _messagesRevision = ValueNotifier<int>(0);

  RoomChatChannel? get channel => _channel;

  bool get connected => _channel != null;

  bool get starting => _starting;

  bool get sending => _sending;

  String? get hint => _hint;

  String get selfName => _selfName;

  /// 通道连接 / 启动 / 发送状态版本：输入区只监听它，不随新消息重建。
  ValueListenable<int> get connectionRevision => _connectionRevision;

  /// 消息列表版本：消息区只监听它，提示条变化不重建消息列表。
  ValueListenable<int> get messagesRevision => _messagesRevision;

  /// 全屏群聊关闭期间收到的未读消息数。
  int get unread => _unread;

  /// 当前会话内的消息（只读，按到达顺序）。
  List<RoomChatMessage> get messages =>
      _messagesView ??= UnmodifiableListView<RoomChatMessage>(_messages);

  void setSelfName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == _selfName) return;
    _selfName = trimmed;
    _notify();
  }

  void setStarting(bool value) {
    if (_starting == value) return;
    _starting = value;
    _bumpConnection();
    _notify();
  }

  void setHint(String? value) {
    if (_hint == value) return;
    _hint = value;
    _notify();
  }

  void setViewing(bool value) {
    if (_viewing == value) return;
    _viewing = value;
    if (value && _unread > 0) _unread = 0;
    _notify();
  }

  void attach(RoomChatChannel channel) {
    _subscription?.cancel();
    _subscription = null;
    _channel = channel;
    for (final message in channel.history) {
      if (_messageIds.add(message.id)) {
        _messages.add(message);
        _messagesView = null;
      }
    }
    _subscription = channel.messages.listen(_onMessage);
    _bumpMessages();
    _bumpConnection();
    _notify();
  }

  void _onMessage(RoomChatMessage message) {
    if (!_messageIds.add(message.id)) return;
    _messages.add(message);
    _messagesView = null;
    if (!_viewing && !message.mine) _unread++;
    _bumpMessages();
    _notify();
  }

  void detach() {
    _subscription?.cancel();
    _subscription = null;
    final channel = _channel;
    _channel = null;
    _starting = false;
    _hint = null;
    if (channel != null) unawaited(_stopSilently(channel));
    _bumpConnection();
    _notify();
  }

  Future<void> _stopSilently(RoomChatChannel channel) async {
    try {
      await channel.stop();
    } catch (_) {
      // 通道已失效时忽略停止异常。
    }
  }

  Future<ChatSendResult> send(String text) async {
    if (_sending) return const ChatSendResult.failure('正在发送，请稍候。');
    if (text.trim().isEmpty) {
      _hint = '消息不能为空';
      _notify();
      return const ChatSendResult.failure('消息不能为空');
    }
    final channel = _channel;
    if (channel == null) {
      _hint = '聊天室尚未连接，暂时无法发送。';
      _notify();
      return const ChatSendResult.failure('聊天室尚未连接，暂时无法发送。');
    }
    _sending = true;
    _hint = null;
    _bumpConnection();
    _notify();
    try {
      final result = await channel.send(text);
      if (_disposed) return result;
      _sending = false;
      _hint = result.hint;
      _bumpConnection();
      _notify();
      return result;
    } catch (_) {
      const message = '发送失败，请确认仍在同一 Wi-Fi 或蓝牙范围内。';
      if (_disposed) return const ChatSendResult.failure(message);
      _sending = false;
      _hint = message;
      _bumpConnection();
      _notify();
      return const ChatSendResult.failure(message);
    }
  }

  void _bumpConnection() {
    if (!_disposed) _connectionRevision.value++;
  }

  void _bumpMessages() {
    if (!_disposed) _messagesRevision.value++;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    _subscription = null;
    final channel = _channel;
    _channel = null;
    if (channel != null) unawaited(_stopSilently(channel));
    _connectionRevision.dispose();
    _messagesRevision.dispose();
    super.dispose();
  }
}
