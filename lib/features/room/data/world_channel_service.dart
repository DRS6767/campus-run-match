import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../profile/data/profile_store.dart';
import '../domain/lan_room_protocol.dart' show isValidLanToken;
import '../domain/run_room.dart';
import '../domain/world_channel.dart';
import 'lan_transport.dart';
import 'local_room_host.dart';

class _WorldPeer {
  _WorldPeer({
    required this.id,
    required this.name,
    required this.lastSeen,
    required this.hop,
  });

  final String id;
  String name;
  DateTime lastSeen;
  int hop;
}

class _WorldHostBinding {
  const _WorldHostBinding({
    required this.session,
    required this.campusName,
    this.hostAddress,
    this.hostPort,
  });

  final LocalRoomHostSession session;
  final String campusName;
  final String? hostAddress;
  final int? hostPort;
}

class _WorldMembership {
  const _WorldMembership({required this.token});

  final String token;
}

/// 本地「世界频道」：启动 App 即自动加入，同一局域网内的所有设备共用一个公共频道；
/// 广播包带跳数限制，由在线设备逐跳转发，让不能直接互通的两端也能通过中间设备连上。
/// 频道内可发文字、发自己的房间卡片；点房间卡片会通过多跳链路向房主发送加入申请，
/// 房主在房间详情页「加入申请」里同意后，申请人自动成为房间成员。
class WorldChannelService extends ChangeNotifier {
  WorldChannelService({
    this.port = worldChannelPort,
    this.transportFactory = UdpLanTransport.bind,
    DateTime Function()? clock,
    Future<Map<String, String>> Function()? profileProvider,
    String Function()? idGenerator,
    this.presenceInterval = const Duration(milliseconds: 2500),
    this.sweepInterval = const Duration(seconds: 2),
    this.relayDelay = const Duration(milliseconds: 18),
    this.requestTimeout = const Duration(seconds: 3),
    this.membershipRefreshInterval = const Duration(seconds: 12),
  }) : _clock = clock ?? DateTime.now,
       _profileProvider =
           profileProvider ?? const ProfileStore().visibleSummary,
       _idGenerator =
           idGenerator ?? (() => 'w_${const Uuid().v4().replaceAll('-', '')}') {
    selfId = _idGenerator();
  }

  static final InternetAddress _broadcastAddress = InternetAddress(
    '255.255.255.255',
  );

  final int port;
  final LanTransportFactory transportFactory;
  final DateTime Function() _clock;
  final Future<Map<String, String>> Function() _profileProvider;
  final String Function() _idGenerator;
  final Duration presenceInterval;
  final Duration sweepInterval;
  final Duration relayDelay;
  final Duration requestTimeout;
  final Duration membershipRefreshInterval;

  /// 本机匿名会话 ID（每次启动重新生成，不采集真实设备标识）。
  late final String selfId;

  String _selfName = '跑友';
  Map<String, String> _profileSummary = const <String, String>{};
  String get selfName => _selfName;

  LanTransport? _transport;
  StreamSubscription<LanDatagram>? _subscription;
  Future<void>? _starting;
  bool _started = false;
  bool _disposed = false;
  String? _lastError;
  String? get lastError => _lastError;

  final List<WorldChannelMessage> _messages = <WorldChannelMessage>[];
  List<WorldChannelMessage>? _messagesView;
  final Set<String> _messageIds = <String>{};
  final List<WorldPacket> _recentPackets = <WorldPacket>[];
  final Map<String, DateTime> _seen = <String, DateTime>{};
  final Map<String, _WorldPeer> _peers = <String, _WorldPeer>{};
  final Map<String, DateTime> _peerSyncAt = <String, DateTime>{};
  final Map<String, _WorldHostBinding> _hosts = <String, _WorldHostBinding>{};
  final Map<String, Completer<WorldJoinAck?>> _pendingAcks =
      <String, Completer<WorldJoinAck?>>{};
  final Map<String, _WorldMembership> _memberships =
      <String, _WorldMembership>{};

  Timer? _presenceTimer;
  Timer? _sweepTimer;
  Timer? _membershipTimer;
  Timer? _profileTimer;

  bool get isRunning => _started && _transport != null;

  List<WorldChannelMessage> get messages =>
      _messagesView ??= UnmodifiableListView<WorldChannelMessage>(_messages);

  Iterable<_WorldPeer> get _onlinePeers {
    final deadline = _clock().subtract(worldPresenceTtl);
    return _peers.values.where((peer) => peer.lastSeen.isAfter(deadline));
  }

  /// 频道在线人数（含自己）。
  int get onlineCount => 1 + _onlinePeers.length;

  /// 通过至少一台中间设备连上的在线人数。
  int get relayedPeerCount => _onlinePeers.where((peer) => peer.hop > 0).length;

  int get directPeerCount => _onlinePeers.where((peer) => peer.hop == 0).length;

  bool isHostingRoom(String code) => _hosts.containsKey(code);

  Future<void> start() async {
    if (_disposed || _started) return;
    final running = _starting;
    if (running != null) return running;
    final future = _doStart();
    _starting = future;
    try {
      await future;
    } finally {
      if (identical(_starting, future)) _starting = null;
    }
  }

  Future<void> _doStart() async {
    await _refreshProfile();
    if (_disposed) return;
    LanTransport? transport;
    try {
      transport = await transportFactory(port);
    } catch (_) {
      _lastError = '世界频道启动失败：请检查 Wi-Fi 或热点连接后重试。';
      _notify();
      return;
    }
    if (_disposed) {
      await transport.close();
      return;
    }
    _transport = transport;
    _started = true;
    _lastError = null;
    try {
      transport.setBroadcastEnabled(true);
    } catch (_) {
      // 某些设备暂时不允许广播时仍可接收，后续发送会静默失败。
    }
    _subscription = transport.datagrams.listen(_onDatagram, onError: (_) {});
    _presenceTimer = Timer.periodic(presenceInterval, (_) {
      _sendPresence();
    });
    _sweepTimer = Timer.periodic(sweepInterval, (_) => _sweep());
    _membershipTimer = Timer.periodic(membershipRefreshInterval, (_) {
      _refreshMemberships();
    });
    // App 启动时资料可能还没从本地读完，读到昵称后下一次心跳即带上正确名字。
    _profileTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_profileSummary.isEmpty) unawaited(_refreshProfile());
    });
    _sendPresence();
    _notify();
  }

  Future<void> _refreshProfile() async {
    try {
      final summary = await _profileProvider();
      if (_disposed) return;
      _profileSummary = Map<String, String>.unmodifiable(summary);
      final nickname = summary['nickname']?.trim();
      final username = summary['username']?.trim();
      final raw = (nickname != null && nickname.isNotEmpty)
          ? nickname
          : (username != null && username.isNotEmpty ? username : '跑友');
      final runes = raw.runes.take(24);
      _selfName = String.fromCharCodes(runes);
    } catch (_) {
      // 读取资料失败时使用默认昵称，不阻塞频道启动。
    }
  }

  /// 发送文字到世界频道。
  WorldPostResult sendChat(String raw) {
    if (!isRunning) {
      return const WorldPostResult.failure('世界频道尚未启动，请检查 Wi-Fi 后重试。');
    }
    final text = raw.trim();
    if (text.isEmpty) return const WorldPostResult.failure('消息不能为空');
    if (text.runes.length > worldTextMaxChars) {
      return WorldPostResult.failure('单条最多 $worldTextMaxChars 字，请精简后再发。');
    }
    final packet = WorldPacket(
      id: _newPacketId(),
      fromId: selfId,
      from: _selfName,
      kind: WorldPacketKind.chat,
      at: _clock(),
      text: text,
    );
    _recordLocalMessage(
      packet,
      WorldChannelMessage(
        packetId: packet.id,
        fromId: selfId,
        fromName: _selfName,
        at: packet.at,
        mine: true,
        hop: 0,
        text: text,
      ),
    );
    _broadcast(packet);
    return const WorldPostResult.ok();
  }

  /// 把自己当前作为房主的房间发到世界频道，别人点卡片即可申请加入。
  WorldPostResult publishRoom({
    required RunRoom room,
    required String campusName,
    String? hostName,
    Map<String, String> hostSummary = const <String, String>{},
    String? hostAddress,
    int? hostPort,
    int? joinedCount,
  }) {
    if (!isRunning) {
      return const WorldPostResult.failure('世界频道尚未启动，请检查 Wi-Fi 后重试。');
    }
    if (room.isExpiredAt(_clock())) {
      return const WorldPostResult.failure('房间已过期，无法发布到世界频道。');
    }
    final count = (joinedCount ?? room.joinedCount).clamp(1, room.maxMembers);
    final invite = WorldRoomInvite(
      code: room.code,
      campusId: room.campusId,
      campusName: campusName,
      spotId: room.spotId,
      spotName: room.spotName,
      startAt: room.startAt,
      expiresAt: room.expiresAt,
      maxMembers: room.maxMembers,
      joinedCount: count,
      note: room.note,
      paceText: room.paceText,
      distanceKm: room.distanceKm,
      hostName: (hostName ?? _selfName).trim(),
      hostSummary: Map<String, String>.unmodifiable(hostSummary),
      hostAddress: hostAddress,
      hostPort: hostPort,
    );
    final packet = WorldPacket(
      id: _newPacketId(),
      fromId: selfId,
      from: _selfName,
      kind: WorldPacketKind.room,
      at: _clock(),
      text: invite.displayTitle,
      invite: invite,
    );
    Uint8List? encoded;
    try {
      encoded = encodeWorldPacket(packet);
    } catch (_) {
      return const WorldPostResult.failure('房间资料过长，暂无法发到世界频道。');
    }
    _recordLocalMessage(
      packet,
      WorldChannelMessage(
        packetId: packet.id,
        fromId: selfId,
        fromName: _selfName,
        at: packet.at,
        mine: true,
        hop: 0,
        text: invite.displayTitle,
        invite: invite,
      ),
    );
    _sendEncoded(encoded);
    return const WorldPostResult.ok('已发到世界频道');
  }

  /// 房主房间详情页开启共享后绑定到世界频道，用于承接多跳加入申请。
  void attachHost(
    LocalRoomHostSession session, {
    required String campusName,
    String? hostAddress,
    int? hostPort,
  }) {
    _hosts[session.room.code] = _WorldHostBinding(
      session: session,
      campusName: campusName,
      hostAddress: hostAddress,
      hostPort: hostPort,
    );
  }

  void detachHost(String code, {LocalRoomHostSession? session}) {
    final existing = _hosts[code];
    if (existing == null) return;
    if (session != null && !identical(existing.session, session)) return;
    _hosts.remove(code);
  }

  bool hasMembership(String code) => _memberships.containsKey(code);

  /// 通过多跳链路向房主发送加入申请（同一 token 重复调用即轮询审批结果）。
  Future<WorldJoinAck?> requestJoin({
    required WorldRoomInvite invite,
    required String token,
    Map<String, String> profile = const <String, String>{},
    Duration? timeout,
  }) async {
    if (!isRunning) return null;
    if (!isValidLanToken(token)) {
      return WorldJoinAck(
        code: invite.code,
        token: token,
        accepted: false,
        reason: 'invalid',
      );
    }
    final effectiveProfile = profile.isEmpty ? _profileSummary : profile;
    final key = '${invite.code}:$token';
    final completer = Completer<WorldJoinAck?>();
    final previous = _pendingAcks.remove(key);
    if (previous != null && !previous.isCompleted) previous.complete(null);
    _pendingAcks[key] = completer;
    final packet = WorldPacket(
      id: _newPacketId(),
      fromId: selfId,
      from: _selfName,
      kind: WorldPacketKind.join,
      at: _clock(),
      code: invite.code,
      token: token,
      profile: effectiveProfile,
    );
    _markSeen(packet.id, _clock());
    _broadcast(packet);
    WorldJoinAck? result;
    try {
      result = await completer.future.timeout(timeout ?? requestTimeout);
    } on TimeoutException {
      result = null;
    }
    if (identical(_pendingAcks[key], completer)) {
      _pendingAcks.remove(key);
    }
    return result;
  }

  /// 退出世界频道加入的房间：通知房主释放名额并停止心跳续期。
  void releaseMembership(String code) {
    final membership = _memberships.remove(code);
    if (membership == null || !isRunning) return;
    final packet = WorldPacket(
      id: _newPacketId(),
      fromId: selfId,
      from: _selfName,
      kind: WorldPacketKind.leave,
      at: _clock(),
      code: code,
      token: membership.token,
    );
    _markSeen(packet.id, _clock());
    _broadcast(packet);
  }

  void _refreshMemberships() {
    if (!isRunning || _memberships.isEmpty) return;
    _memberships.forEach((code, membership) {
      final packet = WorldPacket(
        id: _newPacketId(),
        fromId: selfId,
        from: _selfName,
        kind: WorldPacketKind.join,
        at: _clock(),
        code: code,
        token: membership.token,
        profile: _profileSummary,
      );
      _markSeen(packet.id, _clock());
      _broadcast(packet);
    });
  }

  void _onDatagram(LanDatagram datagram) {
    if (_disposed || !_started) return;
    final packet = decodeWorldPacket(datagram.bytes);
    if (packet == null) return;
    if (packet.fromId == selfId) return;
    final now = _clock();
    if (now.difference(packet.at).abs() > worldHistoryTtl) return;
    if (_isSeen(packet.id, now)) return;
    _markSeen(packet.id, now);
    var changed = false;
    final peerKnown = _peers.containsKey(packet.fromId);
    final hopChanged = _touchPeer(packet, now);
    if (!peerKnown) {
      changed = true;
      _scheduleSyncToNewPeer(packet.fromId);
    } else if (hopChanged) {
      changed = true;
    }
    switch (packet.kind) {
      case WorldPacketKind.presence:
        break;
      case WorldPacketKind.chat:
        changed = _recordRemoteMessage(packet, now) || changed;
      case WorldPacketKind.room:
        changed = _recordRemoteMessage(packet, now) || changed;
      case WorldPacketKind.join:
        _handleJoinRequest(packet);
      case WorldPacketKind.joinAck:
        _handleJoinAck(packet);
      case WorldPacketKind.leave:
        _handleLeave(packet);
    }
    if (packet.toId != selfId) {
      _relay(packet);
    }
    if (changed) _notify();
  }

  bool _recordRemoteMessage(WorldPacket packet, DateTime now) {
    if (_messageIds.contains(packet.id)) return false;
    if (now.difference(packet.at) > worldHistoryTtl) return false;
    final message = WorldChannelMessage(
      packetId: packet.id,
      fromId: packet.fromId,
      fromName: packet.from,
      at: packet.at,
      mine: false,
      hop: packet.hop,
      text: packet.text,
      invite: packet.invite,
    );
    _appendMessage(packet, message);
    return true;
  }

  void _handleJoinRequest(WorldPacket packet) {
    final binding = _hosts[packet.code];
    if (binding == null) return;
    final token = packet.token!;
    final ack = binding.session.handleJoin(token, profile: packet.profile);
    final invite = _inviteFromHost(binding, ack.joinedCount);
    var reply = WorldPacket(
      id: _newPacketId(),
      fromId: selfId,
      from: _selfName,
      kind: WorldPacketKind.joinAck,
      at: _clock(),
      toId: packet.fromId,
      code: packet.code,
      token: token,
      accepted: ack.accepted,
      reason: ack.reason,
      joinedCount: ack.joinedCount,
      maxMembers: ack.maxMembers,
      invite: invite,
    );
    // 房间资料较长时逐步裁剪回执，确保能穿过 UDP 广播包大小限制。
    if (!_fitsPacket(reply)) {
      reply = WorldPacket(
        id: reply.id,
        fromId: reply.fromId,
        from: reply.from,
        kind: reply.kind,
        at: reply.at,
        toId: reply.toId,
        code: reply.code,
        token: reply.token,
        accepted: reply.accepted,
        reason: reply.reason,
        joinedCount: ack.joinedCount,
        maxMembers: ack.maxMembers,
        invite: _inviteFromHost(
          binding,
          ack.joinedCount,
          includeSummary: false,
        ),
      );
    }
    if (!_fitsPacket(reply)) {
      reply = WorldPacket(
        id: reply.id,
        fromId: reply.fromId,
        from: reply.from,
        kind: reply.kind,
        at: reply.at,
        toId: reply.toId,
        code: reply.code,
        token: reply.token,
        accepted: reply.accepted,
        reason: reply.reason,
        joinedCount: ack.joinedCount,
        maxMembers: ack.maxMembers,
      );
    }
    _markSeen(reply.id, _clock());
    _broadcast(reply);
  }

  WorldRoomInvite _inviteFromHost(
    _WorldHostBinding binding,
    int? joinedCount, {
    bool includeSummary = true,
  }) {
    final room = binding.session.room;
    final summary = binding.session.hostSummary;
    return WorldRoomInvite(
      code: room.code,
      campusId: room.campusId,
      campusName: binding.campusName,
      spotId: room.spotId,
      spotName: room.spotName,
      startAt: room.startAt,
      expiresAt: room.expiresAt,
      maxMembers: room.maxMembers,
      joinedCount: joinedCount ?? room.joinedCount,
      note: room.note,
      paceText: room.paceText,
      distanceKm: room.distanceKm,
      hostName: binding.session.chat.hostName,
      hostSummary: includeSummary
          ? Map<String, String>.unmodifiable(summary)
          : const <String, String>{},
      hostAddress: binding.hostAddress,
      hostPort: binding.hostPort,
    );
  }

  bool _fitsPacket(WorldPacket packet) {
    try {
      encodeWorldPacket(packet);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _handleJoinAck(WorldPacket packet) {
    if (packet.toId != selfId) return;
    final code = packet.code!;
    final token = packet.token!;
    final ack = WorldJoinAck(
      code: code,
      token: token,
      accepted: packet.accepted == true,
      reason: packet.reason,
      joinedCount: packet.joinedCount,
      maxMembers: packet.maxMembers,
      invite: packet.invite,
    );
    if (ack.accepted) {
      _memberships[code] = _WorldMembership(token: token);
    } else if (ack.reason != 'pending') {
      final existing = _memberships[code];
      if (existing != null && existing.token == token) {
        _memberships.remove(code);
      }
    }
    final key = '$code:$token';
    final completer = _pendingAcks.remove(key);
    if (completer != null && !completer.isCompleted) {
      completer.complete(ack);
    }
  }

  void _handleLeave(WorldPacket packet) {
    final binding = _hosts[packet.code];
    if (binding == null) return;
    binding.session.handleLeave(packet.token!);
  }

  bool _touchPeer(WorldPacket packet, DateTime now) {
    final existing = _peers[packet.fromId];
    if (existing == null) {
      _peers[packet.fromId] = _WorldPeer(
        id: packet.fromId,
        name: packet.from,
        lastSeen: now,
        hop: packet.hop,
      );
      return true;
    }
    existing.name = packet.from;
    existing.lastSeen = now;
    // 同一设备可能同时通过直达和多跳到达，保留更短路径。
    if (packet.hop < existing.hop) {
      existing.hop = packet.hop;
      return true;
    }
    return false;
  }

  void _scheduleSyncToNewPeer(String peerId) {
    final now = _clock();
    final last = _peerSyncAt[peerId];
    if (last != null && now.difference(last) < const Duration(seconds: 8)) {
      return;
    }
    _peerSyncAt[peerId] = now;
    if (_recentPackets.isEmpty) return;
    Timer(relayDelay * 4, () {
      if (_disposed || !_started) return;
      final packets = _recentPackets.length > worldSyncPacketLimit
          ? _recentPackets.sublist(_recentPackets.length - worldSyncPacketLimit)
          : List<WorldPacket>.of(_recentPackets);
      for (final packet in packets) {
        if (_disposed || !_started) return;
        _sendPacket(packet.withHop(0));
      }
    });
  }

  void _relay(WorldPacket packet) {
    if (packet.hop >= worldMaxRelays) return;
    final relayed = packet.relayed();
    Timer(relayDelay, () {
      if (_disposed || !_started) return;
      _sendPacket(relayed);
    });
  }

  void _sendPresence() {
    if (!isRunning) return;
    final packet = WorldPacket(
      id: _newPacketId(),
      fromId: selfId,
      from: _selfName,
      kind: WorldPacketKind.presence,
      at: _clock(),
    );
    _markSeen(packet.id, _clock());
    _broadcast(packet);
  }

  void _recordLocalMessage(WorldPacket packet, WorldChannelMessage message) {
    _markSeen(packet.id, _clock());
    _appendMessage(packet, message);
    _notify();
  }

  void _appendMessage(WorldPacket packet, WorldChannelMessage message) {
    if (!_messageIds.add(message.packetId)) return;
    _messages.add(message);
    if (_messages.length > worldHistoryLimit) {
      final removed = _messages.removeAt(0);
      _messageIds.remove(removed.packetId);
      _recentPackets.removeWhere((item) => item.id == removed.packetId);
    }
    _recentPackets.add(packet);
    if (_recentPackets.length > worldHistoryLimit) {
      _recentPackets.removeAt(0);
    }
  }

  void _broadcast(WorldPacket packet) {
    Uint8List? encoded;
    try {
      encoded = encodeWorldPacket(packet);
    } catch (_) {
      return;
    }
    _sendEncoded(encoded);
  }

  void _sendPacket(WorldPacket packet) {
    try {
      _sendEncoded(encodeWorldPacket(packet));
    } catch (_) {}
  }

  void _sendEncoded(Uint8List encoded) {
    final transport = _transport;
    if (transport == null || _disposed) return;
    try {
      transport.send(encoded, _broadcastAddress, port);
    } catch (_) {
      // 单次广播失败不影响后续消息。
    }
  }

  bool _isSeen(String id, DateTime now) {
    final expiry = _seen[id];
    if (expiry == null) return false;
    if (now.isAfter(expiry)) {
      _seen.remove(id);
      return false;
    }
    return true;
  }

  void _markSeen(String id, DateTime now) {
    _seen[id] = now.add(worldHistoryTtl);
    if (_seen.length > 3000) {
      final cutoff = _seen.length - 2000;
      final keys = _seen.keys.take(cutoff).toList(growable: false);
      for (final key in keys) {
        _seen.remove(key);
      }
    }
  }

  void _sweep() {
    if (_disposed) return;
    final now = _clock();
    final deadline = now.subtract(worldPresenceTtl);
    var changed = false;
    final stalePeers = _peers.values
        .where((peer) => !peer.lastSeen.isAfter(deadline))
        .map((peer) => peer.id)
        .toList(growable: false);
    for (final id in stalePeers) {
      _peers.remove(id);
      changed = true;
    }
    _seen.removeWhere((_, expiry) => now.isAfter(expiry));
    _peerSyncAt.removeWhere(
      (_, at) => now.difference(at) > const Duration(minutes: 1),
    );
    final cutoff = now.subtract(worldHistoryTtl);
    final removedIds = <String>{};
    for (final packet in _recentPackets) {
      if (packet.at.isBefore(cutoff)) removedIds.add(packet.id);
    }
    if (removedIds.isNotEmpty) {
      _recentPackets.removeWhere((packet) => removedIds.contains(packet.id));
    }
    if (changed) _notify();
  }

  String _newPacketId() => _idGenerator();

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _started = false;
    _presenceTimer?.cancel();
    _sweepTimer?.cancel();
    _membershipTimer?.cancel();
    _profileTimer?.cancel();
    _presenceTimer = null;
    _sweepTimer = null;
    _membershipTimer = null;
    _profileTimer = null;
    for (final completer in _pendingAcks.values) {
      if (!completer.isCompleted) completer.complete(null);
    }
    _pendingAcks.clear();
    final subscription = _subscription;
    _subscription = null;
    unawaited(subscription?.cancel());
    final transport = _transport;
    _transport = null;
    if (transport != null) {
      unawaited(transport.close().catchError((_) {}));
    }
    super.dispose();
  }
}
