import 'dart:convert';
import 'dart:io';

import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/room/data/local_room_repository.dart';
import 'package:campus_run_match/features/room/data/room_draft_store.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/presentation/create_room_sheet.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

late CampusDataset _dataset;

Campus get _gzdx =>
    _dataset.campuses.firstWhere((campus) => campus.id == 'gzdx-dxc');

class _ThrowingDraftStore implements RoomDraftStore {
  const _ThrowingDraftStore();

  @override
  Future<RoomDraft?> read() async => throw StateError('read failed');

  @override
  Future<void> save(RoomDraft draft) async => throw StateError('save failed');

  @override
  Future<void> clear() async {}
}

Future<LocalRoomRepository> _newRepository() async {
  return LocalRoomRepository(
    preferences: await SharedPreferences.getInstance(),
    idGenerator: () => 'room_test',
    codeGenerator: () => '123456',
    clock: () => DateTime.utc(2026, 12, 17, 10),
  );
}

Future<void> _openSheet(
  WidgetTester tester, {
  required RoomRepository repository,
  required RoomDraftStore draftStore,
}) async {
  await tester.pumpWidget(
    CupertinoApp(
      theme: AppTheme.light(),
      home: CupertinoPageScaffold(
        child: Builder(
          builder: (context) => Center(
            child: CupertinoButton(
              key: const ValueKey('open-create-sheet'),
              onPressed: () => showCreateRoomSheet(
                context,
                campus: _gzdx,
                repository: repository,
                clock: () => DateTime(2026, 12, 17, 10),
                draftStore: draftStore,
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('open-create-sheet')));
  await tester.pumpAndSettle();
}

String _fieldText(WidgetTester tester, String key) {
  final editable = tester.widget<EditableText>(
    find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(EditableText),
    ),
  );
  return editable.controller.text;
}

String _maxText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('room-max-value'))).data!;

void main() {
  setUpAll(() {
    _dataset = CampusDataset.decode(
      File('assets/data/campuses.json').readAsStringSync(),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('房间草稿存储：读写、非法值清洗与清除', () async {
    const store = SharedPreferencesRoomDraftStore();
    expect(await store.read(), isNull);

    await store.save(
      const RoomDraft(
        spotId: 'gzdx-library',
        maxMembers: 6,
        distanceKm: 3.5,
        paceText: '6\'00"',
        note: '慢跑 3 公里',
      ),
    );
    final saved = await store.read();
    expect(saved, isNotNull);
    expect(saved!.spotId, 'gzdx-library');
    expect(saved.maxMembers, 6);
    expect(saved.distanceKm, 3.5);
    expect(saved.paceText, '6\'00"');
    expect(saved.note, '慢跑 3 公里');

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(SharedPreferencesRoomDraftStore.storageKey, '{bad');
    expect(await store.read(), isNull);

    await prefs.setString(
      SharedPreferencesRoomDraftStore.storageKey,
      jsonEncode({
        'spot_id': '',
        'max_members': 99,
        'distance_km': -1,
        'pace_text': '  ',
        'note': 42,
      }),
    );
    final sanitized = await store.read();
    expect(sanitized, isNotNull);
    expect(sanitized!.spotId, isNull);
    expect(sanitized.maxMembers, 4);
    expect(sanitized.distanceKm, isNull);
    expect(sanitized.paceText, isNull);
    expect(sanitized.note, isNull);

    await store.clear();
    expect(await store.read(), isNull);
  });

  testWidgets('创建房间 sheet 用上次草稿预填集合点、人数与输入', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final secondSpot = _gzdx.spots[1];
    await prefs.setString(
      SharedPreferencesRoomDraftStore.storageKey,
      jsonEncode(
        const RoomDraft(
          spotId: 'gzdx-library',
          maxMembers: 6,
          distanceKm: 3.5,
          paceText: '6\'00"',
          note: '慢跑 3 公里',
        ).toJson(),
      ),
    );

    await _openSheet(
      tester,
      repository: await _newRepository(),
      draftStore: const SharedPreferencesRoomDraftStore(),
    );

    expect(find.text(secondSpot.name), findsOneWidget);
    expect(_maxText(tester), '6 人');
    expect(_fieldText(tester, 'room-distance-input'), '3.5');
    expect(_fieldText(tester, 'room-pace-input'), '6\'00"');
    expect(_fieldText(tester, 'room-note-input'), '慢跑 3 公里');
  });

  testWidgets('创建成功后会保存本次填写的房间草稿', (tester) async {
    final repository = await _newRepository();
    await _openSheet(
      tester,
      repository: repository,
      draftStore: const SharedPreferencesRoomDraftStore(),
    );

    await tester.tap(find.byKey(const ValueKey('room-spot-row')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('room-spot-option-gzdx-library')),
    );
    await tester.pumpAndSettle();
    expect(find.text(_gzdx.spots[1].name), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('room-max-plus')));
    await tester.pump();
    expect(_maxText(tester), '5 人');

    await tester.ensureVisible(
      find.byKey(const ValueKey('room-distance-input')),
    );
    await tester.enterText(
      find.byKey(const ValueKey('room-distance-input')),
      '4',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('room-pace-input')));
    await tester.enterText(
      find.byKey(const ValueKey('room-pace-input')),
      '5\'30"',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('room-note-input')));
    await tester.enterText(
      find.byKey(const ValueKey('room-note-input')),
      '晚饭后跑',
    );
    final submit = find.byKey(const ValueKey('room-create-submit'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('room-create-submit')), findsNothing);
    final room = await repository.findByCode('123456');
    expect(room, isNotNull);
    expect(room!.spotId, 'gzdx-library');
    final draft = await const SharedPreferencesRoomDraftStore().read();
    expect(draft, isNotNull);
    expect(draft!.spotId, 'gzdx-library');
    expect(draft.maxMembers, 5);
    expect(draft.distanceKm, 4);
    expect(draft.paceText, '5\'30"');
    expect(draft.note, '晚饭后跑');
  });

  testWidgets('草稿读写失败时仍能正常打开并创建房间', (tester) async {
    final repository = await _newRepository();
    await _openSheet(
      tester,
      repository: repository,
      draftStore: const _ThrowingDraftStore(),
    );

    expect(find.text(_gzdx.spots.first.name), findsOneWidget);
    expect(_maxText(tester), '4 人');
    expect(_fieldText(tester, 'room-distance-input'), isEmpty);

    final submit = find.byKey(const ValueKey('room-create-submit'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(await repository.findByCode('123456'), isNotNull);
  });

  test('清除本地房间数据时一并清掉房间草稿', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      SharedPreferencesRoomDraftStore.storageKey,
      jsonEncode(const RoomDraft(note: '旧备注').toJson()),
    );
    final repository = await _newRepository();
    await repository.clear();
    expect(prefs.getString(SharedPreferencesRoomDraftStore.storageKey), isNull);
  });
}
