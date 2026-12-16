import 'dart:io';
import 'dart:typed_data';

import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/core/theme/app_tokens.dart';
import 'package:campus_run_match/features/room/data/room_qr_exporter.dart';
import 'package:campus_run_match/features/room/domain/room_qr.dart';
import 'package:campus_run_match/features/room/domain/room_qr_image.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:campus_run_match/features/room/presentation/room_qr_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';

class _FakeRoomQrExporter implements RoomQrExporter {
  _FakeRoomQrExporter({this.throws = false});

  final bool throws;
  final List<({Uint8List bytes, String code, String campusName, Rect? origin})>
  calls = [];

  @override
  Future<void> share({
    required Uint8List pngBytes,
    required String code,
    required String campusName,
    Rect? sharePositionOrigin,
  }) async {
    calls.add((
      bytes: pngBytes,
      code: code,
      campusName: campusName,
      origin: sharePositionOrigin,
    ));
    if (throws) throw StateError('share failed');
  }
}

RunRoom _room() {
  final createdAt = DateTime.utc(2026, 12, 17, 9);
  return RunRoom(
    id: 'room_123456',
    code: '123456',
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

void main() {
  testWidgets('renderRoomQrPng 输出 1024×1024 PNG，文件名安全处理', (tester) async {
    final data = encodeRoomQrText(room: _room(), campusName: '广州大学 · 大学城校区');
    final bytes = await tester.runAsync(
      () => renderRoomQrPng(
        data: data,
        foreground: const Color(0xFF000000),
        background: const Color(0xFFFFFFFF),
      ),
    );
    expect(bytes, isNotNull);
    expect(bytes!.sublist(0, 8), [
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
    ]);
    final header = ByteData.sublistView(bytes);
    expect(header.getUint32(16), 1024);
    expect(header.getUint32(20), 1024);

    expect(roomQrFileName('123456'), 'room_123456.png');
    expect(roomQrFileName('12<3>'), 'room_12_3_.png');

    await expectLater(
      renderRoomQrPng(
        data: data,
        foreground: const Color(0xFF000000),
        background: const Color(0xFFFFFFFF),
        size: 100,
        margin: 60,
      ),
      throwsArgumentError,
    );
  });

  test('ShareRoomQrExporter 写入 exports/room_<code>.png 并传分享参数', () async {
    final temp = await Directory.systemTemp.createTemp('room_qr_share_');
    addTearDown(() => temp.delete(recursive: true));
    ShareParams? captured;
    final exporter = ShareRoomQrExporter(
      directoryProvider: () async => temp,
      shareInvoker: (params) async {
        captured = params;
      },
    );
    final bytes = Uint8List.fromList([1, 2, 3, 4]);
    const origin = Rect.fromLTWH(1, 2, 3, 4);

    await exporter.share(
      pngBytes: bytes,
      code: '123456',
      campusName: '广州大学 · 大学城校区',
      sharePositionOrigin: origin,
    );

    final file = File(
      '${temp.path}${Platform.pathSeparator}exports'
      '${Platform.pathSeparator}room_123456.png',
    );
    expect(await file.exists(), isTrue);
    expect(await file.readAsBytes(), bytes);
    expect(captured, isNotNull);
    expect(captured!.files, hasLength(1));
    expect(captured!.files!.single.path, file.path);
    expect(captured!.files!.single.mimeType, 'image/png');
    expect(captured!.subject, contains('123456'));
    expect(captured!.subject, contains('广州大学 · 大学城校区'));
    expect(captured!.sharePositionOrigin, origin);
  });

  testWidgets('二维码页点分享：渲染 PNG 并调用导出器', (tester) async {
    final exporter = _FakeRoomQrExporter();
    final fakeBytes = Uint8List.fromList([9, 8, 7]);
    final renderRequests = <String>[];
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RoomQrPage(
          room: _room(),
          campusName: '广州大学 · 大学城校区',
          exporter: exporter,
          pngRenderer:
              ({
                required String data,
                required Color foreground,
                required Color background,
              }) async {
                renderRequests.add(data);
                expect(foreground, AppColors.light.qrForeground);
                expect(background, AppColors.light.qrBackground);
                return fakeBytes;
              },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('qr-share-hint')), findsOneWidget);
    expect(find.text('生成白底黑码 PNG，可通过系统分享发送或保存。'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('share-room-qr')));
    await tester.pumpAndSettle();

    expect(renderRequests, [
      encodeRoomQrText(room: _room(), campusName: '广州大学 · 大学城校区'),
    ]);
    expect(exporter.calls, hasLength(1));
    expect(exporter.calls.single.bytes, fakeBytes);
    expect(exporter.calls.single.code, '123456');
    expect(exporter.calls.single.campusName, '广州大学 · 大学城校区');
    expect(exporter.calls.single.origin, isNotNull);
    expect(find.byKey(const ValueKey('qr-share-error')), findsNothing);
  });

  testWidgets('分享失败显示提示且可再次点击重试', (tester) async {
    final exporter = _FakeRoomQrExporter(throws: true);
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RoomQrPage(
          room: _room(),
          campusName: '广州大学 · 大学城校区',
          exporter: exporter,
          pngRenderer: ({
            required String data,
            required Color foreground,
            required Color background,
          }) async => Uint8List.fromList([1, 2, 3]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('share-room-qr')));
    await tester.pumpAndSettle();

    expect(exporter.calls, hasLength(1));
    expect(find.byKey(const ValueKey('qr-share-error')), findsOneWidget);
    expect(find.text('分享失败，请重试。'), findsOneWidget);
    expect(find.byKey(const ValueKey('qr-share-hint')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('share-room-qr')));
    await tester.pumpAndSettle();
    expect(exporter.calls, hasLength(2));
  });
}
