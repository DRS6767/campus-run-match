import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/room/data/room_invite_sharer.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/domain/room_invite.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:campus_run_match/features/room/presentation/room_detail_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';

RunRoom _room({String? note = '轻松跑'}) {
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
    note: note,
    hostDeviceId: 'device-secret',
    createdAt: createdAt,
    expiresAt: createdAt.add(const Duration(hours: 24)),
  );
}

class _FakeInviteSharer implements RoomInviteSharer {
  _FakeInviteSharer({this.throws = false});

  final bool throws;
  final List<({String text, String subject, Rect? origin})> calls = [];

  @override
  Future<void> share({
    required String text,
    required String subject,
    Rect? sharePositionOrigin,
  }) async {
    calls.add((text: text, subject: subject, origin: sharePositionOrigin));
    if (throws) throw StateError('share failed');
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
  required RunRoom room,
  RoomInviteSharer? sharer,
  bool remote = false,
}) async {
  await tester.pumpWidget(
    CupertinoApp(
      theme: AppTheme.light(),
      home: RoomDetailPage(
        room: room,
        campusName: '广州大学 · 大学城校区',
        repository: remote ? null : _FakeRoomRepository(),
        remote: remote,
        clock: () => DateTime(2026, 12, 17, 10),
        inviteSharer: sharer,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('房间邀请文字包含房间字段且不含设备 ID', () {
    final room = _room();
    final text = buildRoomInviteText(room: room, campusName: '广州大学 · 大学城校区');
    expect(text, contains('房间码：123456'));
    expect(text, contains('校区：广州大学 · 大学城校区'));
    expect(text, contains('集合点：田径场'));
    expect(text, contains('出发时间：2026年12月17日 12:00'));
    expect(text, contains('距离 · 配速：5.0 km · 配速 5\'30"'));
    expect(text, contains('人数：1 / 4 人'));
    expect(text, contains('备注：轻松跑'));
    expect(text, isNot(contains('device-secret')));
    expect(text, isNot(contains('room_123456')));
    expect(text, isNot(contains('hostDeviceId')));

    final noNote = buildRoomInviteText(
      room: _room(note: '   '),
      campusName: '广州大学 · 大学城校区',
    );
    expect(noNote, isNot(contains('备注：')));
  });

  test('ShareRoomInviteSharer 把文字、主题与锚点传给系统分享', () async {
    ShareParams? viaInvoker;
    final sharer = ShareRoomInviteSharer(
      shareInvoker: (params) async => viaInvoker = params,
    );
    await sharer.share(
      text: 'hello',
      subject: 'subject',
      sharePositionOrigin: const Rect.fromLTWH(0, 0, 100, 44),
    );
    expect(viaInvoker?.text, 'hello');
    expect(viaInvoker?.subject, 'subject');
    expect(viaInvoker?.sharePositionOrigin, const Rect.fromLTWH(0, 0, 100, 44));
    expect(viaInvoker?.files, isNull);
  });

  testWidgets('房间详情可分享房间信息，成功后显示提示', (tester) async {
    final sharer = _FakeInviteSharer();
    await _pumpDetail(tester, room: _room(), sharer: sharer);
    await tester.dragUntilVisible(
      find.byKey(const ValueKey('share-room-text')),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();

    final button = find.byKey(const ValueKey('share-room-text'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(sharer.calls, hasLength(1));
    expect(sharer.calls.single.text, contains('房间码：123456'));
    expect(sharer.calls.single.subject, contains('123456'));
    expect(sharer.calls.single.origin, isNotNull);
    expect(find.byKey(const ValueKey('room-invite-hint')), findsOneWidget);
    expect(find.text('已生成房间邀请文字，可通过系统分享发送。'), findsOneWidget);
  });

  testWidgets('分享失败提示可重试，远程房间不显示分享入口', (tester) async {
    final failing = _FakeInviteSharer(throws: true);
    await _pumpDetail(tester, room: _room(), sharer: failing);
    await tester.dragUntilVisible(
      find.byKey(const ValueKey('share-room-text')),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();

    final button = find.byKey(const ValueKey('share-room-text'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('room-invite-error')), findsOneWidget);
    expect(find.text('分享失败，请重试。'), findsOneWidget);
    expect(find.byKey(const ValueKey('room-invite-hint')), findsNothing);

    await _pumpDetail(
      tester,
      room: _room(),
      sharer: _FakeInviteSharer(),
      remote: true,
    );
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('share-room-text')), findsNothing);
  });
}
