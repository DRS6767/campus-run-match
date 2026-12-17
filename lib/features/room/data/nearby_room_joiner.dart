import 'dart:async';

import '../domain/ble_room_protocol.dart';
import '../domain/lan_room_protocol.dart';
import 'ble_room_transport.dart';
import 'lan_room_finder.dart';
import 'lan_transport.dart';

/// 加入附近房间的结果。
class NearbyJoinResult {
  const NearbyJoinResult({
    required this.accepted,
    this.reason,
    this.joinedCount,
    this.maxMembers,
  });

  const NearbyJoinResult.rejected(String reason)
    : this(accepted: false, reason: reason);

  final bool accepted;

  /// 拒绝 / 失败原因：full / expired / not_found / unavailable / invalid。
  final String? reason;
  final int? joinedCount;
  final int? maxMembers;

  /// 是否进入待审批状态（房主开启审批流程时）。
  bool get pending => !accepted && reason == 'pending';

  factory NearbyJoinResult.fromAck(LanJoinAck ack) => NearbyJoinResult(
    accepted: ack.accepted,
    reason: ack.reason,
    joinedCount: ack.joinedCount,
    maxMembers: ack.maxMembers,
  );
}

/// 附近房间加入通道：局域网单播 join / leave，蓝牙写 join 特征读 ack。
abstract interface class NearbyRoomJoiner {
  Future<NearbyJoinResult> join(
    LanRoom target, {
    required String token,
    Map<String, String>? profile,
  });

  /// 尽力通知房主释放名额（失败不影响本地退出）。
  Future<void> leave(LanRoom target, {required String token});
}

/// 局域网（UDP 单播）加入实现。
class LanRoomJoiner implements NearbyRoomJoiner {
  LanRoomJoiner({
    this.transportFactory = UdpLanTransport.bind,
    this.timeout = const Duration(milliseconds: 1200),
  });

  final LanTransportFactory transportFactory;
  final Duration timeout;

  @override
  Future<NearbyJoinResult> join(
    LanRoom target, {
    required String token,
    Map<String, String>? profile,
  }) async {
    final address = target.hostAddress;
    final port = target.hostPort;
    if (address == null || port == null) {
      return const NearbyJoinResult.rejected('unavailable');
    }
    final LanTransport transport;
    try {
      transport = await transportFactory(0);
    } catch (_) {
      return const NearbyJoinResult.rejected('unavailable');
    }
    final completer = Completer<NearbyJoinResult?>();
    StreamSubscription<LanDatagram>? subscription;
    Timer? retryTimer;
    try {
      subscription = transport.datagrams.listen(
        (datagram) {
          final message = decodeLanMessage(datagram.bytes);
          if (message is! LanJoinAck) return;
          if (message.code != target.room.code) return;
          if (!completer.isCompleted) {
            completer.complete(NearbyJoinResult.fromAck(message));
          }
        },
        onError: (_) {},
      );
      final request = encodeLanJoin(
        code: target.room.code,
        token: token,
        profile: profile,
      );
      transport.send(request, address, port);
      // UDP 可能丢包：350ms 后补发一次。
      retryTimer = Timer(const Duration(milliseconds: 350), () {
        if (completer.isCompleted) return;
        try {
          transport.send(request, address, port);
        } catch (_) {}
      });
      final result = await completer.future.timeout(
        timeout,
        onTimeout: () => null,
      );
      return result ?? const NearbyJoinResult.rejected('unavailable');
    } catch (_) {
      return const NearbyJoinResult.rejected('unavailable');
    } finally {
      retryTimer?.cancel();
      await subscription?.cancel();
      await transport.close();
    }
  }

  @override
  Future<void> leave(LanRoom target, {required String token}) async {
    final address = target.hostAddress;
    final port = target.hostPort;
    if (address == null || port == null) return;
    LanTransport? transport;
    try {
      transport = await transportFactory(0);
      transport.send(
        encodeLanLeave(code: target.room.code, token: token),
        address,
        port,
      );
      // 连续发两次，尽量保证房主收到（不等待确认）。
      await Future<void>.delayed(const Duration(milliseconds: 80));
      transport.send(
        encodeLanLeave(code: target.room.code, token: token),
        address,
        port,
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));
    } catch (_) {
      // 尽力而为。
    } finally {
      await transport?.close();
    }
  }
}

/// 蓝牙（GATT 写入）加入实现。
class BleRoomJoiner implements NearbyRoomJoiner {
  BleRoomJoiner({
    BleRoomTransport Function()? transportFactory,
    this.timeout = const Duration(seconds: 5),
  }) : _transportFactory = transportFactory ?? PlatformBleRoomTransport.new;

  final BleRoomTransport Function() _transportFactory;
  final Duration timeout;

  @override
  Future<NearbyJoinResult> join(
    LanRoom target, {
    required String token,
    Map<String, String>? profile,
  }) async {
    final id = target.blePeripheralId;
    if (id == null) return const NearbyJoinResult.rejected('unavailable');
    try {
      final transport = _transportFactory();
      final response = await transport.exchange(
        id: id,
        payload: encodeLanJoin(
          code: target.room.code,
          token: token,
          profile: profile,
        ),
        timeout: timeout,
      );
      if (response == null) {
        return const NearbyJoinResult.rejected('unavailable');
      }
      final message = decodeLanMessage(response);
      if (message is LanJoinAck && message.code == target.room.code) {
        return NearbyJoinResult.fromAck(message);
      }
      // 兼容只读到 offer 的实现：按 offer 人数推断已加入。
      final offer = decodeBleRoomOffer(response);
      if (offer != null) {
        return NearbyJoinResult(
          accepted: true,
          joinedCount: offer.room.joinedCount,
          maxMembers: offer.room.maxMembers,
        );
      }
      return const NearbyJoinResult.rejected('unavailable');
    } catch (_) {
      return const NearbyJoinResult.rejected('unavailable');
    }
  }

  @override
  Future<void> leave(LanRoom target, {required String token}) async {
    final id = target.blePeripheralId;
    if (id == null) return;
    try {
      final transport = _transportFactory();
      await transport.exchange(
        id: id,
        payload: encodeLanLeave(code: target.room.code, token: token),
        timeout: timeout,
      );
    } catch (_) {
      // 尽力而为：房主租约到期后会自动清理。
    }
  }
}

/// 按发现来源路由 join / leave；首选通道失败时再尝试另一条可用通道。
class CompositeNearbyRoomJoiner implements NearbyRoomJoiner {
  CompositeNearbyRoomJoiner({required this.lan, required this.ble});

  final NearbyRoomJoiner lan;
  final NearbyRoomJoiner ble;

  bool _hasLan(LanRoom target) =>
      target.hostAddress != null && target.hostPort != null;

  bool _hasBle(LanRoom target) => target.blePeripheralId != null;

  @override
  Future<NearbyJoinResult> join(
    LanRoom target, {
    required String token,
    Map<String, String>? profile,
  }) async {
    final order = target.source == NearbyRoomSource.ble
        ? [
            if (_hasBle(target)) ble,
            if (_hasLan(target)) lan,
          ]
        : [
            if (_hasLan(target)) lan,
            if (_hasBle(target)) ble,
          ];
    NearbyJoinResult? last;
    for (final joiner in order) {
      NearbyJoinResult result;
      try {
        result = await joiner.join(target, token: token, profile: profile);
      } catch (_) {
        result = const NearbyJoinResult.rejected('unavailable');
      }
      last = result;
      if (result.accepted) return result;
      // 房主明确回复（待审批 / 拒绝 / 满员 / 过期 / 不存在）时换通道也一样，直接返回。
      if (result.reason != 'unavailable') return result;
    }
    return last ?? const NearbyJoinResult.rejected('unavailable');
  }

  @override
  Future<void> leave(LanRoom target, {required String token}) async {
    final futures = <Future<void>>[];
    if (_hasLan(target)) futures.add(lan.leave(target, token: token));
    if (_hasBle(target)) futures.add(ble.leave(target, token: token));
    for (final future in futures) {
      try {
        await future;
      } catch (_) {}
    }
  }
}