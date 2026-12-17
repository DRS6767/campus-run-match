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

/// 扫描到的蓝牙房间广播（id 为平台外设标识，用于加入时重新定位）。
class BleScannedDevice {
  const BleScannedDevice({required this.id, required this.payload});

  final String id;
  final List<int> payload;
}

/// 蓝牙 BLE 传输抽象：真实实现走 `bluetooth_low_energy`，测试可注入内存假传输。
abstract interface class BleRoomTransport {
  /// 广播端启动：offer 为动态读取（人数变化后立即生效）；
  /// 中心设备写入 join / leave 时回调 [onMessage]，返回值作为 join 特征读回（ack）。
  Future<void> startAdvertising({
    required List<int> Function() offerPayload,
    required List<int> Function(List<int> payload)? onMessage,
  });

  Future<void> stopAdvertising();

  /// 扫描本应用的房间广播并读取 offer 特征值（附带外设标识）。
  Future<List<BleScannedDevice>> scanOfferPayloads({required Duration timeout});

  /// 中心设备：重新扫描定位 [id]，写入 [payload] 到 join 特征，再读回 ack 字节。
  Future<List<int>?> exchange({
    required String id,
    required List<int> payload,
    required Duration timeout,
  });
}

/// 平台 BLE 实现：广播房间 GATT 服务（offer 只读动态 + join 可写）；
/// 扫描端连接后读取特征值再断开；加入时重新扫描并写入 join 特征后读回 ack。
class PlatformBleRoomTransport implements BleRoomTransport {
  PeripheralManager? _peripheral;
  GATTService? _service;
  StreamSubscription<GATTCharacteristicReadRequestedEventArgs>? _readSub;
  StreamSubscription<GATTCharacteristicWriteRequestedEventArgs>? _writeSub;
  List<int> Function()? _offerProvider;
  List<int> Function(List<int> payload)? _onMessage;
  List<int>? _lastAck;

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
  Future<void> startAdvertising({
    required List<int> Function() offerPayload,
    required List<int> Function(List<int> payload)? onMessage,
  }) async {
    try {
      final peripheral = PeripheralManager();
      await _ensureReady(peripheral);
      _offerProvider = offerPayload;
      _onMessage = onMessage;
      _lastAck = null;
      final offerUuid = UUID.fromString(bleRoomOfferCharacteristicUuid);
      final joinUuid = UUID.fromString(bleRoomJoinCharacteristicUuid);
      final service = GATTService(
        uuid: UUID.fromString(bleRoomServiceUuid),
        isPrimary: true,
        includedServices: const [],
        characteristics: [
          GATTCharacteristic.mutable(
            uuid: offerUuid,
            properties: [GATTCharacteristicProperty.read],
            permissions: [GATTCharacteristicPermission.read],
            descriptors: const [],
          ),
          GATTCharacteristic.mutable(
            uuid: joinUuid,
            properties: [
              GATTCharacteristicProperty.read,
              GATTCharacteristicProperty.write,
            ],
            permissions: [
              GATTCharacteristicPermission.read,
              GATTCharacteristicPermission.write,
            ],
            descriptors: const [],
          ),
        ],
      );
      await peripheral.addService(service);
      _peripheral = peripheral;
      _service = service;
      _readSub = peripheral.characteristicReadRequested.listen((event) async {
        try {
          final uuid = event.characteristic.uuid.toString();
          List<int> value;
          if (uuid == bleRoomOfferCharacteristicUuid) {
            value = _offerProvider?.call() ?? const [];
          } else if (uuid == bleRoomJoinCharacteristicUuid) {
            value = _lastAck ?? const [];
          } else {
            value = const [];
          }
          await peripheral.respondReadRequestWithValue(
            event.request,
            value: Uint8List.fromList(value),
          );
        } catch (_) {
          // 单次响应失败不影响后续请求。
        }
      });
      _writeSub = peripheral.characteristicWriteRequested.listen((event) async {
        try {
          if (event.characteristic.uuid.toString() ==
              bleRoomJoinCharacteristicUuid) {
            final ack = _onMessage?.call(event.request.value) ?? const <int>[];
            _lastAck = ack;
          }
          await peripheral.respondWriteRequest(event.request);
        } catch (_) {
          // 单次响应失败不影响后续请求。
        }
      });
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
    final readSub = _readSub;
    final writeSub = _writeSub;
    _peripheral = null;
    _service = null;
    _readSub = null;
    _writeSub = null;
    _offerProvider = null;
    _onMessage = null;
    _lastAck = null;
    await readSub?.cancel();
    await writeSub?.cancel();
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

  Future<List<GATTCharacteristic>> _matchingCharacteristics(
    CentralManager central,
    Peripheral peripheral,
    UUID serviceUuid,
  ) async {
    final services = await central.discoverGATT(peripheral);
    final result = <GATTCharacteristic>[];
    for (final service in services) {
      if (service.uuid != serviceUuid) continue;
      result.addAll(service.characteristics);
    }
    return result;
  }

  @override
  Future<List<BleScannedDevice>> scanOfferPayloads({
    required Duration timeout,
  }) async {
    final central = CentralManager();
    try {
      await _ensureReady(central);
    } catch (error, stackTrace) {
      _mapError(error, stackTrace);
    }

    final serviceUuid = UUID.fromString(bleRoomServiceUuid);
    final characteristicUuid = UUID.fromString(bleRoomOfferCharacteristicUuid);
    final seen = <String>{};
    final devices = <BleScannedDevice>[];
    StreamSubscription<DiscoveredEventArgs>? subscription;
    var stopped = false;
    Future<void> queue = Future<void>.value();

    Future<void> readFrom(Peripheral peripheral) async {
      if (stopped) return;
      final id = peripheral.uuid.toString();
      try {
        await central.connect(peripheral);
        try {
          if (stopped) return;
          final characteristics = await _matchingCharacteristics(
            central,
            peripheral,
            serviceUuid,
          );
          for (final characteristic in characteristics) {
            if (characteristic.uuid != characteristicUuid) continue;
            final value = await central.readCharacteristic(
              peripheral,
              characteristic,
            );
            if (!stopped && value.isNotEmpty) {
              devices.add(
                BleScannedDevice(
                  id: id,
                  payload: value.toList(growable: false),
                ),
              );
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
    return devices;
  }

  @override
  Future<List<int>?> exchange({
    required String id,
    required List<int> payload,
    required Duration timeout,
  }) async {
    final central = CentralManager();
    await _ensureReady(central);
    final serviceUuid = UUID.fromString(bleRoomServiceUuid);
    final offerUuid = UUID.fromString(bleRoomOfferCharacteristicUuid);
    final joinUuid = UUID.fromString(bleRoomJoinCharacteristicUuid);
    final completer = Completer<List<int>?>();
    StreamSubscription<DiscoveredEventArgs>? subscription;
    var handled = false;

    void complete(List<int>? value) {
      if (!completer.isCompleted) completer.complete(value);
    }

    subscription = central.discovered.listen((event) async {
      if (handled) return;
      if (event.peripheral.uuid.toString() != id) return;
      handled = true;
      try {
        await central.connect(event.peripheral);
        try {
          final characteristics = await _matchingCharacteristics(
            central,
            event.peripheral,
            serviceUuid,
          );
          GATTCharacteristic? offerChar;
          GATTCharacteristic? joinChar;
          for (final characteristic in characteristics) {
            if (characteristic.uuid == offerUuid) offerChar = characteristic;
            if (characteristic.uuid == joinUuid) joinChar = characteristic;
          }
          if (joinChar == null) {
            complete(null);
            return;
          }
          await central.writeCharacteristic(
            event.peripheral,
            joinChar,
            value: Uint8List.fromList(payload),
            type: GATTCharacteristicWriteType.withResponse,
          );
          final ack = await central.readCharacteristic(
            event.peripheral,
            joinChar,
          );
          if (ack.isNotEmpty) {
            complete(ack.toList(growable: false));
            return;
          }
          if (offerChar != null) {
            final offer = await central.readCharacteristic(
              event.peripheral,
              offerChar,
            );
            complete(offer.isEmpty ? null : offer.toList(growable: false));
            return;
          }
          complete(null);
        } finally {
          try {
            await central.disconnect(event.peripheral);
          } catch (_) {}
        }
      } catch (_) {
        complete(null);
      }
    });

    try {
      await central.startDiscovery(serviceUUIDs: [serviceUuid]);
      final result = await completer.future.timeout(
        timeout,
        onTimeout: () => null,
      );
      return result;
    } catch (error) {
      if (error is BleRoomUnavailable) rethrow;
      return null;
    } finally {
      try {
        await central.stopDiscovery();
      } catch (_) {}
      await subscription.cancel();
    }
  }
}