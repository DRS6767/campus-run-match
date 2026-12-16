import 'package:campus_run_match/features/campus/data/campus_selection_store.dart';
import 'package:campus_run_match/features/campus/domain/campus_selection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const store = CampusSelectionStore();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('没存过时 read 返回 null', () async {
    expect(await store.read(), isNull);
  });

  test('save 后可原样读回（含 manual 标记）', () async {
    final selection = CampusSelection(
      campusId: 'gzdx-dxc',
      confirmedAt: DateTime.utc(2026, 12, 17, 9, 30),
      manual: true,
    );
    await store.save(selection);

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(CampusSelectionStore.storageKey);
    expect(raw, contains('"campusId":"gzdx-dxc"'));
    expect(raw, contains('"manual":true'));

    final back = await store.read();
    expect(back, selection);
    expect(back!.confirmedAt.isUtc, isTrue);
  });

  test('clear 后 read 返回 null', () async {
    await store.save(
      CampusSelection(
        campusId: 'gafa-dxc',
        confirmedAt: DateTime.utc(2026, 12, 17),
      ),
    );
    await store.clear();
    expect(await store.read(), isNull);
  });

  test('坏数据当没确认处理，不抛异常', () async {
    for (final bad in [
      '{not json',
      '[]',
      '{"campusId":""}',
      '{"campusId":"gzdx-dxc"}',
      '{"campusId":"gzdx-dxc","confirmedAt":"not-a-date"}',
      '{"campusId":123,"confirmedAt":"2026-12-17T00:00:00Z"}',
    ]) {
      SharedPreferences.setMockInitialValues({
        CampusSelectionStore.storageKey: bad,
      });
      expect(await store.read(), isNull, reason: 'bad=$bad');
    }
  });

  test('缺少 manual 字段时默认 true', () async {
    SharedPreferences.setMockInitialValues({
      CampusSelectionStore.storageKey:
          '{"campusId":"gzdx-dxc","confirmedAt":"2026-12-17T00:00:00Z"}',
    });
    final selection = await store.read();
    expect(selection, isNotNull);
    expect(selection!.campusId, 'gzdx-dxc');
    expect(selection.manual, isTrue);
  });
}