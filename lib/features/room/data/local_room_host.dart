import 'dart:async';

import '../domain/ble_room_protocol.dart';
import '../domain/lan_room_protocol.dart';
import '../domain/run_room.dart';

/// 房主本地共享会话：局域网（UDP）与蓝牙（BLE）广播共用同一份成员状态。
///
/// - 成员以匿名随机 token 标识（不采集设备 ID），默认 45 秒租约；
/// - 成员端在房间详情页前台每 15 秒续期一次，房主收到同 token 的 join 视为续期；
/// - 房主每隔一段时间清理过期成员，保证人数自动回落。
class LocalRoomHostSession {
  LocalRoomHostSession({
    required RunRoom room,
    required this.campusName,
    DateTime Function()? clock,
    this.lease = const Duration(seconds: 45),
    this.onRoomChanged,
  }) : _clock = clock ?? DateTime.now,
       _room = room,
       _baseCount = room.joinedCount.clamp(1, room.maxMembers);

  final String campusName;
  final Duration lease;
  final DateTime Function() _clock;
  final void Function(RunRoom room)? onRoomChanged;

  RunRoom _room;
  final int _baseCount;
  final Map<String, DateTime> _members = <String, DateTime>{};
  Timer? _sweepTimer;
  bool _disposed = false;
  bool _started = false;

  RunRoom get room => _room;

  int get memberCount =>
      (_baseCount + _members.length).clamp(1, _room.maxMembers);

  void startSweeping() {
    if (_started || _disposed) return;
    _started = true;
    final intervalMs = (lease.inMilliseconds ~/ 3).clamp(1000, 15000);
    _sweepTimer = Timer.periodic(
      Duration(milliseconds: intervalMs),
      (_) => sweep(),
    );
  }

  /// 当前 offer 载荷（人数变化后重新编码即可让附近设备读到最新值）。
  List<int> offerPayload() =>
      encodeLanOffer(room: _room, campusName: campusName);

  List<int> bleOfferPayload() =>
      encodeBleRoomOffer(room: _room, campusName: campusName);

  bool get _expired => _room.isExpiredAt(_clock());

  LanJoinAck handleJoin(String token) {
    if (!isValidLanToken(token)) {
      return _ack(accepted: false, reason: 'invalid');
    }
    if (_expired) {
      return _ack(accepted: false, reason: 'expired');
    }
    final now = _clock();
    final existing = _members.containsKey(token);
    if (!existing && memberCount >= _room.maxMembers) {
      return _ack(accepted: false, reason: 'full');
    }
    _members[token] = now;
    _syncCount();
    return _ack(accepted: true);
  }

  LanJoinAck handleLeave(String token) {
    if (!isValidLanToken(token)) {
      return _ack(accepted: false, reason: 'invalid');
    }
    _members.remove(token);
    _syncCount();
    return _ack(accepted: true);
  }

  /// 清理超过租约未续期的成员。
  void sweep() {
    if (_disposed || _members.isEmpty) return;
    final now = _clock();
    final expired = <String>[];
    _members.forEach((token, lastSeen) {
      if (now.difference(lastSeen) > lease) expired.add(token);
    });
    if (expired.isEmpty) return;
    for (final token in expired) {
      _members.remove(token);
    }
    _syncCount();
  }

  void _syncCount() {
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
  }
}