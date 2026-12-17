import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/room/data/room_code_copier.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:campus_run_match/features/room/presentation/room_detail_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

RunRoom _room() {
  final createdAt = DateTime(2026, 12, 17, 9);
  return RunRoom(
    id: 'room_123456',
    code: '123456',
    campusId: 'gzdx-dxc',
    spotId: 'track',
    spotName: '田径场',
    startAt: DateTime(2026, 12, 17, 12),
    distanceKm: 5,
    paceText: "5'30\"",
    maxMembers: 4,
    note: '轻松跑',
    hostDeviceId: 'device-secret',
    createdAt: createdAt,
    expiresAt: createdAt.add(const Duration(hours: 24)),
  );
}

class _FakeCodeCopier implements RoomCodeCopier {
  _FakeCodeCopier({this.throws = false});

  final bool throws;
  final List<String> copied = [];

  @override
  Future<void> copy(String code) async {
    copied.add(code);
    if (throws) throw StateError('copy failed');
  }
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

Future<void> _pumpDetail(
  WidgetTester tester, {
  required RoomCodeCopier copier,
  bool remote = false,
}) async {
  await tester.pumpWidget(
    CupertinoApp(
      theme: AppTheme.light(),
      home: RoomDetailPage(
        room: _room(),
        campusName: '广州大学 · 大学城校区',
        repository: remote ? null : _FakeRoomRepository(),
        remote: remote,
        clock: () => DateTime(2026, 12, 17, 10),
        codeCopier: copier,
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.drag(find.byType(ListView), const Offset(0, -900));
  await tester.pumpAndSettle();
}

void main() {
  test('ClipboardRoomCodeCopier 把房间码写入系统剪贴板', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await const ClipboardRoomCodeCopier().copy('123456');
    final setData = calls.firstWhere(
      (call) => call.method == 'Clipboard.setData',
    );
    expect((setData.arguments as Map)['text'], '123456');
  });

  testWidgets('本地房间详情可复制房间码并显示提示', (tester) async {
    final copier = _FakeCodeCopier();
    await _pumpDetail(tester, copier: copier);
    final button = find.byKey(const ValueKey('copy-room-code'));
    expect(button, findsOneWidget);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(copier.copied, ['123456']);
    expect(find.byKey(const ValueKey('copy-room-hint')), findsOneWidget);
    expect(find.text('已复制房间码。'), findsOneWidget);
    expect(find.byKey(const ValueKey('copy-room-error')), findsNothing);
  });

  testWidgets('复制失败显示提示，不崩溃', (tester) async {
    final copier = _FakeCodeCopier(throws: true);
    await _pumpDetail(tester, copier: copier);
    final button = find.byKey(const ValueKey('copy-room-code'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(copier.copied, ['123456']);
    expect(find.byKey(const ValueKey('copy-room-error')), findsOneWidget);
    expect(find.text('复制失败，请重试。'), findsOneWidget);
    expect(find.byKey(const ValueKey('copy-room-hint')), findsNothing);
  });

  testWidgets('远程只读房间不显示复制房间码入口', (tester) async {
    await _pumpDetail(tester, copier: _FakeCodeCopier(), remote: true);
    expect(find.byKey(const ValueKey('copy-room-code')), findsNothing);
  });
}
