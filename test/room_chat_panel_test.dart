import 'dart:async';

import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/core/widgets/glass.dart';
import 'package:campus_run_match/features/room/data/lan_room_finder.dart';
import 'package:campus_run_match/features/room/data/room_chat_service.dart';
import 'package:campus_run_match/features/room/data/room_repository.dart';
import 'package:campus_run_match/features/room/domain/room_chat.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:campus_run_match/features/room/presentation/room_chat_controller.dart';
import 'package:campus_run_match/features/room/presentation/room_chat_page.dart';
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
    maxMembers: 6,
    note: '轻松跑',
    hostDeviceId: 'host-1',
    createdAt: created,
    expiresAt: created.add(const Duration(hours: 24)),
    joinedCount: 3,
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
  final entry = find.byKey(const ValueKey('open-chat'));
  expect(entry, findsOneWidget);
  await tester.ensureVisible(entry);
  await tester.pumpAndSettle();
}

Future<void> _openChatPage(WidgetTester tester) async {
  await _scrollToChat(tester);
  await tester.tap(find.byKey(const ValueKey('open-chat')));
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('chat-title')), findsOneWidget);
}

void main() {
  test('群聊时间分隔格式', () {
    final now = DateTime(2026, 12, 17, 10);
    expect(formatChatTimestamp(DateTime(2026, 12, 17, 9, 5), now), '09:05');
    expect(
      formatChatTimestamp(DateTime(2026, 12, 16, 21, 30), now),
      '昨天 21:30',
    );
    expect(
      formatChatTimestamp(DateTime(2026, 12, 1, 8, 0), now),
      '12月1日 08:00',
    );
    expect(
      formatChatTimestamp(DateTime(2025, 12, 1, 8, 0), now),
      '2025年12月1日 08:00',
    );
  });

  testWidgets('房间聊天入口进入微信群聊页：发送、接收、去重与返回', (tester) async {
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
    expect(find.text('轻松跑 (3)'), findsOneWidget);
    expect(find.text('进入群聊'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('open-chat')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const ValueKey('chat-title'))).data,
      '轻松跑 (3)',
    );
    expect(find.text('你已加入群聊，可以开始聊天了'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-send')), findsNothing);
    expect(find.byKey(const ValueKey('chat-plus')), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('chat-input')), '一起跑');
    await tester.pump();
    expect(find.byKey(const ValueKey('chat-send')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat-send')));
    await tester.pumpAndSettle();

    expect(channel.sent, ['一起跑']);
    expect(find.byKey(const ValueKey('chat-message-0')), findsOneWidget);
    expect(find.text('一起跑'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-send')), findsNothing);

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

    // 对方消息：显示昵称、头像首字与左侧气泡。
    final titleBefore = tester.widget<Text>(
      find.byKey(const ValueKey('chat-title')),
    );
    final inputBefore = tester.widget(find.byKey(const ValueKey('chat-input')));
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
    expect(find.text('小明'), findsOneWidget);
    expect(find.text('小'), findsOneWidget);
    // 新消息只重建消息区：导航栏与输入区保持同一实例。
    expect(
      identical(
        tester.widget<Text>(find.byKey(const ValueKey('chat-title'))),
        titleBefore,
      ),
      isTrue,
    );
    expect(
      identical(
        tester.widget(find.byKey(const ValueKey('chat-input'))),
        inputBefore,
      ),
      isTrue,
    );

    // 返回房间详情。
    await tester.tap(find.byKey(const ValueKey('chat-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('room-chat-title')), findsOneWidget);
    expect(find.text('小明：马上到'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('房间详情聊天卡片：新消息不重建玻璃卡与群头像', (tester) async {
    final channel = _FakeChatChannel();
    await _pumpJoined(tester, factory: (_) => channel);
    await _scrollToChat(tester);

    final cardFinder = find.ancestor(
      of: find.byKey(const ValueKey('open-chat')),
      matching: find.byType(GlassCard),
    );
    expect(cardFinder, findsOneWidget);
    final cardBefore = tester.widget(cardFinder);
    final avatarBefore = tester.widget(find.byType(ChatGroupAvatar));

    channel.receive(
      RoomChatMessage(id: 'm-card-1', from: '小明', text: '到了', at: _now),
    );
    await tester.pumpAndSettle();

    expect(find.text('小明：到了'), findsOneWidget);
    expect(identical(tester.widget(cardFinder), cardBefore), isTrue);
    expect(
      identical(tester.widget(find.byType(ChatGroupAvatar)), avatarBefore),
      isTrue,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('群聊关闭时累计未读角标，进入后清零', (tester) async {
    final channel = _FakeChatChannel();
    await _pumpJoined(tester, factory: (_) => channel);
    await _scrollToChat(tester);

    channel.receive(
      RoomChatMessage(id: 'm-unread-1', from: '小明', text: '到田径场了吗', at: _now),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-unread-badge')), findsOneWidget);
    expect(find.text('小明：到田径场了吗'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('open-chat')));
    await tester.pumpAndSettle();
    expect(find.text('到田径场了吗'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chat-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-unread-badge')), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('表情面板、快捷回复、引用与群聊信息', (tester) async {
    final channel = _FakeChatChannel();
    await _pumpJoined(tester, factory: (_) => channel);
    channel.receive(
      RoomChatMessage(id: 'm1', from: '小明', text: '马上到', at: _now),
    );
    await _openChatPage(tester);

    // 表情面板：点选表情写入输入框，退格删除。
    final titleBeforePanel = tester.widget<Text>(
      find.byKey(const ValueKey('chat-title')),
    );
    final bubbleBeforePanel = tester.widget(
      find.byKey(const ValueKey('chat-message-0')),
    );
    await tester.tap(find.byKey(const ValueKey('chat-emoji')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-emoji-panel')), findsOneWidget);
    expect(
      identical(
        tester.widget<Text>(find.byKey(const ValueKey('chat-title'))),
        titleBeforePanel,
      ),
      isTrue,
    );
    expect(
      identical(
        tester.widget(find.byKey(const ValueKey('chat-message-0'))),
        bubbleBeforePanel,
      ),
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('chat-emoji-0')));
    await tester.pump();
    expect(
      tester
          .widget<CupertinoTextField>(find.byKey(const ValueKey('chat-input')))
          .controller!
          .text,
      '😀',
    );
    await tester.tap(find.byKey(const ValueKey('chat-emoji-backspace')));
    await tester.pump();
    expect(
      tester
          .widget<CupertinoTextField>(find.byKey(const ValueKey('chat-input')))
          .controller!
          .text,
      isEmpty,
    );

    // 快捷动作面板：点击「在路上了」直接发送。
    await tester.tap(find.byKey(const ValueKey('chat-plus')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-action-panel')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat-action-onway')));
    await tester.pumpAndSettle();
    expect(channel.sent, ['我已经在路上了。']);
    expect(find.text('我已经在路上了。'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-action-panel')), findsNothing);

    // 长按对方气泡 → 引用。
    await tester.longPress(find.text('马上到'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-action-quote')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat-action-quote')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<CupertinoTextField>(find.byKey(const ValueKey('chat-input')))
          .controller!
          .text,
      '「马上到」 ',
    );

    // 群聊信息弹层。
    await tester.tap(find.byKey(const ValueKey('chat-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-info-title')), findsOneWidget);
    expect(find.text('轻松跑'), findsOneWidget);
    expect(find.text('3 人 · 房间码 123456'), findsOneWidget);
    expect(find.text('本地直连中 · Wi-Fi / 蓝牙'), findsOneWidget);
    expect(find.text('房主'), findsWidgets);
    expect(find.text('阿升'), findsOneWidget);
    expect(find.text('+1 跑友'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chat-info-done')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-info-title')), findsNothing);

    // 清理页面与计时器。
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('iPhone 尺寸下群聊页、表情与动作面板、群信息无溢出', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final channel = _FakeChatChannel();
    await _pumpJoined(tester, factory: (_) => channel);
    channel.receive(
      RoomChatMessage(
        id: 'long-1',
        from: '小明',
        text: '今晚七点田径场集合，轻松跑五公里，配速六分左右，到了在群里说一声。',
        at: DateTime.utc(2026, 12, 17, 10),
      ),
    );
    await _openChatPage(tester);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('chat-emoji')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-emoji-panel')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('chat-emoji')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-plus')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-action-panel')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('chat-plus')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-info-title')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-info-done')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('chat-info-done')));
    await tester.pumpAndSettle();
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

    await tester.tap(find.byKey(const ValueKey('open-chat')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('room-chat-status')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('chat-input')), '重连成功');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chat-send')));
    await tester.pumpAndSettle();
    expect(healthy.sent, ['重连成功']);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('群成员进出时显示系统提示并自动消失', (tester) async {
    final roomNotifier = ValueNotifier<RunRoom>(_room());
    final controller = RoomChatController();
    final channel = _FakeChatChannel();
    controller.attach(channel);

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RoomChatPage(
          roomListenable: roomNotifier,
          campusName: '广州大学 · 大学城校区',
          controller: controller,
          isHost: false,
          hostName: '房主',
          selfName: '阿升',
          clock: () => _now,
        ),
      ),
    );
    await tester.pumpAndSettle();

    roomNotifier.value = roomNotifier.value.copyWith(joinedCount: 4);
    await tester.pump();
    expect(find.byKey(const ValueKey('chat-system-notice')), findsOneWidget);
    expect(find.text('有新跑友加入了群聊'), findsOneWidget);

    roomNotifier.value = roomNotifier.value.copyWith(joinedCount: 3);
    await tester.pump();
    expect(find.text('有位跑友离开了群聊'), findsOneWidget);

    roomNotifier.value = roomNotifier.value.copyWith(joinedCount: 3);
    await tester.pump();
    expect(find.text('有位跑友离开了群聊'), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    expect(find.byKey(const ValueKey('chat-system-notice')), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    roomNotifier.dispose();
    controller.dispose();
  });

  testWidgets('上翻历史时新消息显示回到最新与未读数，点击回到底部', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final roomNotifier = ValueNotifier<RunRoom>(_room());
    final controller = RoomChatController();
    final channel = _FakeChatChannel();
    for (var i = 0; i < 30; i++) {
      channel.receive(
        RoomChatMessage(
          id: 'history-$i',
          from: i.isEven ? '小明' : '房主',
          text: '历史消息 $i',
          at: _now.add(Duration(minutes: i)),
        ),
      );
    }
    controller.attach(channel);
    controller.setSelfName('阿升');

    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RoomChatPage(
          roomListenable: roomNotifier,
          campusName: '广州大学 · 大学城校区',
          controller: controller,
          isHost: false,
          hostName: '房主',
          selfName: '阿升',
          clock: () => _now.add(const Duration(hours: 1)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const ValueKey('chat-message-list')),
      const Offset(0, 500),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-latest')), findsOneWidget);

    channel.receive(
      RoomChatMessage(
        id: 'new-1',
        from: '小明',
        text: '我先到田径场了',
        at: _now.add(const Duration(hours: 1)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-latest')), findsOneWidget);
    expect(find.text('1 条新消息'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chat-jump-latest')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-latest')), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    roomNotifier.dispose();
    controller.dispose();
  });
}
