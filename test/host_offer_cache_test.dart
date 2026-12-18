import 'dart:io';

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

  test('成员 token 与端点列表复用只读缓存，成员或端点变化后失效', () {
    var now = DateTime.utc(2026, 12, 18, 10);
    final session = LocalRoomHostSession(
      room: _room(),
      campusName: '广州大学',
      clock: () => now,
      requireApproval: true,
      lease: const Duration(seconds: 45),
    );
    addTearDown(session.dispose);

    final emptyTokens = session.memberTokens;
    final emptyEndpoints = session.memberEndpoints;
    expect(session.memberTokens, same(emptyTokens));
    expect(session.memberEndpoints, same(emptyEndpoints));
    expect(emptyTokens, isEmpty);
    expect(emptyEndpoints, isEmpty);

    // 待审批申请不算成员，不触发成员缓存失效。
    session.handleJoin('token-aaaa');
    expect(session.memberTokens, same(emptyTokens));
    expect(session.approve('token-aaaa'), isTrue);
    final tokensA = session.memberTokens;
    expect(tokensA, isNot(same(emptyTokens)));
    expect(tokensA, {'token-aaaa'});
    expect(() => tokensA.add('token-x'), throwsA(isA<UnsupportedError>()));
    final noEndpoint = session.memberEndpoints;
    expect(session.memberEndpoints, same(noEndpoint));
    expect(noEndpoint, isEmpty);

    // 首次上报端点生成新列表；同端点重复上报复用缓存，token 集合缓存不受影响。
    final address = InternetAddress('192.168.1.20');
    session.updateEndpoint('token-aaaa', address, 50001);
    final endpoint1 = session.memberEndpoints;
    expect(endpoint1, isNot(same(noEndpoint)));
    expect(endpoint1.single.token, 'token-aaaa');
    expect(endpoint1.single.port, 50001);
    expect(session.memberEndpoints, same(endpoint1));
    expect(
      () => endpoint1.add(endpoint1.first),
      throwsA(isA<UnsupportedError>()),
    );
    expect(session.memberTokens, same(tokensA));
    session.updateEndpoint('token-aaaa', address, 50001);
    expect(session.memberEndpoints, same(endpoint1));

    // 端口变化：端点缓存失效，token 集合缓存继续复用。
    session.updateEndpoint('token-aaaa', address, 50002);
    final endpoint2 = session.memberEndpoints;
    expect(endpoint2, isNot(same(endpoint1)));
    expect(endpoint2.single.port, 50002);
    expect(session.memberTokens, same(tokensA));

    // 新成员获批：两个缓存都失效并反映新成员。
    session.handleJoin('token-bbbb');
    expect(session.approve('token-bbbb'), isTrue);
    final tokensAB = session.memberTokens;
    expect(tokensAB, isNot(same(tokensA)));
    expect(tokensAB, {'token-aaaa', 'token-bbbb'});
    final endpointAfterApprove = session.memberEndpoints;
    expect(endpointAfterApprove, isNot(same(endpoint2)));
    expect(endpointAfterApprove.single.token, 'token-aaaa');

    // 成员续期时换了端点也要失效。
    session.updateEndpoint('token-bbbb', address, 50003);
    final endpointBoth = session.memberEndpoints;
    expect(endpointBoth, hasLength(2));
    expect(session.memberEndpoints, same(endpointBoth));

    // 主动退出立即移除。
    session.handleLeave('token-bbbb');
    final tokensAfterLeave = session.memberTokens;
    expect(tokensAfterLeave, isNot(same(tokensAB)));
    expect(tokensAfterLeave, {'token-aaaa'});
    expect(session.memberEndpoints, hasLength(1));

    // 租约过期被 sweep 清理后缓存同步失效。
    now = now.add(const Duration(seconds: 46));
    session.sweep();
    final tokensAfterSweep = session.memberTokens;
    expect(tokensAfterSweep, isNot(same(tokensAfterLeave)));
    expect(tokensAfterSweep, isEmpty);
  });
}
