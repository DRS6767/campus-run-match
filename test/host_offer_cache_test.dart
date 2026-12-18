import 'package:campus_run_match/features/room/data/local_room_host.dart';
import 'package:campus_run_match/features/room/domain/lan_room_protocol.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:flutter_test/flutter_test.dart';

RunRoom _room() {
  final createdAt = DateTime.utc(2026, 12, 18, 9);
  return RunRoom(
    id: 'room_123456',
    code: '123456',
    campusId: 'gzdx-dxc',
    spotId: 'track',
    spotName: '田径场',
    startAt: DateTime.utc(2026, 12, 18, 12),
    distanceKm: 5,
    paceText: "5'30\"",
    maxMembers: 4,
    note: '轻松跑',
    hostDeviceId: 'device-1',
    createdAt: createdAt,
    expiresAt: createdAt.add(const Duration(hours: 24)),
  );
}

void main() {
  test('offer 载荷内容不变时复用同一份字节，状态变化后失效重编', () {
    final now = DateTime.utc(2026, 12, 18, 10);
    final session = LocalRoomHostSession(
      room: _room(),
      campusName: '广州大学',
      clock: () => now,
    );
    addTearDown(session.dispose);

    final first = session.offerPayload();
    final second = session.offerPayload();
    expect(identical(first, second), isTrue);
    final bleBefore = session.bleOfferPayload();
    expect(identical(bleBefore, session.bleOfferPayload()), isTrue);

    // 新成员加入 → 人数变化 → 载荷必须重编
    final ack = session.handleJoin(
      'token-aaaa',
      profile: <String, String>{'nickname': '小明'},
    );
    expect(ack.accepted, isTrue);
    final afterJoin = session.offerPayload();
    expect(identical(first, afterJoin), isFalse);
    final bleAfter = session.bleOfferPayload();
    expect(identical(bleBefore, bleAfter), isFalse);
    expect(identical(bleAfter, session.bleOfferPayload()), isTrue);
    final offer = decodeLanMessage(afterJoin);
    expect(offer, isA<LanOffer>());
    expect((offer as LanOffer).room.joinedCount, 2);
    expect(identical(afterJoin, session.offerPayload()), isTrue);

    // 房主改备注 → 载荷重编
    session.updateRoom(session.room.copyWith(note: '慢跑'));
    final afterEdit = session.offerPayload();
    expect(identical(afterJoin, afterEdit), isFalse);
    expect((decodeLanMessage(afterEdit) as LanOffer).room.note, '慢跑');

    // 房主资料变化 → 载荷重编
    session.updateHostSummary(<String, String>{'nickname': '阿升'});
    final afterSummary = session.offerPayload();
    expect(identical(afterEdit, afterSummary), isFalse);
    expect(
      (decodeLanMessage(afterSummary) as LanOffer).hostSummary['nickname'],
      '阿升',
    );
  });

  test('聊天历史返回缓存的只读视图，新消息立即可见且外部不可改', () {
    final now = DateTime.utc(2026, 12, 18, 10);
    final session = LocalRoomHostSession(
      room: _room(),
      campusName: '广州大学',
      clock: () => now,
    );
    addTearDown(session.dispose);

    final view = session.chat.history;
    expect(session.chat.history, same(view));
    expect(view, isEmpty);

    final result = session.chat.postHostMessage('出发啦');
    expect(result.ok, isTrue);
    expect(session.chat.history, same(view));
    expect(view.single.text, '出发啦');
    expect(() => view.add(view.first), throwsA(isA<UnsupportedError>()));
  });
}
