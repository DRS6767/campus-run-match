import 'dart:convert';

import 'run_room.dart';

/// 房间聊天室协议（纯本地直连：局域网 UDP / 蓝牙 BLE，不经过任何服务器）。
///
/// 单条消息按字符切片成分片帧，每帧独立 JSON：
/// - 局域网 UDP：单帧上限 [lanChatFrameMaxBytes]，一条消息最多 [lanChatMaxChars] 字；
/// - 蓝牙 BLE：单帧上限 [bleChatFrameMaxBytes]（适配 BLE 单包 / GATT 读限制），
///   一条消息最多 [bleChatMaxChars] 字，超出时按上限截断并给出提示。
class ChatLimits {
  const ChatLimits({
    required this.transportLabel,
    required this.maxChars,
    required this.maxUtf8Bytes,
    required this.maxFrameBytes,
  });

  final String transportLabel;
  final int maxChars;
  final int maxUtf8Bytes;
  final int maxFrameBytes;

  /// 局域网 UDP：允许较长消息，仍远低于 UDP 数据报上限。
  static const ChatLimits lan = ChatLimits(
    transportLabel: 'Wi-Fi 局域网',
    maxChars: 600,
    maxUtf8Bytes: 1800,
    maxFrameBytes: 900,
  );

  /// 蓝牙 BLE：单包受限，按更小的帧与总长度限制处理。
  static const ChatLimits ble = ChatLimits(
    transportLabel: '蓝牙 BLE',
    maxChars: 20,
    maxUtf8Bytes: 60,
    maxFrameBytes: 180,
  );
}

class ChatTooLongException implements Exception {
  const ChatTooLongException(this.limits);

  final ChatLimits limits;

  String get message =>
      '${limits.transportLabel}单条消息最多 ${limits.maxChars} 字，请分段发送。';

  @override
  String toString() => 'ChatTooLongException(${limits.transportLabel})';
}

class ChatFrame {
  const ChatFrame({
    required this.code,
    required this.token,
    required this.id,
    required this.from,
    required this.index,
    required this.total,
    required this.part,
  });

  final String code;
  final String token;
  final String id;
  final String from;
  final int index;
  final int total;
  final String part;

  bool get isSingle => total == 1;
}

/// 重组完成的一条聊天消息。
class ChatPacket {
  const ChatPacket({
    required this.code,
    required this.token,
    required this.id,
    required this.from,
    required this.text,
  });

  final String code;
  final String token;
  final String id;
  final String from;
  final String text;
}

/// 编码结果：分片帧 + 实际文本（可能被截断）+ 是否发生截断。
class ChatFrameBatch {
  const ChatFrameBatch({
    required this.frames,
    required this.text,
    required this.truncated,
  });

  final List<List<int>> frames;
  final String text;
  final bool truncated;
}

/// 文本校验 / 截断后的结果：实际发送文本与是否被截断。
class NormalizedChatText {
  const NormalizedChatText({required this.text, required this.truncated});

  final String text;
  final bool truncated;
}

({List<int> runes, bool truncated}) _normalizeChatRunes(
  String text,
  ChatLimits limits, {
  required bool truncate,
}) {
  final runes = text.replaceAll('\r\n', '\n').trim().runes.toList();
  if (_utf8LengthOfRunes(runes) > limits.maxUtf8Bytes ||
      runes.length > limits.maxChars) {
    if (!truncate) throw ChatTooLongException(limits);
    final capped = <int>[];
    var bytes = 0;
    for (final rune in runes) {
      final runeBytes = _runeUtf8Bytes(rune);
      if (capped.length >= limits.maxChars ||
          bytes + runeBytes > limits.maxUtf8Bytes) {
        break;
      }
      capped.add(rune);
      bytes += runeBytes;
    }
    return (runes: capped, truncated: true);
  }
  return (runes: runes, truncated: false);
}

/// 只校验并按 [limits] 截断 / 规整文本，不构造 JSON 分片帧。
///
/// 发送前校验或只关心实际发送文本时使用，避免为了拿文本而完整编码一遍分片。
NormalizedChatText normalizeChatText(
  String text,
  ChatLimits limits, {
  bool truncate = false,
}) {
  final normalized = _normalizeChatRunes(text, limits, truncate: truncate);
  if (normalized.runes.isEmpty) {
    throw const FormatException('聊天内容不能为空');
  }
  return NormalizedChatText(
    text: String.fromCharCodes(normalized.runes),
    truncated: normalized.truncated,
  );
}

/// 按 [limits] 把文本切成若干 JSON 帧；超长时：
/// - [truncate] 为 true（蓝牙通道）→ 截断到上限并标记 `truncated`；
/// - [truncate] 为 false（局域网通道）→ 抛出 [ChatTooLongException]。
ChatFrameBatch encodeChatFrames({
  required String code,
  required String token,
  required String id,
  required String from,
  required String text,
  required ChatLimits limits,
  bool truncate = false,
}) {
  final normalizedCode = RoomCode.normalize(code);
  final normalized = _normalizeChatRunes(text, limits, truncate: truncate);
  final selected = normalized.runes;
  final truncated = normalized.truncated;
  if (selected.isEmpty) {
    throw const FormatException('聊天内容不能为空');
  }
  final safeFrom = from.trim().isEmpty
      ? '跑友'
      : (from.trim().length > 40 ? from.trim().substring(0, 40) : from.trim());

  List<int> encodeFrame(int index, int total, String part) => utf8.encode(
    jsonEncode(<String, dynamic>{
      'app': lanChatAppId,
      'v': lanChatVersion,
      'type': 'chat',
      'code': normalizedCode,
      'token': token,
      'id': id,
      'from': safeFrom,
      'i': index,
      'n': total,
      'p': part,
    }),
  );

  // 先估算单帧可容纳的字符数：按最坏 4 字节 / 字符留出 JSON 头尾空间。
  final overhead = encodeFrame(999, 999, '').length;
  final bodyBudget = (limits.maxFrameBytes - overhead).clamp(16, 4096);
  final chunks = <String>[];
  var current = StringBuffer();
  var currentBytes = 0;
  for (final rune in selected) {
    final size = _runeUtf8Bytes(rune);
    if (current.isNotEmpty && currentBytes + size > bodyBudget) {
      chunks.add(current.toString());
      current = StringBuffer();
      currentBytes = 0;
    }
    current.writeCharCode(rune);
    currentBytes += size;
  }
  if (current.isNotEmpty) chunks.add(current.toString());

  final total = chunks.length;
  final frames = <List<int>>[];
  for (var i = 0; i < total; i++) {
    var frame = encodeFrame(i, total, chunks[i]);
    // 极端情况下（from 很长）仍超帧上限时，逐字裁短当前分片。
    if (frame.length > limits.maxFrameBytes) {
      var part = chunks[i];
      while (part.isNotEmpty &&
          encodeFrame(i, total, part).length > limits.maxFrameBytes) {
        part = String.fromCharCodes(part.runes.toList()..removeLast());
      }
      chunks[i] = part;
      frame = encodeFrame(i, total, part);
    }
    frames.add(frame);
  }
  return ChatFrameBatch(
    frames: frames,
    text: String.fromCharCodes(selected),
    truncated: truncated,
  );
}

/// 按 Unicode 码点计算 UTF-8 字节数，避免为每个字符分配临时字符串与字节列表。
int _runeUtf8Bytes(int rune) {
  if (rune <= 0x7F) return 1;
  if (rune <= 0x7FF) return 2;
  if (rune <= 0xFFFF) return 3;
  return 4;
}

int _utf8LengthOfRunes(List<int> runes) {
  var bytes = 0;
  for (final rune in runes) {
    bytes += _runeUtf8Bytes(rune);
  }
  return bytes;
}

const String lanChatAppId = 'campus_run_match';
const int lanChatVersion = 1;

final RegExp _chatTokenPattern = RegExp(r'^[A-Za-z0-9_-]{8,64}$');
final RegExp _chatIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,48}$');

/// 解析一帧聊天数据；非法 / 超长 / 字段缺失返回 null。
ChatFrame? decodeChatFrame(List<int> bytes) {
  if (bytes.isEmpty || bytes.length > 1200) return null;
  final Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(bytes));
  } catch (_) {
    return null;
  }
  if (decoded is! Map<String, dynamic>) return null;
  if (decoded['app'] != lanChatAppId || decoded['v'] != lanChatVersion) {
    return null;
  }
  if (decoded['type'] != 'chat') return null;
  final codeRaw = decoded['code'];
  final token = decoded['token'];
  final id = decoded['id'];
  final from = decoded['from'];
  final index = decoded['i'];
  final total = decoded['n'];
  final part = decoded['p'];
  if (codeRaw is! String ||
      token is! String ||
      id is! String ||
      from is! String ||
      index is! int ||
      total is! int ||
      part is! String) {
    return null;
  }
  final code = RoomCode.normalize(codeRaw);
  if (!RoomCode.isValid(code)) return null;
  if (!_chatTokenPattern.hasMatch(token)) return null;
  if (!_chatIdPattern.hasMatch(id)) return null;
  if (from.trim().isEmpty || from.length > 40) return null;
  if (total < 1 || total > 8 || index < 0 || index >= total) return null;
  if (part.isEmpty) return null;
  return ChatFrame(
    code: code,
    token: token,
    id: id,
    from: from,
    index: index,
    total: total,
    part: part,
  );
}

/// 分片重组器：按消息 id 缓存分片，凑齐后返回完整 [ChatPacket]。
class ChatReassembler {
  ChatReassembler({this.ttl = const Duration(seconds: 30)});

  final Duration ttl;
  final Map<String, _PendingChat> _pending = <String, _PendingChat>{};
  final Map<String, DateTime> _delivered = <String, DateTime>{};

  /// 已重组过的消息 id 去重窗口，防止重发 / 转发环路产生重复气泡。
  static const int maxDelivered = 256;

  /// 加入一帧；未凑齐返回 null，凑齐返回完整消息；非法丢失分片返回 null 并清理。
  ChatPacket? add(ChatFrame frame, {DateTime? now}) {
    final at = now ?? DateTime.now();
    _evict(at);
    final key = '${frame.token}:${frame.id}';
    if (_delivered.containsKey(key)) return null;
    var entry = _pending[key];
    if (entry == null || entry.total != frame.total) {
      entry = _PendingChat(total: frame.total, at: at);
      _pending[key] = entry;
    }
    entry.parts[frame.index] = frame.part;
    entry.at = at;
    if (entry.parts.length < frame.total) return null;
    _pending.remove(key);
    final buffer = StringBuffer();
    for (var i = 0; i < frame.total; i++) {
      final part = entry.parts[i];
      if (part == null) return null;
      buffer.write(part);
    }
    _delivered[key] = at;
    if (_delivered.length > maxDelivered) {
      final oldest = _delivered.keys.first;
      _delivered.remove(oldest);
    }
    return ChatPacket(
      code: frame.code,
      token: frame.token,
      id: frame.id,
      from: frame.from,
      text: buffer.toString(),
    );
  }

  void clearToken(String token) {
    _pending.removeWhere((key, _) => key.startsWith('$token:'));
  }

  void clear() {
    _pending.clear();
    _delivered.clear();
  }

  void _evict(DateTime now) {
    _pending.removeWhere((_, entry) => now.difference(entry.at) > ttl);
  }
}

class _PendingChat {
  _PendingChat({required this.total, required this.at});

  final int total;
  DateTime at;
  final Map<int, String> parts = <int, String>{};
}

/// 会话内展示的一条聊天消息（不持久化、不上传）。
class RoomChatMessage {
  const RoomChatMessage({
    required this.id,
    required this.from,
    required this.text,
    required this.at,
    this.mine = false,
    this.truncated = false,
    this.hint,
  });

  final String id;
  final String from;
  final String text;
  final DateTime at;
  final bool mine;

  /// 是否因所在通道单包限制被截断。
  final bool truncated;

  /// 截断 / 超长提示文案。
  final String? hint;
}

/// 发送聊天消息的结果。
class ChatSendResult {
  const ChatSendResult({
    required this.ok,
    this.message,
    this.truncated = false,
    this.hint,
  });

  const ChatSendResult.failure(this.hint)
    : ok = false,
      message = null,
      truncated = false;

  final bool ok;
  final RoomChatMessage? message;
  final bool truncated;
  final String? hint;
}

/// 生成消息 id（无需 uuid 依赖：时间戳 + 计数）。
String newChatMessageId([DateTime? now]) {
  final micros = (now ?? DateTime.now()).microsecondsSinceEpoch;
  _chatSeq = (_chatSeq + 1) % 100000;
  return 'm${micros.toRadixString(36)}x${_chatSeq.toRadixString(36)}';
}

int _chatSeq = 0;
