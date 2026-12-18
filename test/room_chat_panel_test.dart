import 'dart:async';

import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/features/room/data/lan_room_finder.dart';
import 'package:campus_run_match/features/room/data/room_chat_service.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/domain/room_chat.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:campus_run_match/features/room/presentation/room_detail_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime _now = DateTime.utc(2026, 12, 17, 10);

RunRoom _room() {
  final created = DateTime.utc(2026, 12, 17, 9);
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
    hostDeviceId: 'host-1',
    createdAt: created,
    expiresAt: created.add(const Duration(hours: 24)),
  );
}

class _FakeJoinedRepository implements RoomRepository, RoomJoinedSessionAware {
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
  Future<List<RunRoom>> listAll() async => const <RunRoom>[];

  @override
  Future<void> leave(String roomId) async {}

  @override
  Future<void> clear() async {}

  @override
  Future<JoinedRoomSession?> joinedSessionFor(String roomId) async {
    final room = _room();
    return JoinedRoomSession(
      code: room.code,
      token: 'member_token_123456',
      target: LanRoom(
        room: room,
        campusName: '广州大学 · 大学城校区',
        hostSummary: const <String, String>{'username': '房主'},
      ),
      profileSummary: const <String, String>{'username': '阿升'},
    );
  }
}

class _FakeChatChannel implements RoomChatChannel {
  _FakeChatChannel({this.failStart = false});

  final bool failStart;
  final StreamController<RoomChatMessage> _controller =
      StreamController<RoomChatMessage>.broadcast();
  final List<RoomChatMessage> _history = <RoomChatMessage>[];
  final List<String> sent = <String>[];
  int startCalls = 0;
  int stopCalls = 0;

  @override
  Stream<RoomChatMessage> get messages => _controller.stream;

  @override
  List<RoomChatMessage> get history =>
      List<RoomChatMessage>.unmodifiable(_history);

  @override
  Future<void> start() async {
    startCalls++;
    if (failStart) throw StateError('chat start failed');
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    if (!_controller.isClosed) await _controller.close();
  }

  @override
  Future<ChatSendResult> send(String text) async {
    sent.add(text);
    final message = RoomChatMessage(
      id: 'mine-${sent.length}',
      from: '阿升',
      text: text,
      at: _now,
      mine: true,
    );
    _history.add(message);
    _controller.add(message);
    return ChatSendResult(ok: true, message: message);
  }

  void receive(RoomChatMessage message) {
    _history.add(message);
    _controller.add(message);
  }
}

Future<void> _pumpJoined(
  WidgetTester tester, {
  required RoomChatChannel Function(JoinedRoomSession session) factory,
  _FakeJoinedRepository? repository,
}) async {
  await tester.pumpWidget(
    CupertinoApp(
      theme: AppTheme.light(),
      home: RoomDetailPage(
        room: _room(),
        campusName: '广州大学 · 大学城校区',
        repository: repository ?? _FakeJoinedRepository(),
        clock: () => _now,
        joinedMember: true,
        hostSummary: const <String, String>{'username': '房主'},
        chatChannelFactory: factory,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollToChat(WidgetTester tester) async {
  await tester.drag(find.byType(ListView).first, const Offset(0, -1000));
  await tester.pumpAndSettle();
  final input = find.byKey(const ValueKey('chat-input'));
  expect(input, findsOneWidget);
  await tester.ensureVisible(input);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('聊天室新消息只局部刷新并去重', (tester) async {
    final channel = _FakeChatChannel();
    await _pumpJoined(tester, factory: (_) => channel);
    await _scrollToChat(tester);

    expect(find.byKey(const ValueKey('room-chat-title')), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('room-chat-connection')))
          .data,
      '本地直连',
    );

    final titleBeforeComposer = tester.widget<Text>(
      find.byKey(const ValueKey('room-chat-title')),
    );

    // 空消息只刷新输入区提示，不重建整页。
    await tester.tap(find.byKey(const ValueKey('chat-send')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('chat-hint'))).data,
      '消息不能为空',
    );
    expect(
      identical(
        titleBeforeComposer,
        tester.widget<Text>(find.byKey(const ValueKey('room-chat-title'))),
      ),
      isTrue,
    );

    await tester.enterText(find.byKey(const ValueKey('chat-input')), '一起跑');
    await tester.tap(find.byKey(const ValueKey('chat-send')));
    await tester.pumpAndSettle();
    expect(channel.sent, ['一起跑']);
    expect(find.byKey(const ValueKey('chat-hint')), findsNothing);
    expect(find.byKey(const ValueKey('chat-message-0')), findsOneWidget);
    expect(find.text('一起跑'), findsOneWidget);
    expect(
      identical(
        titleBeforeComposer,
        tester.widget<Text>(find.byKey(const ValueKey('room-chat-title'))),
      ),
      isTrue,
    );

    // 捕获静态标题 widget 实例：新消息只触发气泡区域的局部重建，
    // 页面其它部分不重新构建。
    final titleBefore = tester.widget<Text>(
      find.byKey(const ValueKey('room-chat-title')),
    );

    // 重复消息 id 被忽略，不产生第二个气泡。
    final sentMessage = channel.history.single;
    channel.receive(
      RoomChatMessage(
        id: sentMessage.id,
        from: sentMessage.from,
        text: sentMessage.text,
        at: sentMessage.at,
        mine: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('一起跑'), findsOneWidget);

    // 新消息到达后，标题仍是同一个 widget 实例。
    expect(
      identical(
        titleBefore,
        tester.widget<Text>(find.byKey(const ValueKey('room-chat-title'))),
      ),
      isTrue,
    );

    channel.receive(
      RoomChatMessage(
        id: 'm2',
        from: '小明',
        text: '马上到',
        at: DateTime.utc(2026, 12, 17, 10, 31),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-message-1')), findsOneWidget);
    expect(find.text('马上到'), findsOneWidget);
    expect(
      identical(
        titleBefore,
        tester.widget<Text>(find.byKey(const ValueKey('room-chat-title'))),
      ),
      isTrue,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('成员聊天通道启动失败后清理通道并可重试连接', (tester) async {
    final failing = _FakeChatChannel(failStart: true);
    final healthy = _FakeChatChannel();
    var created = 0;
    await _pumpJoined(
      tester,
      factory: (_) {
        created++;
        return created == 1 ? failing : healthy;
      },
    );
    await _scrollToChat(tester);

    expect(created, 1);
    expect(failing.startCalls, 1);
    expect(find.byKey(const ValueKey('room-chat-status')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-hint')), findsOneWidget);
    expect(find.byKey(const ValueKey('room-chat-retry')), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('room-chat-connection')))
          .data,
      '连接中…',
    );

    await tester.tap(find.byKey(const ValueKey('room-chat-retry')));
    await tester.pumpAndSettle();

    expect(created, 2);
    expect(healthy.startCalls, 1);
    expect(find.byKey(const ValueKey('room-chat-retry')), findsNothing);
    expect(find.byKey(const ValueKey('room-chat-status')), findsNothing);
    expect(find.byKey(const ValueKey('chat-hint')), findsNothing);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('room-chat-connection')))
          .data,
      '本地直连',
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
