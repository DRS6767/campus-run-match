import 'dart:io';

import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/room/data/local_room_repository.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:campus_run_match/features/room/presentation/room_detail_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

late CampusDataset _dataset;

Campus get _gzdx =>
    _dataset.campuses.firstWhere((campus) => campus.id == 'gzdx-dxc');

final DateTime _now = DateTime.utc(2026, 12, 17, 10);
final DateTime _startAt = DateTime.utc(2026, 12, 17, 12);

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data!;

Future<RunRoom> _seedLocalRoom(
  LocalRoomRepository repo, {
  int maxMembers = 4,
}) {
  final spot = _gzdx.spots.first;
  return repo.create(
    campusId: _gzdx.id,
    spotId: spot.id,
    spotName: spot.name,
    startAt: _startAt,
    maxMembers: maxMembers,
    distanceKm: 3,
    paceText: "5'30\"",
    note: '轻松跑',
  );
}

Future<void> _pumpDetail(
  WidgetTester tester, {
  required RunRoom room,
  required RoomRepository repository,
  bool remote = false,
}) async {
  await tester.pumpWidget(
    CupertinoApp(
      theme: AppTheme.light(),
      home: RoomDetailPage(
        key: UniqueKey(),
        room: room,
        campusName: _gzdx.displayName,
        campus: _gzdx,
        repository: remote ? null : repository,
        remote: remote,
        clock: () => _now,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openEditSheet(WidgetTester tester) async {
  final editButton = find.byKey(const ValueKey('edit-room-button'));
  await tester.scrollUntilVisible(
    editButton,
    400,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(editButton);
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('room-edit-submit')), findsOneWidget);
}

Future<void> _tapEditSubmit(WidgetTester tester) async {
  final submit = find.byKey(const ValueKey('room-edit-submit'));
  await tester.ensureVisible(submit);
  await tester.pumpAndSettle();
  await tester.tap(submit);
  await tester.pumpAndSettle();
}

class _FailingEditable implements RoomRepository, RoomEditable {
  _FailingEditable(this.errors);

  final List<Object> errors;
  int updateCalls = 0;

  @override
  Future<RunRoom> update({
    required String roomId,
    required String spotId,
    required String spotName,
    required DateTime startAt,
    required int maxMembers,
    double? distanceKm,
    String? paceText,
    String? note,
  }) async {
    updateCalls += 1;
    throw errors.removeAt(0);
  }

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
  }) async => throw UnimplementedError();

  @override
  Future<RunRoom?> findByCode(String code) async => throw UnimplementedError();

  @override
  Future<List<RunRoom>> listAll() async => throw UnimplementedError();

  @override
  Future<void> leave(String roomId) async => throw UnimplementedError();

  @override
  Future<void> clear() async => throw UnimplementedError();
}

void main() {
  setUpAll(() {
    _dataset = CampusDataset.decode(
      File('assets/data/campuses.json').readAsStringSync(),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('编辑本机房间：预填原字段，改集合点 / 距离 / 人数 / 备注后详情与仓库同步且码与有效期不变', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final repo = LocalRoomRepository(
      preferences: prefs,
      idGenerator: () => 'room_edit',
      codeGenerator: () => '123456',
      clock: () => _now,
    );
    final original = await _seedLocalRoom(repo);
    final newSpot = _gzdx.spots[1];

    await _pumpDetail(tester, room: original, repository: repo);
    await _openEditSheet(tester);

    expect(find.text('编辑房间'), findsOneWidget);
    expect(_textOf(tester, 'room-max-value'), '4 人');
    await tester.tap(find.byKey(const ValueKey('room-spot-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('room-spot-option-${newSpot.id}')));
    await tester.pumpAndSettle();

    final distanceInput = find.byKey(const ValueKey('room-distance-input'));
    await tester.ensureVisible(distanceInput);
    await tester.enterText(distanceInput, '8');
    final paceInput = find.byKey(const ValueKey('room-pace-input'));
    await tester.ensureVisible(paceInput);
    await tester.enterText(paceInput, '6\'15"');
    final noteInput = find.byKey(const ValueKey('room-note-input'));
    await tester.ensureVisible(noteInput);
    await tester.enterText(noteInput, '改成慢跑 8 公里');
    await tester.tap(find.byKey(const ValueKey('room-max-plus')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('room-max-plus')));
    await tester.pump();
    expect(_textOf(tester, 'room-max-value'), '6 人');

    final spotRow = find.byKey(const ValueKey('room-spot-row'));
    await tester.ensureVisible(spotRow);
    await tester.pumpAndSettle();
    await _tapEditSubmit(tester);

    expect(find.byKey(const ValueKey('room-edit-submit')), findsNothing);
    expect(find.text('房间详情'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 2000));
    await tester.pumpAndSettle();
    expect(_textOf(tester, 'room-code'), '123456');
    expect(find.text(newSpot.name), findsOneWidget);
    expect(find.text('8.0 km · 配速 6\'15"'), findsOneWidget);
    expect(find.text('1 / 6 人'), findsOneWidget);
    expect(find.text('改成慢跑 8 公里'), findsOneWidget);

    final saved = await repo.findByCode('123456');
    expect(saved, isNotNull);
    expect(saved!.id, original.id);
    expect(saved.code, original.code);
    expect(saved.campusId, original.campusId);
    expect(saved.hostDeviceId, original.hostDeviceId);
    expect(saved.createdAt, original.createdAt);
    expect(saved.expiresAt, original.expiresAt);
    expect(saved.spotId, newSpot.id);
    expect(saved.spotName, newSpot.name);
    expect(saved.maxMembers, 6);
    expect(saved.distanceKm, 8);
    expect(saved.paceText, '6\'15"');
    expect(saved.note, '改成慢跑 8 公里');
  });

  testWidgets('编辑房间失败：非法距离不请求仓库；限流 / 失效 / 未知错误分别提示并留在弹层', (tester) async {
    final room = RunRoom(
      id: 'room_edit',
      code: '123456',
      campusId: _gzdx.id,
      spotId: _gzdx.spots.first.id,
      spotName: _gzdx.spots.first.name,
      startAt: _startAt,
      maxMembers: 4,
      hostDeviceId: 'local-device',
      createdAt: _now,
      expiresAt: _now.add(const Duration(hours: 24)),
    );
    final repo = _FailingEditable(<Object>[
      const RoomRateLimitedException(),
      const RoomUpdateException(RoomUpdateError.expired),
      Exception('offline'),
    ]);

    await _pumpDetail(tester, room: room, repository: repo);
    await _openEditSheet(tester);

    final distanceInput = find.byKey(const ValueKey('room-distance-input'));
    await tester.ensureVisible(distanceInput);
    await tester.enterText(distanceInput, '-1');
    await _tapEditSubmit(tester);
    expect(find.text('距离请填大于 0 的数字（km）'), findsOneWidget);
    expect(repo.updateCalls, 0);
    expect(find.byKey(const ValueKey('room-edit-submit')), findsOneWidget);

    await tester.enterText(distanceInput, '4');
    await _tapEditSubmit(tester);
    expect(find.text('操作太频繁，请稍后再试'), findsOneWidget);
    expect(repo.updateCalls, 1);
    expect(find.byKey(const ValueKey('room-edit-submit')), findsOneWidget);

    await _tapEditSubmit(tester);
    expect(find.text('房间已失效，无法保存'), findsOneWidget);
    expect(repo.updateCalls, 2);

    await _tapEditSubmit(tester);
    expect(find.text('保存失败，请重试'), findsOneWidget);
    expect(repo.updateCalls, 3);
    expect(find.text('房间详情'), findsOneWidget);
  });

  testWidgets('只读远程房间与已过期房间不显示编辑入口', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final repo = LocalRoomRepository(
      preferences: prefs,
      idGenerator: () => 'room_edit',
      codeGenerator: () => '123456',
      clock: () => _now,
    );
    final active = await _seedLocalRoom(repo);

    await _pumpDetail(tester, room: active, repository: repo);
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('edit-room-button')), findsOneWidget);

    await _pumpDetail(tester, room: active, repository: repo, remote: true);
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('edit-room-button')), findsNothing);

    final expired = RunRoom(
      id: active.id,
      code: active.code,
      campusId: active.campusId,
      spotId: active.spotId,
      spotName: active.spotName,
      startAt: active.startAt,
      maxMembers: active.maxMembers,
      hostDeviceId: active.hostDeviceId,
      createdAt: active.createdAt,
      expiresAt: _now,
    );
    await _pumpDetail(tester, room: expired, repository: repo);
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('edit-room-button')), findsNothing);
  });
}
