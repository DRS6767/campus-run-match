import 'dart:io';

import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/application/campus_selection_controller.dart';
import 'package:campus_run_match/features/campus/data/campus_repository.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/campus/presentation/campus_home_page.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/domain/room_qr.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:campus_run_match/features/room/presentation/room_detail_page.dart';
import 'package:campus_run_match/features/room/presentation/room_qr_page.dart';
import 'package:campus_run_match/features/room/presentation/scan_room_qr_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

final DateTime _now = DateTime.utc(2026, 12, 17, 10);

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
    hostDeviceId: 'device-secret',
    createdAt: createdAt,
    expiresAt: createdAt.add(const Duration(hours: 24)),
  );
}

class _FakeTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class _ConstCampusRepository extends CampusRepository {
  const _ConstCampusRepository(this.dataset);

  final CampusDataset dataset;

  @override
  Future<CampusDataset> loadBundled() async => dataset;
}

class _FakeRoomRepository implements RoomRepository {
  @override
  Future<RunRoom> create({
    required String campusId,
    required String spotId,
    required String spotName,
    required DateTime startAt,
    required int maxMembers,
    double? distanceKm,
    String? paceText,
    String? note,
  }) => throw UnimplementedError();

  @override
  Future<RunRoom?> findByCode(String code) async => null;

  @override
  Future<List<RunRoom>> listAll() async => const [];

  @override
  Future<void> leave(String roomId) async {}

  @override
  Future<void> clear() async {}
}

RoomQrScannerBuilder _fakeScannerBuilder(String validText) {
  return (context, onCode) => Column(
    children: [
      CupertinoButton(
        key: const ValueKey('fake-scan-invalid'),
        onPressed: () => onCode('https://example.com/not-a-room'),
        child: const Text('fake invalid'),
      ),
      CupertinoButton(
        key: const ValueKey('fake-scan-valid'),
        onPressed: () => onCode(validText),
        child: const Text('fake valid'),
      ),
    ],
  );
}

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data!;

void main() {
  test('房间二维码文本编码 / 解码往返，不带设备 ID，非法文本返回 null', () {
    final text = encodeRoomQrText(room: _room(), campusName: '广州大学 · 大学城校区');
    expect(text, startsWith(roomQrPrefix));
    expect(text, isNot(contains('device-secret')));

    final offer = decodeRoomQrText(text);
    expect(offer, isNotNull);
    expect(offer!.campusName, '广州大学 · 大学城校区');
    expect(offer.room.code, '123456');
    expect(offer.room.campusId, 'gzdx-dxc');
    expect(offer.room.spotName, '田径场');
    expect(offer.room.startAt, DateTime.utc(2026, 12, 17, 12));
    expect(offer.room.distanceKm, 5);
    expect(offer.room.paceText, "5'30\"");
    expect(offer.room.maxMembers, 4);
    expect(offer.room.note, '轻松跑');
    expect(offer.room.hostDeviceId, 'lan');

    expect(decodeRoomQrText('hello'), isNull);
    expect(decodeRoomQrText('${roomQrPrefix}not-json'), isNull);
    expect(decodeRoomQrText(text.replaceFirst('123456', '12345')), isNull);
  });

  testWidgets('二维码页显示二维码、房间码与出发信息', (tester) async {
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RoomQrPage(room: _room(), campusName: '广州大学 · 大学城校区'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('room-qr-image')), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(_textOf(tester, 'room-qr-code'), '123456');
    expect(find.textContaining('不包含设备 ID'), findsOneWidget);
    final qr = tester.widget<QrImageView>(
      find.byKey(const ValueKey('room-qr-image')),
    );
    expect(qr.size, 240);
  });

  testWidgets('房间详情本地模式可打开房间二维码', (tester) async {
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RoomDetailPage(
          room: _room(),
          campusName: '广州大学 · 大学城校区',
          repository: _FakeRoomRepository(),
          clock: () => _now,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.byKey(const ValueKey('show-room-qr')),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('show-room-qr')));
    await tester.pumpAndSettle();

    expect(find.text('房间二维码'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(_textOf(tester, 'room-qr-code'), '123456');
  });

  testWidgets('扫码页：非房间二维码提示错误，扫到有效码进入只读详情', (tester) async {
    final valid = encodeRoomQrText(room: _room(), campusName: '广州大学 · 大学城校区');
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: ScanRoomQrPage(
          scannerBuilder: _fakeScannerBuilder(valid),
          clock: () => _now,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('fake-scan-invalid')));
    await tester.pump();
    expect(_textOf(tester, 'scan-room-error'), '不是有效的房间二维码');
    expect(find.text('扫码加入'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('fake-scan-valid')));
    await tester.pumpAndSettle();

    expect(find.text('房间详情'), findsOneWidget);
    expect(_textOf(tester, 'room-code'), '123456');
    expect(
      find.text('来自附近设备（局域网 / 蓝牙）：房间只保存在对方设备上，对方关闭共享或离开后可能消失。'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('close-nearby-room')), findsOneWidget);
    expect(find.byKey(const ValueKey('leave-room-button')), findsNothing);
    expect(find.byKey(const ValueKey('show-room-qr')), findsNothing);
  });

  testWidgets('扫码页：过期房间二维码提示已过期且不跳转', (tester) async {
    final valid = encodeRoomQrText(room: _room(), campusName: '广州大学 · 大学城校区');
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: ScanRoomQrPage(
          scannerBuilder: _fakeScannerBuilder(valid),
          clock: () => _now.add(const Duration(hours: 25)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('fake-scan-valid')));
    await tester.pumpAndSettle();

    expect(_textOf(tester, 'scan-room-error'), '房间已过期');
    expect(find.text('扫码加入'), findsOneWidget);
    expect(find.text('房间详情'), findsNothing);
  });

  testWidgets('校区主页有「扫码加入」入口并进入扫码页', (tester) async {
    final dataset = CampusDataset.decode(
      File('assets/data/campuses.json').readAsStringSync(),
    );
    final campus = dataset.campuses.firstWhere((c) => c.id == 'gzdx-dxc');
    final controller = CampusSelectionController(
      repository: _ConstCampusRepository(dataset),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: CampusHomePage(
          campus: campus,
          controller: controller,
          tileProvider: _FakeTileProvider(),
          qrScannerBuilder: _fakeScannerBuilder('unused'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.text('集合点'), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nearby-rooms-button')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('scan-room-qr-button')));
    await tester.pumpAndSettle();

    expect(find.text('扫码加入'), findsOneWidget);
    expect(find.byKey(const ValueKey('fake-scan-invalid')), findsOneWidget);
    expect(find.byKey(const ValueKey('fake-scan-valid')), findsOneWidget);
  });
}
