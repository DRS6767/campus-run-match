import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import '../domain/ble_room_protocol.dart';
import '../domain/lan_room_protocol.dart';
import '../domain/room_chat.dart';
import '../domain/run_room.dart';

/// 房主房间聊天中枢：只在当前会话内保留消息与待发队列，不落盘、不上传。
class RoomChatHub {
  RoomChatHub({
    required this.roomCode,
    required this.hostName,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final String roomCode;
  String hostName;
  final DateTime Function() _clock;
  final ChatReassembler _reassembler = ChatReassembler();
  final StreamController<RoomChatMessage> _controller =
      StreamController<RoomChatMessage>.broadcast();
  final List<RoomChatMessage> _history = <RoomChatMessage>[];
  final Map<String, List<ChatPacket>> _outbox = <String, List<ChatPacket>>{};

  Stream<RoomChatMessage> get messages => _controller.stream;

  /// 只读视图（同一底层列表），避免每次访问都复制整份历史。
  List<RoomChatMessage>? _historyView;
  List<RoomChatMessage> get history =>
      _historyView ??= UnmodifiableListView<RoomChatMessage>(_history);

  /// 房主发送消息：写入会话历史、通知本机界面，并排队发给所有已加入成员。
  ChatSendResult postHostMessage(
    String rawText, {
    ChatLimits limits = ChatLimits.lan,
    Iterable<String> recipientTokens = const <String>[],
  }) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      return const ChatSendResult.failure('消息不能为空');
    }
    // 先用通道限制校验 / 截断：蓝牙通道超长会截断并提示。
    final batch = _normalize(trimmed, limits);
    if (batch == null) return const ChatSendResult.failure('消息过长，请分段发送');
    final id = newChatMessageId(_clock());
    final message = RoomChatMessage(
      id: id,
      from: hostName,
      text: batch.text,
      at: _clock(),
      mine: true,
      truncated: batch.truncated,
      hint: batch.truncated
          ? '${limits.transportLabel}单条最多 ${limits.maxChars} 字，已截断发送。'
          : null,
    );
    _history.add(message);
    if (!_controller.isClosed) _controller.add(message);
    final packet = ChatPacket(
      code: roomCode,
      token: 'host-owner',
      id: id,
      from: hostName,
      text: batch.text,
    );
    for (final token in recipientTokens) {
      _enqueue(token, packet);
    }
    return ChatSendResult(
      ok: true,
      message: message,
      truncated: batch.truncated,
      hint: message.hint,
    );
  }

  /// 房主收到某个已加入成员的一条聊天分片；凑齐后广播给其他成员。
  ChatPacket? receiveMemberFrame(String senderToken, ChatFrame frame) {
    if (frame.code != roomCode) return null;
    if (frame.token != senderToken) return null;
    final packet = _reassembler.add(frame, now: _clock());
    if (packet == null) return null;
    final message = RoomChatMessage(
      id: packet.id,
      from: packet.from,
      text: packet.text,
      at: _clock(),
      mine: false,
    );
    _history.add(message);
    if (!_controller.isClosed) _controller.add(message);
    _outbox.forEach((token, queue) {
      if (token == senderToken) return;
      queue.add(packet);
    });
    return packet;
  }

  void registerMember(String token) => _outbox.putIfAbsent(token, () => []);

  void removeMember(String token) {
    _outbox.remove(token);
    _reassembler.clearToken(token);
  }

  /// 蓝牙通道：取出该成员待收的聊天帧（base64），按单次 ack 字节预算裁剪。
  /// 单次 ack 必须能完整重组成一条消息；放不下时截断文本并保留提示。
  List<String> drainMemberFrames(
    String token, {
    ChatLimits limits = ChatLimits.ble,
    int maxEncodedChars = 460,
  }) {
    final queue = _outbox[token];
    if (queue == null || queue.isEmpty) return const <String>[];
    final packet = queue.removeAt(0);
    List<String> encode(String text) {
      final batch = encodeChatFrames(
        code: roomCode,
        token: token,
        id: packet.id,
        from: packet.from,
        text: text,
        limits: limits,
        truncate: true,
      );
      return <String>[for (final frame in batch.frames) base64Encode(frame)];
    }

    int costOf(List<String> encoded) =>
        encoded.fold<int>(0, (sum, item) => sum + item.length + 4);

    var text = packet.text;
    var encoded = encode(text);
    if (costOf(encoded) > maxEncodedChars) {
      final runes = text.runes.toList();
      var keep = runes.length;
      while (keep > 1) {
        keep -= 1;
        text = String.fromCharCodes(runes.take(keep));
        encoded = encode(text);
        if (costOf(encoded) <= maxEncodedChars) break;
      }
    }
    return encoded;
  }

  void _enqueue(String token, ChatPacket packet) {
    _outbox.putIfAbsent(token, () => []).add(packet);
  }

  /// 校验 / 截断文本；返回 null 表示不可发送。只规整文本，不构造分片帧。
  static NormalizedChatText? _normalize(String text, ChatLimits limits) {
    try {
      return normalizeChatText(
        text,
        limits,
        truncate: limits == ChatLimits.ble,
      );
    } on ChatTooLongException {
      return null;
    } catch (_) {
      return null;
    }
  }

  void dispose() {
    _reassembler.clear();
    _outbox.clear();
    if (!_controller.isClosed) _controller.close();
  }
}

/// 房主侧待审批申请人。
class RoomApplicant {
  const RoomApplicant({
    required this.token,
    required this.profile,
    required this.requestedAt,
    required this.status,
  });

  final String token;

  /// 申请人授权展示的资料摘要。
  final Map<String, String> profile;
  final DateTime requestedAt;

  /// pending / rejected / expired。
  final String status;
}

/// 成员（或待审批申请人）的局域网端点，用于聊天室直连转发。
class LanPeerEndpoint {
  const LanPeerEndpoint({
    required this.token,
    required this.address,
    required this.port,
  });

  final String token;
  final InternetAddress address;
  final int port;
}

/// 房主本地共享会话：局域网（UDP）与蓝牙（BLE）广播共用同一份成员状态。
///
/// - 成员以匿名随机 token 标识（不采集设备 ID），默认 45 秒租约；
/// - 成员端在房间详情页前台每 15 秒续期一次，房主收到同 token 的 join 视为续期；
/// - 当 [requireApproval] 为 true（App 实际流程）时：新加入申请先进入待审批队列，
///   房主同意后成员才计入人数；拒绝 / 过期会通过 join_ack 的 reason 返回；
/// - 房主每隔一段时间清理过期成员与过期申请，保证人数自动回落。
class LocalRoomHostSession {
  LocalRoomHostSession({
    required RunRoom room,
    required this.campusName,
    DateTime Function()? clock,
    this.lease = const Duration(seconds: 45),
    this.pendingTtl = const Duration(seconds: 120),
    this.requireApproval = false,
    Map<String, String> hostSummary = const <String, String>{},
    this.onRoomChanged,
    this.onApplicantsChanged,
  }) : _clock = clock ?? DateTime.now,
       _room = room,
       _baseCount = room.joinedCount.clamp(1, room.maxMembers),
       _hostSummary = Map<String, String>.unmodifiable(hostSummary) {
    chat = RoomChatHub(
      roomCode: room.code,
      hostName: _hostSummary['nickname']?.trim().isNotEmpty == true
          ? _hostSummary['nickname']!.trim()
          : (_hostSummary['username']?.trim().isNotEmpty == true
                ? _hostSummary['username']!.trim()
                : '房主'),
      clock: _clock,
    );
  }

  final String campusName;
  final Duration lease;
  final Duration pendingTtl;
  final bool requireApproval;
  final DateTime Function() _clock;
  final void Function(RunRoom room)? onRoomChanged;
  final void Function()? onApplicantsChanged;
  Map<String, String> _hostSummary;

  late final RoomChatHub chat;

  RunRoom _room;
  final int _baseCount;
  final Map<String, _Member> _members = <String, _Member>{};
  final Map<String, _ApplicantState> _applicants = <String, _ApplicantState>{};
  List<RoomApplicant>? _applicantsCache;
  Timer? _sweepTimer;
  bool _disposed = false;
  bool _started = false;

  RunRoom get room => _room;

  Map<String, String> get hostSummary => _hostSummary;

  /// 本机资料加载完成后更新房主展示摘要（下一次 offer 生效）。
  void updateHostSummary(Map<String, String> summary) {
    if (_disposed) return;
    _hostSummary = Map<String, String>.unmodifiable(summary);
    _invalidateOfferPayloads();
    chat.hostName = _hostSummary['nickname']?.trim().isNotEmpty == true
        ? _hostSummary['nickname']!.trim()
        : (_hostSummary['username']?.trim().isNotEmpty == true
              ? _hostSummary['username']!.trim()
              : '房主');
  }

  int get memberCount =>
      (_baseCount + _members.length).clamp(1, _room.maxMembers);

  /// 当前待审批 / 最近被拒绝或过期的申请人列表（供房主界面展示）。
  ///
  /// 申请状态变化时失效重算；页面因其它状态（房间编辑、复制房间码等）重建
  /// 时复用同一份已排序只读列表，避免重复构造与排序。
  List<RoomApplicant> get applicants {
    final cached = _applicantsCache;
    if (cached != null) return cached;
    final list = _applicants.values
        .map(
          (item) => RoomApplicant(
            token: item.token,
            profile: Map<String, String>.unmodifiable(item.profile),
            requestedAt: item.requestedAt,
            status: item.status,
          ),
        )
        .toList();
    list.sort((a, b) => b.requestedAt.compareTo(a.requestedAt));
    final result = List<RoomApplicant>.unmodifiable(list);
    _applicantsCache = result;
    return result;
  }

  List<RoomApplicant> get pendingApplicants =>
      applicants.where((item) => item.status == 'pending').toList();

  bool isMember(String token) => _members.containsKey(token);

  Map<String, String> profileOf(String token) =>
      _members[token]?.profile ?? _applicants[token]?.profile ?? const {};

  String displayNameOf(String token) {
    final profile = profileOf(token);
    final nickname = profile['nickname']?.trim();
    if (nickname != null && nickname.isNotEmpty) return nickname;
    final username = profile['username']?.trim();
    if (username != null && username.isNotEmpty) return username;
    return '跑友';
  }

  /// 成员 token / 端点列表缓存：成员增删、续期换端点时失效；
  /// 聊天转发与房主发送直接复用同一份只读集合，不再每次遍历重建。
  Set<String>? _memberTokensCache;
  List<LanPeerEndpoint>? _memberEndpointsCache;

  void _invalidateMemberCaches() {
    _memberTokensCache = null;
    _memberEndpointsCache = null;
  }

  void _invalidateMemberEndpointCache() {
    _memberEndpointsCache = null;
  }

  Set<String> get memberTokens =>
      _memberTokensCache ??= Set<String>.unmodifiable(_members.keys);

  List<LanPeerEndpoint> get memberEndpoints =>
      _memberEndpointsCache ??= List<LanPeerEndpoint>.unmodifiable([
        for (final entry in _members.values)
          if (entry.address != null && entry.port != null)
            LanPeerEndpoint(
              token: entry.token,
              address: entry.address!,
              port: entry.port!,
            ),
      ]);

  final Map<String, List<int>> _membershipEpoch = <String, List<int>>{};

  /// 记录成员聊天监听端点（成员启动聊天服务后主动上报）。
  void updateEndpoint(String token, InternetAddress address, int port) {
    final member = _members[token];
    if (member == null) return;
    if (member.address?.address == address.address && member.port == port) {
      return;
    }
    member.address = address;
    member.port = port;
    _invalidateMemberEndpointCache();
  }

  void startSweeping() {
    if (_started || _disposed) return;
    _started = true;
    final intervalMs = (lease.inMilliseconds ~/ 3).clamp(1000, 15000);
    _sweepTimer = Timer.periodic(
      Duration(milliseconds: intervalMs),
      (_) => sweep(),
    );
  }

  /// 当前 offer 载荷（人数 / 备注变化后重新编码即可让附近设备读到最新值）。
  /// 局域网里可能同时有多个探测，内容不变时复用同一份字节，避免重复 JSON 编码。
  List<int>? _offerPayloadCache;
  List<int>? _bleOfferPayloadCache;
  List<int> offerPayload() => _offerPayloadCache ??= encodeLanOffer(
    room: _room,
    campusName: campusName,
    summary: _hostSummary,
  );

  List<int> bleOfferPayload() => _bleOfferPayloadCache ??= encodeBleRoomOffer(
    room: _room,
    campusName: campusName,
    summary: _hostSummary,
  );

  void _invalidateOfferPayloads() {
    _offerPayloadCache = null;
    _bleOfferPayloadCache = null;
  }

  bool get _expired => _room.isExpiredAt(_clock());

  /// 房主编辑房间后同步最新房间信息（备注等），下一次 offer 立即生效。
  void updateRoom(RunRoom updated) {
    if (_disposed) return;
    final count = memberCount;
    _room = updated.copyWith(joinedCount: count);
    _invalidateOfferPayloads();
    onRoomChanged?.call(_room);
  }

  LanJoinAck handleJoin(
    String token, {
    Map<String, String> profile = const <String, String>{},
    InternetAddress? address,
    int? port,
  }) {
    if (!isValidLanToken(token)) {
      return _ack(accepted: false, reason: 'invalid');
    }
    if (_expired) {
      return _ack(accepted: false, reason: 'expired');
    }
    final now = _clock();
    final existing = _members[token];
    if (existing != null) {
      existing.lastSeen = now;
      if (profile.isNotEmpty) {
        existing.profile = Map<String, String>.of(profile);
      }
      var endpointChanged = false;
      if (address != null && existing.address?.address != address.address) {
        existing.address = address;
        endpointChanged = true;
      }
      if (port != null && existing.port != port) {
        existing.port = port;
        endpointChanged = true;
      }
      if (endpointChanged) _invalidateMemberEndpointCache();
      _syncCount();
      return _ack(accepted: true);
    }
    if (memberCount >= _room.maxMembers) {
      return _ack(accepted: false, reason: 'full');
    }
    if (!requireApproval) {
      _members[token] = _Member(
        token: token,
        lastSeen: now,
        profile: Map<String, String>.of(profile),
        address: address,
        port: port,
      );
      _invalidateMemberCaches();
      chat.registerMember(token);
      _syncCount();
      return _ack(accepted: true);
    }
    final applicant = _applicants[token];
    if (applicant != null && applicant.status == 'rejected') {
      if (now.difference(applicant.requestedAt) > pendingTtl) {
        _applicants.remove(token);
        _applicantsCache = null;
      } else {
        return _ack(accepted: false, reason: 'rejected');
      }
    }
    if (applicant != null && applicant.status == 'expired') {
      // 过期结果至少回传一次，让申请人看到「申请已过期」提示；超过 2 倍 TTL 后由 sweep 清理，可重新申请。
      return _ack(accepted: false, reason: 'expired');
    }
    if (applicant != null && applicant.status == 'pending') {
      applicant.lastSeen = now;
      if (profile.isNotEmpty) {
        applicant.profile = Map<String, String>.of(profile);
      }
      if (address != null) applicant.address = address;
      if (port != null) applicant.port = port;
      return _ack(accepted: false, reason: 'pending');
    }
    _applicants[token] = _ApplicantState(
      token: token,
      requestedAt: now,
      lastSeen: now,
      profile: Map<String, String>.of(profile),
      address: address,
      port: port,
      status: 'pending',
    );
    _notifyApplicants();
    return _ack(accepted: false, reason: 'pending');
  }

  /// 房主同意某个申请：立即加入成员并计入人数，申请人下次轮询即收到 accepted。
  bool approve(String token) {
    final applicant = _applicants[token];
    if (applicant == null || applicant.status != 'pending') return false;
    if (_expired) {
      applicant.status = 'expired';
      _notifyApplicants();
      return false;
    }
    if (memberCount >= _room.maxMembers) return false;
    _applicants.remove(token);
    _applicantsCache = null;
    _members[token] = _Member(
      token: token,
      lastSeen: _clock(),
      profile: Map<String, String>.of(applicant.profile),
      address: applicant.address,
      port: applicant.port,
    );
    _invalidateMemberCaches();
    chat.registerMember(token);
    _syncCount();
    _notifyApplicants();
    return true;
  }

  /// 房主拒绝某个申请：申请人下次轮询收到 rejected 提示。
  bool reject(String token) {
    final applicant = _applicants[token];
    if (applicant == null || applicant.status != 'pending') return false;
    applicant.status = 'rejected';
    applicant.requestedAt = _clock();
    _notifyApplicants();
    return true;
  }

  LanJoinAck handleLeave(String token) {
    if (!isValidLanToken(token)) {
      return _ack(accepted: false, reason: 'invalid');
    }
    if (_members.remove(token) != null) _invalidateMemberCaches();
    _applicants.remove(token);
    chat.removeMember(token);
    _syncCount();
    _notifyApplicants();
    return _ack(accepted: true);
  }

  /// 清理超过租约未续期的成员，以及超时未处理的申请。
  void sweep() {
    if (_disposed) return;
    final now = _clock();
    var applicantsChanged = false;
    final expiredMembers = <String>[];
    _members.forEach((token, member) {
      if (now.difference(member.lastSeen) > lease) expiredMembers.add(token);
    });
    for (final token in expiredMembers) {
      _members.remove(token);
      chat.removeMember(token);
    }
    if (expiredMembers.isNotEmpty) _invalidateMemberCaches();
    _applicants.forEach((_, applicant) {
      if (applicant.status == 'pending' &&
          now.difference(applicant.lastSeen) > pendingTtl) {
        applicant.status = 'expired';
        applicantsChanged = true;
      } else if (applicant.status != 'pending' &&
          now.difference(applicant.requestedAt) > pendingTtl) {
        // 过期的拒绝记录交由下次 handleJoin 清理。
      }
    });
    final applicantCountBefore = _applicants.length;
    _applicants.removeWhere(
      (_, applicant) =>
          applicant.status == 'expired' &&
          now.difference(applicant.lastSeen) > pendingTtl * 2,
    );
    if (expiredMembers.isNotEmpty) _syncCount();
    if (applicantsChanged || _applicants.length != applicantCountBefore) {
      _notifyApplicants();
    }
  }

  void _notifyApplicants() {
    _applicantsCache = null;
    if (!_disposed) onApplicantsChanged?.call();
  }

  void _syncCount() {
    _invalidateOfferPayloads();
    final count = memberCount;
    if (count == _room.joinedCount) return;
    _room = _room.copyWith(joinedCount: count);
    final callback = onRoomChanged;
    if (callback != null) callback(_room);
  }

  LanJoinAck _ack({required bool accepted, String? reason}) => LanJoinAck(
    code: _room.code,
    accepted: accepted,
    reason: reason,
    joinedCount: _room.joinedCount,
    maxMembers: _room.maxMembers,
  );

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _sweepTimer?.cancel();
    _sweepTimer = null;
    chat.dispose();
    _membershipEpoch.clear();
  }
}

class _Member {
  _Member({
    required this.token,
    required this.lastSeen,
    required this.profile,
    this.address,
    this.port,
  });

  final String token;
  DateTime lastSeen;
  Map<String, String> profile;
  InternetAddress? address;
  int? port;
}

class _ApplicantState {
  _ApplicantState({
    required this.token,
    required this.requestedAt,
    required this.lastSeen,
    required this.profile,
    this.address,
    this.port,
    required this.status,
  });

  final String token;
  DateTime requestedAt;
  DateTime lastSeen;
  Map<String, String> profile;
  InternetAddress? address;
  int? port;
  String status;
}
