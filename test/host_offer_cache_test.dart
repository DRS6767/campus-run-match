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

  test('申请列表复用已排序只读缓存，申请状态变化时失效重算', () {
    var now = DateTime.utc(2026, 12, 18, 10);
    final session = LocalRoomHostSession(
      room: _room(),
      campusName: '广州大学',
      clock: () => now,
      requireApproval: true,
      pendingTtl: const Duration(seconds: 30),
    );
    addTearDown(session.dispose);

    final empty = session.applicants;
    expect(session.applicants, same(empty));
    expect(empty, isEmpty);

    session.handleJoin('token-bbbb', profile: {'nickname': '小红'});
    final withFirst = session.applicants;
    expect(withFirst, isNot(same(empty)));
    expect(session.applicants, same(withFirst));
    expect(withFirst.single.token, 'token-bbbb');
    expect(
      () => withFirst.add(withFirst.first),
      throwsA(isA<UnsupportedError>()),
    );

    now = now.add(const Duration(seconds: 1));
    session.handleJoin('token-cccc', profile: {'nickname': '小刚'});
    final withBoth = session.applicants;
    expect(withBoth, isNot(same(withFirst)));
    expect(withBoth.map((a) => a.token).toList(), ['token-cccc', 'token-bbbb']);

    // 同意移除申请、拒绝更新状态都会立即失效缓存。
    expect(session.approve('token-bbbb'), isTrue);
    final afterApprove = session.applicants;
    expect(afterApprove, isNot(same(withBoth)));
    expect(afterApprove.single.token, 'token-cccc');

    expect(session.reject('token-cccc'), isTrue);
    final afterReject = session.applicants;
    expect(afterReject, isNot(same(afterApprove)));
    expect(afterReject.single.status, 'rejected');

    // 待审批申请超过 TTL 后 sweep 置为过期，再过 2 倍 TTL 被清理并通知刷新。
    now = now.add(const Duration(seconds: 1));
    session.handleJoin('token-dddd', profile: {'nickname': '小刚'});
    final withPending = session.applicants;
    expect(withPending.first.token, 'token-dddd');
    now = now.add(const Duration(seconds: 31));
    session.sweep();
    final afterExpire = session.applicants;
    expect(afterExpire, isNot(same(withPending)));
    expect(afterExpire.first.status, 'expired');
    now = now.add(const Duration(seconds: 31));
    session.sweep();
    final afterClean = session.applicants;
    expect(afterClean, isNot(same(afterExpire)));
    expect(afterClean.single.token, 'token-cccc');

    session.handleLeave('token-cccc');
    expect(session.applicants, isEmpty);
  });
}
