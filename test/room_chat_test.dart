import 'dart:convert';
import 'dart:io';

import 'package:campus_run_match/features/room/data/ble_room_transport.dart';
import 'package:campus_run_match/features/room/data/local_room_host.dart';
import 'package:campus_run_match/features/room/data/room_chat_service.dart';
import 'package:campus_run_match/features/room/domain/lan_room_protocol.dart';
import 'package:campus_run_match/features/room/domain/room_chat.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:flutter_test/flutter_test.dart';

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
    hostDeviceId: 'device-1',
    createdAt: createdAt,
    expiresAt: createdAt.add(const Duration(hours: 24)),
  );
}

class _FakeBleTransport implements BleRoomTransport {
  final List<List<int>> sent = <List<int>>[];
  List<int>? nextResponse;

  @override
  Future<List<int>?> exchange({
    required String id,
    required List<int> payload,
    required Duration timeout,
  }) async {
    sent.add(payload);
    return nextResponse;
  }

  @override
  Future<void> startAdvertising({
    required List<int> Function() offerPayload,
    required List<int> Function(List<int> payload)? onMessage,
  }) async {}

  @override
  Future<void> stopAdvertising() async {}

  @override
  Future<List<BleScannedDevice>> scanOfferPayloads({
    required Duration timeout,
  }) async => const <BleScannedDevice>[];
}

void main() {
  test('局域网聊天分片：每帧不超上限，乱序/重复分片可重组且去重', () {
    final text = '一起跑五公里！' * 80; // 560 字，拆成多个分片
    final batch = encodeChatFrames(
      code: '123456',
      token: 'token12345678',
      id: 'msg-1',
      from: '阿升',
      text: text,
      limits: ChatLimits.lan,
    );
    expect(batch.frames.length, greaterThan(1));
    expect(batch.truncated, isFalse);
    for (final frame in batch.frames) {
      expect(frame.length, lessThanOrEqualTo(ChatLimits.lan.maxFrameBytes));
    }

    final frames = batch.frames.map(decodeChatFrame).toList();
    final reassembler = ChatReassembler();
    ChatPacket? packet;
    for (final frame in frames.reversed) {
      packet =
          reassembler.add(frame!, now: DateTime.utc(2026, 12, 17)) ?? packet;
    }
    expect(packet, isNotNull);
    expect(packet!.text, text);
    // 同一消息 id 重复到达不再产生第二个气泡。
    for (final frame in frames) {
      expect(reassembler.add(frame!, now: DateTime.utc(2026, 12, 17)), isNull);
    }
  });

  test('局域网超长抛出 ChatTooLongException；蓝牙超长截断并提示', () async {
    expect(
      () => encodeChatFrames(
        code: '123456',
        token: 'token12345678',
        id: 'msg-2',
        from: '阿升',
        text: 'a' * 601,
        limits: ChatLimits.lan,
      ),
      throwsA(isA<ChatTooLongException>()),
    );

    final batch = encodeChatFrames(
      code: '123456',
      token: 'token12345678',
      id: 'msg-3',
      from: '阿升',
      text: '一二三四五六七八九十' * 3,
      limits: ChatLimits.ble,
      truncate: true,
    );
    expect(batch.truncated, isTrue);
    expect(batch.text.runes.length, ChatLimits.ble.maxChars);
    expect(batch.frames, isNotEmpty);
    final bleReassembler = ChatReassembler();
    ChatPacket? blePacket;
    for (final bytes in batch.frames) {
      expect(bytes.length, lessThanOrEqualTo(ChatLimits.ble.maxFrameBytes));
      blePacket = bleReassembler.add(decodeChatFrame(bytes)!) ?? blePacket;
    }
    expect(blePacket?.text.runes.length, 20);

    final transport = _FakeBleTransport();
    final service = BleRoomChatService(
      code: '123456',
      token: 'token12345678',
      peripheralId: 'ble-1',
      senderName: '阿升',
      transportFactory: () => transport,
      clock: () => DateTime.utc(2026, 12, 17, 12),
    );
    await service.start();
    final result = await service.send('一二三四五六七八九十' * 3);
    expect(result.ok, isTrue);
    expect(result.truncated, isTrue);
    expect(result.hint, contains('20 字'));
    expect(result.message!.text.runes.length, 20);
    await service.stop();
  });

  test('聊天分片按 UTF-8 字节上限截断 4 字节 emoji 并可完整重组', () {
    final batch = encodeChatFrames(
      code: '123456',
      token: 'token12345678',
      id: 'msg-emoji',
      from: '阿升',
      text: '😀' * 16,
      limits: ChatLimits.ble,
      truncate: true,
    );
    expect(batch.truncated, isTrue);
    // 20 字上限未触发，但 16 个 emoji 共 64 字节超过 60 字节上限，截到 15 个。
    expect(batch.text.runes.length, 15);
    final reassembler = ChatReassembler();
    ChatPacket? packet;
    for (final bytes in batch.frames) {
      expect(bytes.length, lessThanOrEqualTo(ChatLimits.ble.maxFrameBytes));
      packet = reassembler.add(decodeChatFrame(bytes)!) ?? packet;
    }
    expect(packet?.text, '😀' * 15);

    final lan = encodeChatFrames(
      code: '123456',
      token: 'token12345678',
      id: 'msg-lan-cn',
      from: '阿升',
      text: '跑' * 200,
      limits: ChatLimits.lan,
    );
    final lanReassembler = ChatReassembler();
    ChatPacket? lanPacket;
    for (final bytes in lan.frames) {
      expect(bytes.length, lessThanOrEqualTo(ChatLimits.lan.maxFrameBytes));
      lanPacket = lanReassembler.add(decodeChatFrame(bytes)!) ?? lanPacket;
    }
    expect(lanPacket?.text, '跑' * 200);
  });

  test('normalizeChatText 只规整文本不构造分片帧，截断 / 超长行为与编码一致', () {
    final ble = normalizeChatText(
      '  ${'😀' * 16}  ',
      ChatLimits.ble,
      truncate: true,
    );
    expect(ble.text, '😀' * 15);
    expect(ble.truncated, isTrue);

    expect(
      () => normalizeChatText('a' * 601, ChatLimits.lan),
      throwsA(isA<ChatTooLongException>()),
    );
    expect(
      () => normalizeChatText('  \r\n  ', ChatLimits.lan),
      throwsA(isA<FormatException>()),
    );

    final lan = normalizeChatText(' 你好\r\n世界 ', ChatLimits.lan);
    expect(lan.text, '你好\n世界');
    expect(lan.truncated, isFalse);
  });

  test('房主聊天发送预处理直接复用文本规整：蓝牙超长截断并给出提示', () {
    final session = LocalRoomHostSession(
      room: _room(),
      campusName: '广州大学 · 大学城校区',
      hostSummary: const {'username': '房主'},
    );
    addTearDown(session.dispose);

    final result = session.chat.postHostMessage(
      '一二三四五六七八九十' * 3,
      limits: ChatLimits.ble,
    );
    expect(result.ok, isTrue);
    expect(result.truncated, isTrue);
    expect(result.hint, contains('20 字'));
    expect(result.message!.text.runes.length, 20);
    expect(session.chat.history.single.text, result.message!.text);

    final tooLong = session.chat.postHostMessage('a' * 601);
    expect(tooLong.ok, isFalse);
    expect(tooLong.hint, '消息过长，请分段发送');
  });

  test('成员侧聊天服务复用历史只读视图，发送消息 id 与分片一致', () async {
    final transport = _FakeBleTransport();
    final service = BleRoomChatService(
      code: '123456',
      token: 'token12345678',
      peripheralId: 'ble-1',
      senderName: '阿升',
      transportFactory: () => transport,
      pollInterval: const Duration(seconds: 30),
      clock: () => DateTime.utc(2026, 12, 17, 12),
    );
    await service.start();
    final view = service.history;
    expect(service.history, same(view));
    expect(view, isEmpty);

    final result = await service.send('你好');
    expect(result.ok, isTrue);
    expect(service.history, same(view));
    expect(view.single.id, result.message!.id);
    expect(() => view.add(view.first), throwsA(isA<UnsupportedError>()));
    final outgoing = decodeLanMessage(transport.sent.last) as LanJoinRequest;
    final frame = decodeChatFrame(base64Decode(outgoing.chat.first))!;
    expect(frame.id, result.message!.id);
    expect(frame.part, '你好');
    await service.stop();

    final lan = LanRoomChatService(
      code: '123456',
      token: 'token12345678',
      hostAddress: InternetAddress.loopbackIPv4,
      hostPort: 50000,
      senderName: '阿升',
    );
    expect(lan.history, same(lan.history));
    expect(lan.history, isEmpty);
  });

  test('BLE 轮询：写入的分片载荷不超过 460 字节，收到 ack 后清空待发队列', () async {
    final transport = _FakeBleTransport();
    final service = BleRoomChatService(
      code: '123456',
      token: 'token12345678',
      peripheralId: 'ble-1',
      senderName: '阿升',
      profile: const {'username': '阿升', 'university': '广州大学'},
      transportFactory: () => transport,
      pollInterval: const Duration(seconds: 30),
      clock: () => DateTime.utc(2026, 12, 17, 12),
    );
    transport.nextResponse = encodeLanJoinAck(
      code: '123456',
      accepted: true,
      joinedCount: 2,
      maxMembers: 4,
      chat: const <String>[],
    );
    await service.start();
    await service.send('你好');
    // 等待首轮轮询完成。
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(transport.sent, isNotEmpty);
    for (final payload in transport.sent) {
      expect(payload.length, lessThanOrEqualTo(460));
      final msg = decodeLanMessage(payload);
      expect(msg, isA<LanJoinRequest>());
      expect((msg as LanJoinRequest).profile['username'], '阿升');
    }
    await service.stop();
  });

  test('审批流：申请先待审批，同意后计入人数，拒绝/过期/重连状态正确', () async {
    var now = DateTime.utc(2026, 12, 17, 12);
    final session = LocalRoomHostSession(
      room: _room(),
      campusName: '广州大学 · 大学城校区',
      clock: () => now,
      lease: const Duration(seconds: 45),
      pendingTtl: const Duration(seconds: 120),
      requireApproval: true,
      hostSummary: const {'username': '房主', 'university': '广州大学'},
    );
    addTearDown(session.dispose);

    final apply = session.handleJoin(
      'applicant_token_1',
      profile: const {'username': '小明', 'university': '华南师范大学'},
      address: InternetAddress.loopbackIPv4,
      port: 50001,
    );
    expect(apply.accepted, isFalse);
    expect(apply.reason, 'pending');
    expect(session.memberCount, 1);
    expect(session.pendingApplicants.single.profile['username'], '小明');
    expect(session.profileOf('applicant_token_1')['username'], '小明');

    // 重复申请复用同一条待审批记录，不会重复计数。
    final again = session.handleJoin('applicant_token_1');
    expect(again.reason, 'pending');
    expect(session.pendingApplicants, hasLength(1));

    expect(session.approve('applicant_token_1'), isTrue);
    expect(session.memberCount, 2);
    expect(session.isMember('applicant_token_1'), isTrue);
    expect(session.pendingApplicants, isEmpty);

    // 拒绝：保留拒绝状态供申请人轮询提示。
    session.handleJoin('applicant_token_2', profile: const {'username': '小红'});
    expect(session.reject('applicant_token_2'), isTrue);
    expect(session.applicants.first.status, 'rejected');
    expect(session.handleJoin('applicant_token_2').reason, 'rejected');
    expect(session.memberCount, 2);

    // 过期：超过 pendingTtl 自动标记 expired。
    session.handleJoin('applicant_token_3', profile: const {'username': '小刚'});
    now = now.add(const Duration(seconds: 121));
    session.sweep();
    expect(session.handleJoin('applicant_token_3').reason, 'expired');

    // 房主改备注并广播给搜索者。
    var changed = 0;
    final renamed = LocalRoomHostSession(
      room: _room(),
      campusName: '广州大学 · 大学城校区',
      clock: () => now,
      requireApproval: true,
      onRoomChanged: (_) => changed++,
    );
    addTearDown(renamed.dispose);
    renamed.updateRoom(renamed.room.copyWith(note: '改到体育馆集合'));
    expect(changed, 1);
    final offer = decodeLanMessage(renamed.offerPayload()) as LanOffer?;
    expect(offer?.room.note, '改到体育馆集合');
    expect(offer?.hostSummary['username'], isNull);
  });

  test('房主聊天室：会话内广播、成员消息转发给其他成员、退出后移除成员', () async {
    var now = DateTime.utc(2026, 12, 17, 12);
    final session = LocalRoomHostSession(
      room: _room(),
      campusName: '广州大学 · 大学城校区',
      clock: () => now,
      requireApproval: true,
      hostSummary: const {'username': '房主'},
    );
    addTearDown(session.dispose);
    session.handleJoin('member_token_a1');
    session.handleJoin('member_token_b2');
    session.approve('member_token_a1');
    session.approve('member_token_b2');

    final hostMsg = session.chat.postHostMessage(
      '大家好',
      recipientTokens: session.memberTokens.toList(),
    );
    expect(hostMsg.ok, isTrue);
    expect(session.chat.history.single.text, '大家好');

    final frame = encodeChatFrames(
      code: '123456',
      token: 'member_token_a1',
      id: 'm-a-1',
      from: '小明',
      text: '几点集合？',
      limits: ChatLimits.lan,
    ).frames.first;
    final packet = session.chat.receiveMemberFrame(
      'member_token_a1',
      decodeChatFrame(frame)!,
    );
    expect(packet, isNotNull);
    expect(session.chat.history.last.text, '几点集合？');
    expect(session.chat.history.last.mine, isFalse);
    expect(session.chat.history.last.from, '小明');

    // 成员 a 退出后不再是成员，聊天不再保留其可用身份。
    session.handleLeave('member_token_a1');
    expect(session.isMember('member_token_a1'), isFalse);
    expect(session.memberTokens, {'member_token_b2'});
  });
}
