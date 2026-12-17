import 'dart:io';
import 'dart:typed_data';

import 'package:campus_run_match/features/room/data/composite_nearby_room_finder.dart';
import 'package:campus_run_match/features/room/data/lan_room_finder.dart';
import 'package:campus_run_match/features/room/data/mdns_discovery.dart';
import 'package:campus_run_match/features/room/domain/room_qr.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:flutter_test/flutter_test.dart';

RunRoom _room({String code = '123456'}) {
  final createdAt = DateTime.utc(2026, 12, 17, 9);
  return RunRoom(
    id: 'room_$code',
    code: code,
    campusId: 'gzdx-dxc',
    spotId: 'track',
    spotName: '田径场',
    startAt: DateTime.utc(2026, 12, 17, 12),
    distanceKm: 5,
    paceText: "5'30\"",
    maxMembers: 4,
    note: '轻松跑',
    hostDeviceId: 'device-1',
    createdAt: createdAt,
    expiresAt: createdAt.add(const Duration(hours: 24)),
  );
}

class _FakeFinder implements NearbyRoomFinder {
  _FakeFinder(this.items);
  final List<LanRoom> items;
  @override
  Future<List<LanRoom>> find() async => items;
}

void main() {
  test('mDNS 查询与响应报文编解码：PTR / SRV / TXT / A 可还原房间码与端口', () {
    final query = buildMdnsQuery();
    final parsedQuery = parseMdnsPacket(Uint8List.fromList(query));
    expect(parsedQuery, isNotNull);
    expect(parsedQuery!.isResponse, isFalse);
    expect(parsedQuery.questions, contains(mdnsServiceType));

    final response = buildMdnsResponse(
      service: mdnsServiceType,
      code: '123456',
      port: 41327,
      address: InternetAddress('192.168.1.20'),
    );
    final parsed = parseMdnsPacket(Uint8List.fromList(response));
    expect(parsed, isNotNull);
    expect(parsed!.isResponse, isTrue);
    expect(parsed.records.any((r) => r.type == 12 && r.target == '123456.$mdnsServiceType'), isTrue);
    final srv = parsed.records.firstWhere((r) => r.type == 33);
    expect(srv.port, 41327);
    expect(srv.target, '123456.local');
    final txt = parsed.records.firstWhere((r) => r.type == 16);
    expect(txt.txt['code'], '123456');
    final a = parsed.records.firstWhere((r) => r.type == 1);
    expect(a.address, [192, 168, 1, 20]);
  });

  test('多通道发现去重：同房间只保留一个，并优先可直连的通道（UDP > mDNS > BLE）', () async {
    final lan = LanRoom(
      room: _room(),
      campusName: '广州大学 · 大学城校区',
      source: NearbyRoomSource.lan,
      hostAddress: InternetAddress('192.168.1.20'),
      hostPort: 41327,
    );
    final mdns = LanRoom(
      room: _room(),
      campusName: '广州大学 · 大学城校区',
      source: NearbyRoomSource.mdns,
      hostAddress: InternetAddress('192.168.1.20'),
      hostPort: 41327,
    );
    final ble = LanRoom(
      room: _room(),
      campusName: '广州大学 · 大学城校区',
      source: NearbyRoomSource.ble,
      blePeripheralId: 'ble-1',
    );
    final onlyBle = LanRoom(
      room: _room(code: '654321'),
      campusName: '广州大学 · 大学城校区',
      source: NearbyRoomSource.ble,
      blePeripheralId: 'ble-2',
    );

    final composite = CompositeNearbyRoomFinder(
      lan: _FakeFinder([lan]),
      mdns: _FakeFinder([mdns, onlyBle]),
      ble: _FakeFinder([ble]),
    );
    final rooms = await composite.find();
    expect(rooms, hasLength(2));
    final first = rooms.firstWhere((r) => r.room.code == '123456');
    expect(first.source, NearbyRoomSource.lan);
    expect(first.hostAddress?.address, '192.168.1.20');

    final mdnsOnly = CompositeNearbyRoomFinder(
      lan: _FakeFinder([]),
      mdns: _FakeFinder([mdns]),
      ble: _FakeFinder([ble]),
    );
    final rooms2 = await mdnsOnly.find();
    expect(rooms2.single.source, NearbyRoomSource.mdns);
  });

  test('二维码可携带局域网地址与端口，用于绕开组播被拦直接申请加入', () {
    final text = encodeRoomQrText(
      room: _room(),
      campusName: '广州大学 · 大学城校区',
      hostSummary: const {'username': '房主'},
      hostAddress: '192.168.1.20',
      hostPort: 41327,
    );
    final offer = decodeRoomQrText(text);
    expect(offer, isNotNull);
    expect(offer!.hostAddress, '192.168.1.20');
    expect(offer.hostPort, 41327);
    expect(offer.hostSummary['username'], '房主');
    expect(text.contains('device-1'), isFalse);

    // 旧二维码（无地址）仍可解析，保持向后兼容。
    final legacy = decodeRoomQrText(
      encodeRoomQrText(room: _room(), campusName: '广州大学 · 大学城校区'),
    );
    expect(legacy, isNotNull);
    expect(legacy!.hostAddress, isNull);
  });
}
