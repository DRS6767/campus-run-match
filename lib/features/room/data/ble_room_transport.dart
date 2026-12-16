import 'dart:async';

import 'package:bluetooth_low_energy/bluetooth_low_energy.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/ble_room_protocol.dart';

enum BleRoomUnavailableReason {
  unsupported,
  permissionDenied,
  poweredOff,
  unavailable,
}

class BleRoomUnavailable implements Exception {
  const BleRoomUnavailable(this.reason);

  final BleRoomUnavailableReason reason;

  @override
  String toString() => 'BleRoomUnavailable($reason)';
}

/// 蓝牙 BLE 传输抽象：真实实现走 `bluetooth_low_energy`，测试可注入内存假传输。
abstract interface class BleRoomTransport {
  Future<void> startAdvertising({required List<int> payload});
  Future<void> stopAdvertising();

  /// 扫描本应用的房间广播并读取只读特征值（只含房间 offer 字节）。
  Future<List<List<int>>> scanOfferPayloads({required Duration timeout});
}

/// 平台 BLE 实现：广播房间 GATT 服务；扫描端连接后读取特征值再断开。
class PlatformBleRoomTransport implements BleRoomTransport {
  PeripheralManager? _peripheral;
  GATTService? _service;

  Future<void> _ensureReady(BluetoothLowEnergyManager manager) async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final granted = await manager.authorize();
        if (!granted) {
          throw const BleRoomUnavailable(
            BleRoomUnavailableReason.permissionDenied,
          );
        }
      } on UnsupportedError {
        // 非 Android 平台不需要显式申请。
      }
    }
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (manager.state != BluetoothLowEnergyState.poweredOn) {
      final state = manager.state;
      if (state == BluetoothLowEnergyState.poweredOff) {
        throw const BleRoomUnavailable(BleRoomUnavailableReason.poweredOff);
      }
      if (state == BluetoothLowEnergyState.unsupported) {
        throw const BleRoomUnavailable(BleRoomUnavailableReason.unsupported);
      }
      if (state == BluetoothLowEnergyState.unauthorized &&
          DateTime.now().isAfter(deadline)) {
        throw const BleRoomUnavailable(
          BleRoomUnavailableReason.permissionDenied,
        );
      }
      if (DateTime.now().isAfter(deadline)) {
        throw const BleRoomUnavailable(BleRoomUnavailableReason.unavailable);
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  Never _mapError(Object error, StackTrace stackTrace) {
    if (error is BleRoomUnavailable) throw error;
    if (error is MissingPluginException) {
      throw const BleRoomUnavailable(BleRoomUnavailableReason.unsupported);
    }
    if (error is PlatformException) {
      throw const BleRoomUnavailable(BleRoomUnavailableReason.unavailable);
    }
    Error.throwWithStackTrace(
      BleRoomUnavailable(BleRoomUnavailableReason.unavailable),
      stackTrace,
    );
  }

  @override
  Future<void> startAdvertising({required List<int> payload}) async {
    try {
      final peripheral = PeripheralManager();
      await _ensureReady(peripheral);
      final service = GATTService(
        uuid: UUID.fromString(bleRoomServiceUuid),
        isPrimary: true,
        includedServices: const [],
        characteristics: [
          GATTCharacteristic.immutable(
            uuid: UUID.fromString(bleRoomOfferCharacteristicUuid),
            value: Uint8List.fromList(payload),
            descriptors: const [],
          ),
        ],
      );
      await peripheral.addService(service);
      _peripheral = peripheral;
      _service = service;
      await peripheral.startAdvertising(
        Advertisement(serviceUUIDs: [UUID.fromString(bleRoomServiceUuid)]),
      );
    } catch (error, stackTrace) {
      await stopAdvertising();
      _mapError(error, stackTrace);
    }
  }

  @override
  Future<void> stopAdvertising() async {
    final peripheral = _peripheral;
    final service = _service;
    _peripheral = null;
    _service = null;
    if (peripheral == null) return;
    try {
      await peripheral.stopAdvertising();
    } catch (_) {}
    if (service != null) {
      try {
        await peripheral.removeService(service);
      } catch (_) {}
    }
  }

  @override
  Future<List<List<int>>> scanOfferPayloads({required Duration timeout}) async {
    final central = CentralManager();
    try {
      await _ensureReady(central);
    } catch (error, stackTrace) {
      _mapError(error, stackTrace);
    }

    final serviceUuid = UUID.fromString(bleRoomServiceUuid);
    final characteristicUuid = UUID.fromString(bleRoomOfferCharacteristicUuid);
    final seen = <String>{};
    final payloads = <List<int>>[];
    StreamSubscription<DiscoveredEventArgs>? subscription;
    var stopped = false;
    Future<void> queue = Future<void>.value();

    Future<void> readFrom(Peripheral peripheral) async {
      if (stopped) return;
      try {
        await central.connect(peripheral);
        try {
          if (stopped) return;
          final services = await central.discoverGATT(peripheral);
          for (final service in services) {
            if (service.uuid != serviceUuid) continue;
            for (final characteristic in service.characteristics) {
              if (characteristic.uuid != characteristicUuid) continue;
              final value = await central.readCharacteristic(
                peripheral,
                characteristic,
              );
              if (!stopped && value.isNotEmpty) {
                payloads.add(value.toList(growable: false));
              }
            }
          }
        } finally {
          try {
            await central.disconnect(peripheral);
          } catch (_) {}
        }
      } catch (_) {
        // 单个设备连接 / 读取失败不影响其它设备。
      }
    }

    try {
      subscription = central.discovered.listen((event) {
        final key = event.peripheral.uuid.toString();
        if (!seen.add(key)) return;
        queue = queue.then((_) => readFrom(event.peripheral));
      });
      await central.startDiscovery(serviceUUIDs: [serviceUuid]);
      await Future<void>.delayed(timeout);
    } catch (error, stackTrace) {
      if (error is BleRoomUnavailable) rethrow;
      _mapError(error, stackTrace);
    } finally {
      stopped = true;
      try {
        await central.stopDiscovery();
      } catch (_) {}
      await subscription?.cancel();
    }
    try {
      await queue.timeout(const Duration(milliseconds: 600));
    } catch (_) {}
    return payloads;
  }
}
