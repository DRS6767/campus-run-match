import 'dart:convert';

import 'package:campus_run_match/core/geo/geo_utils.dart';
import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/room/data/local_room_repository.dart';
import 'package:campus_run_match/features/room/data/quick_match_draft_store.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/domain/room_match.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:campus_run_match/features/room/presentation/quick_match_sheet.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _campus = Campus(
  id: 'gzdx-dxc',
  school: '广州大学',
  campusName: '大学城校区',
  province: '广东省',
  city: '广州市',
  district: '番禺区',
  center: Coordinate(23.044, 113.367),
  radiusM: 800,
  status: CampusStatus.pending,
  source: CampusSource(type: CampusSourceType.sample),
  spots: [
    MeetingSpot(
      id: 'track',
      name: '田径场',
      coordinate: Coordinate(23.0446, 113.3672),
    ),
    MeetingSpot(
      id: 'library',
      name: '图书馆',
      coordinate: Coordinate(23.0452, 113.3681),
    ),
  ],
);

class _FakeMatchmaker implements RoomMatchmaker {
  _FakeMatchmaker()
    : _room = RunRoom(
        id: 'pool-1',
        code: '654321',
        campusId: 'gzdx-dxc',
        spotId: 'track',
        spotName: '田径场',
        startAt: DateTime.utc(2026, 12, 17, 10),
        maxMembers: 5,
        hostDeviceId: 'cloud',
        createdAt: DateTime.utc(2026, 12, 17, 10),
        expiresAt: DateTime.utc(2026, 12, 18, 10),
        isCloud: true,
        matchUntil: DateTime.utc(2026, 12, 17, 11),
      );

  final RunRoom _room;
  RoomMatchRequest? lastRequest;

  @override
  Future<RoomMatchResult> match(RoomMatchRequest request) async {
    lastRequest = request;
    return RoomMatchResult(
      room: _room,
      matched: false,
      isOwner: true,
      token: 'owner-token',
    );
  }
}

class _ThrowingDraftStore implements QuickMatchDraftStore {
  const _ThrowingDraftStore();

  @override
  Future<QuickMatchDraft?> read() async => throw StateError('read failed');

  @override
  Future<void> save(QuickMatchDraft draft) async =>
      throw StateError('save failed');

  @override
  Future<void> clear() async {}
}

RoomMatchResult? _lastResult;

Future<void> _openSheet(
  WidgetTester tester, {
  required RoomMatchmaker matchmaker,
  QuickMatchDraftStore? draftStore,
}) async {
  _lastResult = null;
  await tester.pumpWidget(
    CupertinoApp(
      theme: AppTheme.light(),
      home: CupertinoPageScaffold(
        child: Builder(
          builder: (context) => Center(
            child: CupertinoButton(
              key: const ValueKey('open-quick-match'),
              onPressed: () async {
                _lastResult = await showQuickMatchSheet(
                  context,
                  campus: _campus,
                  matchmaker: matchmaker,
                  draftStore: draftStore,
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('open-quick-match')));
  await tester.pumpAndSettle();
}

void _expectRowText(WidgetTester tester, String key, String text) {
  final row = find.byKey(ValueKey(key));
  expect(find.descendant(of: row, matching: find.text(text)), findsOneWidget);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('快速匹配偏好存储：读写、非法值清洗与清除', () async {
    const store = SharedPreferencesQuickMatchDraftStore();
    expect(await store.read(), isNull);

    await store.save(
      const QuickMatchDraft(
        spotId: 'library',
        timeWindowMinutes: 120,
        maxMembers: 7,
        distanceMinKm: 5,
        distanceMaxKm: 8,
        paceMinS: 390,
        paceMaxS: 480,
      ),
    );
    final saved = await store.read();
    expect(saved, isNotNull);
    expect(saved!.spotId, 'library');
    expect(saved.timeWindowMinutes, 120);
    expect(saved.maxMembers, 7);
    expect(saved.distanceMinKm, 5);
    expect(saved.distanceMaxKm, 8);
    expect(saved.paceMinS, 390);
    expect(saved.paceMaxS, 480);

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      SharedPreferencesQuickMatchDraftStore.storageKey,
      '{bad',
    );
    expect(await store.read(), isNull);

    await prefs.setString(
      SharedPreferencesQuickMatchDraftStore.storageKey,
      jsonEncode(<String, dynamic>{
        'spot_id': '  ',
        'time_window_minutes': 999,
        'max_members': 99,
        'distance_min_km': 2.5,
        'distance_max_km': 4.5,
        'pace_min_s': 100,
        'pace_max_s': 200,
      }),
    );
    final sanitized = await store.read();
    expect(sanitized, isNotNull);
    expect(sanitized!.spotId, isNull);
    expect(sanitized.timeWindowMinutes, 60);
    expect(sanitized.maxMembers, 4);
    expect(sanitized.distanceMinKm, isNull);
    expect(sanitized.distanceMaxKm, isNull);
    expect(sanitized.paceMinS, isNull);
    expect(sanitized.paceMaxS, isNull);

    await prefs.setString(
      SharedPreferencesQuickMatchDraftStore.storageKey,
      jsonEncode(<String, dynamic>{
        'distance_min_km': 8,
        'distance_max_km': null,
        'pace_min_s': 480,
        'pace_max_s': null,
      }),
    );
    final openEnded = await store.read();
    expect(openEnded!.distanceMinKm, 8);
    expect(openEnded.distanceMaxKm, isNull);
    expect(openEnded.paceMinS, 480);
    expect(openEnded.paceMaxS, isNull);

    await store.clear();
    expect(await store.read(), isNull);
  });

  testWidgets('快速匹配 sheet 用上次偏好预填集合点、时间窗、距离、配速与人数', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      SharedPreferencesQuickMatchDraftStore.storageKey,
      jsonEncode(
        const QuickMatchDraft(
          spotId: 'library',
          timeWindowMinutes: 120,
          maxMembers: 7,
          distanceMinKm: 5,
          distanceMaxKm: 8,
          paceMinS: 390,
          paceMaxS: 480,
        ).toJson(),
      ),
    );
    await _openSheet(
      tester,
      matchmaker: _FakeMatchmaker(),
      draftStore: const SharedPreferencesQuickMatchDraftStore(),
    );

    _expectRowText(tester, 'quick-match-spot-row', '图书馆');
    _expectRowText(tester, 'quick-match-time-row', '120 分钟内出发');
    _expectRowText(tester, 'quick-match-distance-row', '5–8 km');
    _expectRowText(tester, 'quick-match-pace-row', '6\'30"–8\'00"');
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('quick-match-max-value')))
          .data,
      '7 人',
    );
  });

  testWidgets('点恢复默认：表单回到默认范围并清除本机保存的偏好', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      SharedPreferencesQuickMatchDraftStore.storageKey,
      jsonEncode(
        const QuickMatchDraft(
          spotId: 'library',
          timeWindowMinutes: 120,
          maxMembers: 7,
          distanceMinKm: 5,
          distanceMaxKm: 8,
          paceMinS: 390,
          paceMaxS: 480,
        ).toJson(),
      ),
    );
    const store = SharedPreferencesQuickMatchDraftStore();
    await _openSheet(tester, matchmaker: _FakeMatchmaker(), draftStore: store);
    _expectRowText(tester, 'quick-match-spot-row', '图书馆');
    _expectRowText(tester, 'quick-match-distance-row', '5–8 km');

    await tester.tap(find.byKey(const ValueKey('quick-match-reset')));
    await tester.pumpAndSettle();

    _expectRowText(tester, 'quick-match-spot-row', '田径场');
    _expectRowText(tester, 'quick-match-time-row', '60 分钟内出发');
    _expectRowText(tester, 'quick-match-distance-row', '不限');
    _expectRowText(tester, 'quick-match-pace-row', '不限');
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('quick-match-max-value')))
          .data,
      '4 人',
    );
    expect(await store.read(), isNull);
  });

  testWidgets('保存的集合点不在当前校区时回退到第一个集合点', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      SharedPreferencesQuickMatchDraftStore.storageKey,
      jsonEncode(
        const QuickMatchDraft(
          spotId: 'another-campus-spot',
          timeWindowMinutes: 30,
          maxMembers: 6,
        ).toJson(),
      ),
    );
    await _openSheet(
      tester,
      matchmaker: _FakeMatchmaker(),
      draftStore: const SharedPreferencesQuickMatchDraftStore(),
    );

    _expectRowText(tester, 'quick-match-spot-row', '田径场');
    _expectRowText(tester, 'quick-match-time-row', '30 分钟内出发');
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('quick-match-max-value')))
          .data,
      '6 人',
    );
  });

  testWidgets('开始匹配会保存本次选择，再次打开自动带回', (tester) async {
    final matchmaker = _FakeMatchmaker();
    await _openSheet(tester, matchmaker: matchmaker);

    _expectRowText(tester, 'quick-match-time-row', '60 分钟内出发');
    _expectRowText(tester, 'quick-match-distance-row', '不限');
    _expectRowText(tester, 'quick-match-pace-row', '不限');

    await tester.tap(find.byKey(const ValueKey('quick-match-time-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quick-match-time-30')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('quick-match-distance-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quick-match-distance-1')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('quick-match-pace-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quick-match-pace-1')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('quick-match-max-plus')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('quick-match-submit')));
    await tester.pumpAndSettle();

    final request = matchmaker.lastRequest!;
    expect(request.spotId, 'track');
    expect(request.timeWindowMinutes, 30);
    expect(request.distanceMinKm, 3);
    expect(request.distanceMaxKm, 5);
    expect(request.paceMinS, 300);
    expect(request.paceMaxS, 390);
    expect(request.maxMembers, 5);
    expect(_lastResult, isNotNull);

    final saved = await const SharedPreferencesQuickMatchDraftStore().read();
    expect(saved, isNotNull);
    expect(saved!.spotId, 'track');
    expect(saved.timeWindowMinutes, 30);
    expect(saved.distanceMinKm, 3);
    expect(saved.distanceMaxKm, 5);
    expect(saved.paceMinS, 300);
    expect(saved.paceMaxS, 390);
    expect(saved.maxMembers, 5);

    await _openSheet(tester, matchmaker: matchmaker);
    _expectRowText(tester, 'quick-match-time-row', '30 分钟内出发');
    _expectRowText(tester, 'quick-match-distance-row', '3–5 km');
    _expectRowText(tester, 'quick-match-pace-row', '5\'00"–6\'30"');
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('quick-match-max-value')))
          .data,
      '5 人',
    );
  });

  testWidgets('偏好读写失败时仍能正常打开并开始匹配', (tester) async {
    final matchmaker = _FakeMatchmaker();
    await _openSheet(
      tester,
      matchmaker: matchmaker,
      draftStore: const _ThrowingDraftStore(),
    );

    _expectRowText(tester, 'quick-match-spot-row', '田径场');
    _expectRowText(tester, 'quick-match-time-row', '60 分钟内出发');
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('quick-match-max-value')))
          .data,
      '4 人',
    );

    await tester.tap(find.byKey(const ValueKey('quick-match-submit')));
    await tester.pumpAndSettle();
    expect(matchmaker.lastRequest, isNotNull);
    expect(_lastResult, isNotNull);
  });

  test('清除本地房间数据时一并清掉快速匹配偏好', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      SharedPreferencesQuickMatchDraftStore.storageKey,
      jsonEncode(const QuickMatchDraft(timeWindowMinutes: 30).toJson()),
    );
    final repository = LocalRoomRepository(
      preferences: prefs,
      clock: () => DateTime.utc(2026, 12, 17, 10),
    );
    await repository.clear();
    expect(
      prefs.getString(SharedPreferencesQuickMatchDraftStore.storageKey),
      isNull,
    );
  });
}
