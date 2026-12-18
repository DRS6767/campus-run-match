import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';

import '../../../core/theme/app_tokens.dart';
import '../domain/room_chat.dart';
import '../domain/run_room.dart';
import 'room_chat_controller.dart';

/// 群聊名称：优先房间备注，否则用集合点命名。
String chatGroupTitle(RunRoom room) {
  final note = room.note?.trim();
  if (note != null && note.isNotEmpty) return note;
  return '${room.spotName}约跑群';
}

/// 群聊时间分隔：今天 HH:mm / 昨天 HH:mm / M月d日 HH:mm / yyyy年M月d日 HH:mm。
String formatChatTimestamp(DateTime at, DateTime now) {
  final local = at.toLocal();
  final current = now.toLocal();
  final day = DateTime(local.year, local.month, local.day);
  final today = DateTime(current.year, current.month, current.day);
  final diff = today.difference(day).inDays;
  final clock =
      '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  if (diff == 0) return clock;
  if (diff == 1) return '昨天 $clock';
  if (local.year == current.year) return '${local.month}月${local.day}日 $clock';
  return '${local.year}年${local.month}月${local.day}日 $clock';
}

String _formatClock(DateTime at) {
  final local = at.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}

String _formatDateTime(DateTime at) {
  final local = at.toLocal();
  return '${local.month}月${local.day}日 ${_formatClock(local)}';
}

String _initialOf(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '跑';
  return String.fromCharCode(trimmed.runes.first).toUpperCase();
}

const List<Color> _avatarPalette = <Color>[
  Color(0xFF5B8DEF),
  Color(0xFF34C77B),
  Color(0xFFF5A623),
  Color(0xFF8E7CF5),
  Color(0xFF2CB5C0),
  Color(0xFFEC6A8A),
  Color(0xFFFF8A65),
  Color(0xFF4DB6AC),
];

Color _avatarColor(String name) {
  var hash = 0;
  for (final unit in name.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return _avatarPalette[hash % _avatarPalette.length];
}

/// 微信风格群头像：2×2 宫格拼图。
class ChatGroupAvatar extends StatelessWidget {
  const ChatGroupAvatar({
    super.key,
    required this.hostName,
    required this.selfName,
    this.size = 48,
  });

  final String hostName;
  final String selfName;
  final double size;

  @override
  Widget build(BuildContext context) {
    final names = <String>[hostName, selfName, '跑友', '校园跑'];
    final fontSize = size * 0.2;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.16),
      child: SizedBox(
        width: size,
        height: size,
        child: Column(
          children: <Widget>[
            for (var row = 0; row < 2; row++)
              Expanded(
                child: Row(
                  children: <Widget>[
                    for (var col = 0; col < 2; col++)
                      Expanded(
                        child: ColoredBox(
                          color:
                              _avatarPalette[(row * 2 + col + 1) %
                                  _avatarPalette.length],
                          child: Center(
                            child: Text(
                              _initialOf(names[row * 2 + col]),
                              style: TextStyle(
                                fontSize: fontSize,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFFFFFFFF),
                                height: 1,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// iOS 微信风格群聊页：顶部导航 + 群公告条 + 气泡消息 + 表情 / 快捷动作面板 + 群信息。
class RoomChatPage extends StatefulWidget {
  const RoomChatPage({
    super.key,
    required this.roomListenable,
    required this.campusName,
    required this.controller,
    required this.isHost,
    required this.hostName,
    required this.selfName,
    this.clock,
    this.disconnectedHint,
    this.onRetry,
  });

  final ValueListenable<RunRoom> roomListenable;
  final String campusName;
  final RoomChatController controller;
  final bool isHost;
  final String hostName;
  final String selfName;
  final DateTime Function()? clock;
  final String? disconnectedHint;
  final VoidCallback? onRetry;

  @override
  State<RoomChatPage> createState() => _RoomChatPageState();
}

enum _ChatPanel { emoji, actions }

class _JumpToLatestState {
  const _JumpToLatestState({this.unread = 0, this.visible = false});

  final int unread;
  final bool visible;
}

const List<String> _emojis = <String>[
  '😀',
  '😄',
  '😂',
  '🥹',
  '😎',
  '🥳',
  '😭',
  '😡',
  '👍',
  '👏',
  '🙏',
  '💪',
  '🏃',
  '👟',
  '⏱️',
  '🔥',
  '✨',
  '🎉',
  '❤️',
  '💯',
  '🤝',
  '👋',
  '😅',
  '😉',
  '🤔',
  '😴',
  '🤗',
  '😇',
  '🫶',
  '🌟',
  '☀️',
  '🌧️',
  '🌙',
  '🍀',
  '🎵',
  '☕',
  '🍜',
  '🎒',
  '📍',
  '🚀',
];

class _RoomChatPageState extends State<RoomChatPage> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _scroll = ScrollController();
  final ValueNotifier<_ChatPanel?> _panel = ValueNotifier<_ChatPanel?>(null);
  final ValueNotifier<String?> _toast = ValueNotifier<String?>(null);
  final ValueNotifier<String?> _systemNotice = ValueNotifier<String?>(null);
  final ValueNotifier<_JumpToLatestState> _jump =
      ValueNotifier<_JumpToLatestState>(const _JumpToLatestState());

  Timer? _toastTimer;
  Timer? _systemNoticeTimer;
  int _lastMessageCount = 0;
  int _lastJoinedCount = 0;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _lastMessageCount = widget.controller.messages.length;
    _lastJoinedCount = widget.roomListenable.value.joinedCount;
    widget.controller.addListener(_onChatChanged);
    widget.roomListenable.addListener(_onRoomChanged);
    widget.controller.setViewing(true);
    _scroll.addListener(_onScroll);
    _inputFocus.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _toastTimer = null;
    _systemNoticeTimer?.cancel();
    _systemNoticeTimer = null;
    widget.controller.removeListener(_onChatChanged);
    widget.roomListenable.removeListener(_onRoomChanged);
    widget.controller.setViewing(false);
    _scroll.removeListener(_onScroll);
    _inputFocus.removeListener(_onFocusChanged);
    _scroll.dispose();
    _inputFocus.dispose();
    _input.dispose();
    _panel.dispose();
    _toast.dispose();
    _systemNotice.dispose();
    _jump.dispose();
    super.dispose();
  }

  void _onRoomChanged() {
    if (!mounted) return;
    final next = widget.roomListenable.value.joinedCount;
    if (next == _lastJoinedCount) return;
    final joined = next > _lastJoinedCount;
    _lastJoinedCount = next;
    _showSystemNotice(joined ? '有新跑友加入了群聊' : '有位跑友离开了群聊');
  }

  void _showSystemNotice(String message) {
    _systemNoticeTimer?.cancel();
    _systemNotice.value = message;
    _systemNoticeTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) _systemNotice.value = null;
    });
  }

  void _onChatChanged() {
    if (!mounted) return;
    final count = widget.controller.messages.length;
    if (count > _lastMessageCount) {
      final grew = count - _lastMessageCount;
      _lastMessageCount = count;
      final atBottom = !_scroll.hasClients || _scroll.offset <= 80;
      if (atBottom) {
        _jumpToLatest(animate: true);
      } else {
        _jump.value = _JumpToLatestState(
          unread: _jump.value.unread + grew,
          visible: true,
        );
      }
    } else if (count < _lastMessageCount) {
      _lastMessageCount = count;
    }
  }

  void _resetJump() {
    if (_jump.value.unread != 0 || _jump.value.visible) {
      _jump.value = const _JumpToLatestState();
    }
  }

  void _onScroll() {
    if (!_scroll.hasClients || !mounted) return;
    final jump = _jump.value;
    final atBottom = _scroll.offset <= 80;
    if (atBottom && (jump.unread > 0 || jump.visible)) {
      _resetJump();
    } else if (!atBottom && !jump.visible && _scroll.offset > 160) {
      _jump.value = _JumpToLatestState(unread: jump.unread, visible: true);
    }
  }

  void _onFocusChanged() {
    if (_inputFocus.hasFocus && _panel.value != null && mounted) {
      _panel.value = null;
    }
  }

  void _jumpToLatest({bool animate = false}) {
    if (!_scroll.hasClients) return;
    if (animate) {
      unawaited(
        _scroll
            .animateTo(
              0,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
            )
            .catchError((_) {}),
      );
    } else {
      _scroll.jumpTo(0);
    }
    _resetJump();
  }

  void _dismissPanelsAndKeyboard() {
    if (_inputFocus.hasFocus) _inputFocus.unfocus();
    if (_panel.value != null) _panel.value = null;
  }

  void _flash(String message) {
    _toastTimer?.cancel();
    if (mounted) _toast.value = message;
    _toastTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) _toast.value = null;
    });
  }

  void _toggleEmojiPanel() {
    _inputFocus.unfocus();
    _panel.value = _panel.value == _ChatPanel.emoji ? null : _ChatPanel.emoji;
  }

  void _toggleActionPanel() {
    _inputFocus.unfocus();
    if (!widget.controller.connected) {
      _flash(widget.disconnectedHint ?? '等待聊天通道连接…');
      return;
    }
    _panel.value = _panel.value == _ChatPanel.actions
        ? null
        : _ChatPanel.actions;
  }

  void _onVoiceTap() {
    HapticFeedback.selectionClick();
    _flash('本地直连暂只支持文字消息');
  }

  void _insertEmoji(String emoji) {
    HapticFeedback.selectionClick();
    final value = _input.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    final text = value.text.replaceRange(start, end, emoji);
    _input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
  }

  void _deleteOneChar() {
    final value = _input.value;
    if (value.text.isEmpty) return;
    HapticFeedback.selectionClick();
    final selection = value.selection;
    if (selection.isValid && !selection.isCollapsed) {
      _input.value = TextEditingValue(
        text: value.text.replaceRange(selection.start, selection.end, ''),
        selection: TextSelection.collapsed(offset: selection.start),
      );
      return;
    }
    final offset = selection.isValid ? selection.start : value.text.length;
    if (offset <= 0) return;
    final before = value.text.substring(0, offset).runes.toList();
    if (before.isEmpty) return;
    before.removeLast();
    final prefix = String.fromCharCodes(before);
    _input.value = TextEditingValue(
      text: prefix + value.text.substring(offset),
      selection: TextSelection.collapsed(offset: prefix.length),
    );
  }

  Future<ChatSendResult> _sendText(String text) async {
    final result = await widget.controller.send(text);
    if (mounted && result.ok && result.hint != null) _flash(result.hint!);
    if (mounted && !result.ok && result.hint != null) _flash(result.hint!);
    return result;
  }

  Future<void> _sendFromInput() async {
    if (widget.controller.sending) return;
    final text = _input.text;
    if (text.trim().isEmpty) {
      _flash('消息不能为空');
      return;
    }
    HapticFeedback.lightImpact();
    if (_inputFocus.hasFocus) _inputFocus.unfocus();
    final result = await _sendText(text);
    if (!mounted) return;
    if (result.ok) {
      _input.clear();
    }
  }

  Future<void> _quickSend(String text) async {
    if (!widget.controller.connected) {
      _flash('聊天室尚未连接，暂时无法发送。');
      return;
    }
    HapticFeedback.lightImpact();
    await _sendText(text);
  }

  Future<void> _copyRoomCode() async {
    final room = widget.roomListenable.value;
    await Clipboard.setData(ClipboardData(text: room.code));
    if (!mounted) return;
    HapticFeedback.selectionClick();
    _flash('房间码 ${room.code} 已复制');
  }

  Future<void> _showMessageActions(RoomChatMessage message) async {
    HapticFeedback.selectionClick();
    final preview = message.text.replaceAll('\n', ' ');
    final action = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) {
        final c = AppColors.of(context);
        return CupertinoActionSheet(
          title: Text(
            preview.length > 30 ? '${preview.substring(0, 30)}…' : preview,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption.copyWith(color: c.textSecondary),
          ),
          actions: <Widget>[
            CupertinoActionSheetAction(
              key: const ValueKey('chat-action-copy'),
              onPressed: () => Navigator.of(ctx).pop('copy'),
              child: const Text('复制'),
            ),
            CupertinoActionSheetAction(
              key: const ValueKey('chat-action-quote'),
              onPressed: () => Navigator.of(ctx).pop('quote'),
              child: const Text('引用'),
            ),
          ],
          cancelButton: CupertinoActionSheetAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: message.text));
      if (mounted) _flash('已复制');
    } else if (action == 'quote') {
      final short = preview.length > 24
          ? '${preview.substring(0, 24)}…'
          : preview;
      final quoted = '「$short」 ';
      _input.value = TextEditingValue(
        text: quoted,
        selection: TextSelection.collapsed(offset: quoted.length),
      );
      _inputFocus.requestFocus();
    }
  }

  Future<void> _showMemberCard(String name, {required bool mine}) async {
    _dismissPanelsAndKeyboard();
    final isHost = !mine && name == widget.hostName;
    final action = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) {
        final c = AppColors.of(context);
        return CupertinoActionSheet(
          title: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _ChatAvatar(name: name, seedName: name, size: 56),
              const SizedBox(height: 8),
              Text(
                name,
                style: AppText.body.copyWith(
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                mine
                    ? (widget.isHost ? '我 · 房主' : '我')
                    : (isHost ? '房主' : '跑友'),
                style: AppText.caption.copyWith(color: c.textSecondary),
              ),
            ],
          ),
          actions: <Widget>[
            CupertinoActionSheetAction(
              onPressed: () => Navigator.of(ctx).pop('copy'),
              child: const Text('复制昵称'),
            ),
            CupertinoActionSheetAction(
              onPressed: () => Navigator.of(ctx).pop('info'),
              child: const Text('查看群聊信息'),
            ),
          ],
          cancelButton: CupertinoActionSheetAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: name));
      if (mounted) _flash('已复制昵称');
    } else if (action == 'info') {
      await _showGroupInfo();
    }
  }

  Future<void> _showGroupInfo() async {
    _dismissPanelsAndKeyboard();
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => _GroupInfoSheet(
        roomListenable: widget.roomListenable,
        campusName: widget.campusName,
        controller: widget.controller,
        isHost: widget.isHost,
        hostName: widget.hostName,
        selfName: widget.selfName,
        now: _now,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final controller = widget.controller;
    return CupertinoPageScaffold(
      backgroundColor: c.chatBg,
      child: Stack(
        children: <Widget>[
          Column(
            children: <Widget>[
              ValueListenableBuilder<RunRoom>(
                valueListenable: widget.roomListenable,
                builder: (context, room, _) => _buildNavBar(context, c, room),
              ),
              Expanded(
                child: Column(
                  children: <Widget>[
                    ValueListenableBuilder<RunRoom>(
                      valueListenable: widget.roomListenable,
                      builder: (context, room, _) => ListenableBuilder(
                        listenable: controller,
                        builder: (context, _) => Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            if (controller.connected) _buildNoticeBar(c, room),
                            if (!controller.connected) _buildDisconnectedBar(c),
                            if (controller.hint != null)
                              _buildHintBar(c, controller.hint!),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListenableBuilder(
                        listenable: Listenable.merge(<Listenable>[
                          controller.messagesRevision,
                          widget.roomListenable,
                        ]),
                        builder: (context, _) =>
                            _buildMessageArea(c, widget.roomListenable.value),
                      ),
                    ),
                  ],
                ),
              ),
              ListenableBuilder(
                listenable: Listenable.merge(<Listenable>[
                  controller.connectionRevision,
                  _panel,
                ]),
                builder: (context, _) => _buildComposer(context, c),
              ),
            ],
          ),
          ListenableBuilder(
            listenable: Listenable.merge(<Listenable>[_toast, _panel]),
            builder: (context, _) {
              final toast = _toast.value;
              if (toast == null) return const SizedBox.shrink();
              return Positioned(
                left: 24,
                right: 24,
                bottom: _panel.value != null ? 264 : 96,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      key: const ValueKey('chat-toast'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: c.toastBackground,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        toast,
                        textAlign: TextAlign.center,
                        style: AppText.caption.copyWith(
                          color: c.toastForeground,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildNavBar(BuildContext context, AppColors c, RunRoom room) {
    final topInset = MediaQuery.paddingOf(context).top;
    final title = '${chatGroupTitle(room)} (${room.joinedCount})';
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          padding: EdgeInsets.only(top: topInset),
          decoration: BoxDecoration(
            color: c.chatBg.withValues(alpha: 0.88),
            border: Border(bottom: BorderSide(color: c.separator, width: 0.5)),
          ),
          child: SizedBox(
            height: 44,
            child: Row(
              children: <Widget>[
                const SizedBox(width: 4),
                CupertinoButton(
                  key: const ValueKey('chat-back'),
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 44),
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: Icon(
                    CupertinoIcons.back,
                    size: 28,
                    color: c.textPrimary,
                  ),
                ),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _showGroupInfo,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            title,
                            key: const ValueKey('chat-title'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.body.copyWith(
                              fontWeight: FontWeight.w600,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          CupertinoIcons.chevron_down,
                          size: 12,
                          color: c.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
                CupertinoButton(
                  key: const ValueKey('chat-more'),
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 44),
                  onPressed: _showGroupInfo,
                  child: Icon(
                    CupertinoIcons.ellipsis,
                    size: 24,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNoticeBar(AppColors c, RunRoom room) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: GestureDetector(
        key: const ValueKey('chat-notice'),
        behavior: HitTestBehavior.opaque,
        onTap: _showGroupInfo,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: c.bgSecondary.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: c.separator.withValues(alpha: 0.8),
              width: 0.5,
            ),
          ),
          child: Row(
            children: <Widget>[
              Icon(CupertinoIcons.speaker_2_fill, size: 15, color: c.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '集合：${room.spotName} · ${_formatDateTime(room.startAt)} 出发 · 本地直连，消息不保存',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.copyWith(color: c.textSecondary),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                CupertinoIcons.chevron_right,
                size: 12,
                color: c.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDisconnectedBar(AppColors c) {
    final controller = widget.controller;
    final hint =
        widget.disconnectedHint ??
        (widget.isHost
            ? '开启「共享给附近设备」后即可与已加入成员聊天。'
            : '正在连接本地聊天通道（局域网 UDP / 蓝牙 BLE）…');
    return Container(
      key: const ValueKey('room-chat-status'),
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
      decoration: BoxDecoration(
        color: c.bgSecondary.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: c.separator.withValues(alpha: 0.8),
          width: 0.5,
        ),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            CupertinoIcons.exclamationmark_triangle_fill,
            size: 15,
            color: const Color(0xFFF5A623),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              hint,
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
          ),
          if (widget.onRetry != null)
            CupertinoButton(
              key: const ValueKey('room-chat-retry'),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 34),
              onPressed: controller.starting ? null : widget.onRetry,
              child: Text(
                controller.starting ? '连接中…' : '重试连接',
                style: AppText.caption.copyWith(
                  color: c.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHintBar(AppColors c, String hint) {
    return Container(
      key: const ValueKey('chat-hint'),
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: c.bgSecondary.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: c.separator.withValues(alpha: 0.8),
          width: 0.5,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(CupertinoIcons.info_circle_fill, size: 15, color: c.accent),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              hint,
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageArea(AppColors c, RunRoom room) {
    final messages = widget.controller.messages;
    return Stack(
      children: <Widget>[
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: _dismissPanelsAndKeyboard,
          child: messages.isEmpty
              ? _buildEmptyState(c, room)
              : ListView.builder(
                  key: const ValueKey('chat-message-list'),
                  controller: _scroll,
                  reverse: true,
                  addAutomaticKeepAlives: false,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  scrollCacheExtent: ScrollCacheExtent.pixels(600),
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final originalIndex = messages.length - 1 - index;
                    final message = messages[originalIndex];
                    final previous = originalIndex > 0
                        ? messages[originalIndex - 1]
                        : null;
                    final showTime =
                        previous == null ||
                        message.at.difference(previous.at).abs() >=
                            const Duration(minutes: 5);
                    return Column(
                      key: ValueKey('chat-message-$originalIndex'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (showTime) _buildTimeLabel(c, message.at),
                        _buildMessageRow(c, message),
                      ],
                    );
                  },
                ),
        ),
        ListenableBuilder(
          listenable: _systemNotice,
          builder: (context, _) {
            final notice = _systemNotice.value;
            if (notice == null) return const SizedBox.shrink();
            return Positioned(
              top: 8,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    key: const ValueKey('chat-system-notice'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: c.bgSecondary.withValues(alpha: 0.86),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: c.separator.withValues(alpha: 0.6),
                        width: 0.5,
                      ),
                    ),
                    child: Text(
                      notice,
                      style: AppText.caption.copyWith(color: c.textSecondary),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        ValueListenableBuilder<_JumpToLatestState>(
          valueListenable: _jump,
          builder: (context, jump, _) {
            if (!jump.visible) return const SizedBox.shrink();
            return Positioned(
              right: 12,
              bottom: 10,
              child: GestureDetector(
                key: const ValueKey('chat-jump-latest'),
                onTap: () => _jumpToLatest(animate: true),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: c.bgSecondary,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: c.separator.withValues(alpha: 0.8),
                      width: 0.5,
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: c.glassShadow,
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        CupertinoIcons.arrow_down,
                        size: 14,
                        color: c.chatSend,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        jump.unread > 0 ? '${jump.unread} 条新消息' : '回到最新',
                        style: AppText.caption.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildEmptyState(AppColors c, RunRoom room) {
    final title = widget.isHost && room.joinedCount <= 1
        ? '还没有其他跑友加入，分享房间码邀请一起跑吧'
        : '你已加入群聊，可以开始聊天了';
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ChatGroupAvatar(
              hostName: widget.hostName,
              selfName: widget.selfName,
              size: 64,
            ),
            const SizedBox(height: 14),
            Text(
              title,
              key: const ValueKey('room-chat-empty'),
              textAlign: TextAlign.center,
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: 4),
            Text(
              '本地直连 · 消息仅在本次会话保留',
              style: AppText.caption.copyWith(color: c.textTertiary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimeLabel(AppColors c, DateTime at) {
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 12),
      child: Center(
        child: Text(
          formatChatTimestamp(at, _now()),
          style: AppText.caption.copyWith(color: c.textSecondary),
        ),
      ),
    );
  }

  Widget _buildMessageRow(AppColors c, RoomChatMessage message) {
    final mine = message.mine;
    final avatarName = mine ? widget.selfName : message.from;
    final avatar = _ChatAvatar(
      name: avatarName,
      seedName: message.from,
      size: 40,
      onTap: () => _showMemberCard(message.from, mine: mine),
    );
    final bubble = _buildBubble(c, message);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: <Widget>[
          if (!mine) avatar,
          if (!mine) const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: mine
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (!mine)
                  Padding(
                    padding: const EdgeInsets.only(left: 2, bottom: 3),
                    child: Text(
                      message.from,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(color: c.textSecondary),
                    ),
                  ),
                bubble,
              ],
            ),
          ),
          if (mine) const SizedBox(width: 10),
          if (mine) avatar,
        ],
      ),
    );
  }

  Widget _buildBubble(AppColors c, RoomChatMessage message) {
    final mine = message.mine;
    final bubbleColor = mine ? c.chatBubbleMine : c.chatBubbleOther;
    final textColor = mine ? c.chatBubbleMineText : c.chatBubbleOtherText;
    final maxWidth = MediaQuery.sizeOf(context).width * 0.66;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (!mine)
          Padding(
            padding: const EdgeInsets.only(top: 13),
            child: CustomPaint(
              size: const Size(5, 10),
              painter: _BubbleTailPainter(color: bubbleColor, pointLeft: true),
            ),
          ),
        Flexible(
          child: GestureDetector(
            onLongPress: () => _showMessageActions(message),
            child: Container(
              constraints: BoxConstraints(maxWidth: maxWidth),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: bubbleColor,
                borderRadius: BorderRadius.circular(6),
                border: mine
                    ? null
                    : Border.all(
                        color: c.separator.withValues(alpha: 0.55),
                        width: 0.5,
                      ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: c.glassShadow,
                    blurRadius: 2,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    message.text,
                    style: AppText.body.copyWith(
                      color: textColor,
                      height: 1.36,
                    ),
                  ),
                  if (message.truncated && message.hint != null) ...<Widget>[
                    const SizedBox(height: 4),
                    Container(
                      height: 0.5,
                      color: textColor.withValues(alpha: 0.16),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      message.hint!,
                      style: AppText.caption.copyWith(
                        color: textColor.withValues(alpha: 0.68),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (mine)
          Padding(
            padding: const EdgeInsets.only(top: 13),
            child: CustomPaint(
              size: const Size(5, 10),
              painter: _BubbleTailPainter(color: bubbleColor, pointLeft: false),
            ),
          ),
      ],
    );
  }

  Widget _buildComposer(BuildContext context, AppColors c) {
    final controller = widget.controller;
    final panel = _panel.value;
    final connected = controller.connected;
    final placeholder = connected
        ? '发消息…'
        : (controller.starting ? '正在连接聊天通道…' : '等待聊天通道连接…');
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          decoration: BoxDecoration(
            color: c.chatBar.withValues(alpha: 0.94),
            border: Border(top: BorderSide(color: c.separator, width: 0.5)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 7, 6, 7),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: <Widget>[
                      _ComposerIconButton(
                        key: const ValueKey('chat-voice'),
                        icon: CupertinoIcons.mic,
                        color: c.textPrimary,
                        onTap: _onVoiceTap,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 36),
                          decoration: BoxDecoration(
                            color: c.bgSecondary,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: c.separator, width: 0.5),
                          ),
                          child: CupertinoTextField(
                            key: const ValueKey('chat-input'),
                            controller: _input,
                            focusNode: _inputFocus,
                            enabled: connected,
                            placeholder: placeholder,
                            placeholderStyle: AppText.body.copyWith(
                              color: c.textTertiary,
                            ),
                            style: AppText.body.copyWith(color: c.textPrimary),
                            minLines: 1,
                            maxLines: 4,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            cursorColor: c.chatSend,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _sendFromInput(),
                            onTap: () {
                              if (_panel.value != null) _panel.value = null;
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      _ComposerIconButton(
                        key: const ValueKey('chat-emoji'),
                        icon: panel == _ChatPanel.emoji
                            ? CupertinoIcons.keyboard
                            : CupertinoIcons.smiley,
                        color: c.textPrimary,
                        onTap: _toggleEmojiPanel,
                      ),
                      const SizedBox(width: 2),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _input,
                        builder: (context, value, child) {
                          final hasText = value.text.trim().isNotEmpty;
                          if (!hasText || !connected) {
                            return _ComposerIconButton(
                              key: const ValueKey('chat-plus'),
                              icon: panel == _ChatPanel.actions
                                  ? CupertinoIcons.keyboard
                                  : CupertinoIcons.plus_circle,
                              color: c.textPrimary,
                              onTap: _toggleActionPanel,
                            );
                          }
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 1),
                            child: CupertinoButton(
                              key: const ValueKey('chat-send'),
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(56, 36),
                              pressedOpacity: 0.7,
                              onPressed: controller.sending
                                  ? null
                                  : _sendFromInput,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 120),
                                height: 36,
                                constraints: const BoxConstraints(minWidth: 56),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: controller.sending
                                      ? c.chatSend.withValues(alpha: 0.55)
                                      : c.chatSend,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: controller.sending
                                    ? CupertinoActivityIndicator(
                                        radius: 8,
                                        color: c.onAccent,
                                      )
                                    : Text(
                                        '发送',
                                        style: AppText.body.copyWith(
                                          fontWeight: FontWeight.w600,
                                          color: c.onAccent,
                                        ),
                                      ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                if (panel == _ChatPanel.emoji) _buildEmojiPanel(c),
                if (panel == _ChatPanel.actions) _buildActionPanel(c),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmojiPanel(AppColors c) {
    return Container(
      key: const ValueKey('chat-emoji-panel'),
      height: 242,
      width: double.infinity,
      decoration: BoxDecoration(
        color: c.chatBar,
        border: Border(top: BorderSide(color: c.separator, width: 0.5)),
      ),
      child: Column(
        children: <Widget>[
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: GridView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 8,
                    mainAxisExtent: 37,
                  ),
                  itemCount: _emojis.length,
                  itemBuilder: (context, index) {
                    final emoji = _emojis[index];
                    return GestureDetector(
                      key: ValueKey('chat-emoji-$index'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _insertEmoji(emoji),
                      child: Center(
                        child: Text(
                          emoji,
                          style: const TextStyle(fontSize: 24, height: 1.1),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                CupertinoButton(
                  key: const ValueKey('chat-emoji-backspace'),
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 36),
                  onPressed: _deleteOneChar,
                  child: Icon(
                    CupertinoIcons.delete_left,
                    size: 24,
                    color: c.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionPanel(AppColors c) {
    final room = widget.roomListenable.value;
    final actions = <_ChatQuickAction>[
      _ChatQuickAction(
        key: 'chat-action-spot',
        icon: CupertinoIcons.location_fill,
        label: '集合点',
        onTap: () =>
            _quickSend('集合点：${room.spotName}，${_formatClock(room.startAt)} 出发'),
      ),
      _ChatQuickAction(
        key: 'chat-action-arriving',
        icon: CupertinoIcons.hand_raised_fill,
        label: '我快到了',
        onTap: () => _quickSend('我快到了，马上到集合点。'),
      ),
      _ChatQuickAction(
        key: 'chat-action-onway',
        icon: CupertinoIcons.paperplane_fill,
        label: '在路上了',
        onTap: () => _quickSend('我已经在路上了。'),
      ),
      _ChatQuickAction(
        key: 'chat-action-wait',
        icon: CupertinoIcons.clock_fill,
        label: '等我一下',
        onTap: () => _quickSend('稍等我一下，马上到。'),
      ),
      _ChatQuickAction(
        key: 'chat-action-info',
        icon: CupertinoIcons.info_circle_fill,
        label: '群聊信息',
        onTap: _showGroupInfo,
      ),
      _ChatQuickAction(
        key: 'chat-action-code',
        icon: CupertinoIcons.number,
        label: '复制房间码',
        onTap: _copyRoomCode,
      ),
    ];
    Widget cell(_ChatQuickAction action) {
      return GestureDetector(
        key: ValueKey(action.key),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          if (action.key != 'chat-action-info' &&
              action.key != 'chat-action-code') {
            _panel.value = null;
          }
          action.onTap();
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: c.bgSecondary,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.separator, width: 0.5),
              ),
              child: Icon(action.icon, size: 25, color: c.textPrimary),
            ),
            const SizedBox(height: 6),
            Text(
              action.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      );
    }

    return Container(
      key: const ValueKey('chat-action-panel'),
      height: 216,
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: c.chatBar,
        border: Border(top: BorderSide(color: c.separator, width: 0.5)),
      ),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Row(
                children: actions
                    .take(3)
                    .map((a) => Expanded(child: cell(a)))
                    .toList(),
              ),
              const SizedBox(height: 14),
              Row(
                children: actions
                    .skip(3)
                    .map((a) => Expanded(child: cell(a)))
                    .toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChatQuickAction {
  const _ChatQuickAction({
    required this.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final String key;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

class _ComposerIconButton extends StatelessWidget {
  const _ComposerIconButton({
    super.key,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(36, 36),
      pressedOpacity: 0.55,
      onPressed: onTap,
      child: Icon(icon, size: 26, color: color),
    );
  }
}

class _ChatAvatar extends StatelessWidget {
  const _ChatAvatar({
    required this.name,
    required this.seedName,
    this.size = 40,
    this.onTap,
  });

  final String name;
  final String seedName;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final base = _avatarColor(seedName);
    final avatar = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.12),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color.lerp(base, const Color(0xFFFFFFFF), 0.16)!,
            base,
          ],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        _initialOf(name),
        style: TextStyle(
          fontSize: size * 0.4,
          fontWeight: FontWeight.w700,
          color: const Color(0xFFFFFFFF),
          height: 1,
        ),
      ),
    );
    if (onTap == null) return avatar;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: avatar,
    );
  }
}

class _BubbleTailPainter extends CustomPainter {
  const _BubbleTailPainter({required this.color, required this.pointLeft});

  final Color color;
  final bool pointLeft;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..isAntiAlias = true;
    final path = Path();
    if (pointLeft) {
      path.moveTo(size.width, 0);
      path.quadraticBezierTo(
        size.width * 0.4,
        size.height * 0.22,
        0,
        size.height * 0.5,
      );
      path.quadraticBezierTo(
        size.width * 0.55,
        size.height * 0.76,
        size.width,
        size.height,
      );
    } else {
      path.moveTo(0, 0);
      path.quadraticBezierTo(
        size.width * 0.6,
        size.height * 0.22,
        size.width,
        size.height * 0.5,
      );
      path.quadraticBezierTo(
        size.width * 0.45,
        size.height * 0.76,
        0,
        size.height,
      );
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _BubbleTailPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.pointLeft != pointLeft;
}

class _GroupInfoSheet extends StatefulWidget {
  const _GroupInfoSheet({
    required this.roomListenable,
    required this.campusName,
    required this.controller,
    required this.isHost,
    required this.hostName,
    required this.selfName,
    required this.now,
  });

  final ValueListenable<RunRoom> roomListenable;
  final String campusName;
  final RoomChatController controller;
  final bool isHost;
  final String hostName;
  final String selfName;
  final DateTime Function() now;

  @override
  State<_GroupInfoSheet> createState() => _GroupInfoSheetState();
}

class _GroupInfoSheetState extends State<_GroupInfoSheet> {
  bool _copied = false;
  Timer? _copyTimer;

  @override
  void dispose() {
    _copyTimer?.cancel();
    super.dispose();
  }

  Future<void> _copyCode(RunRoom room) async {
    await Clipboard.setData(ClipboardData(text: room.code));
    if (!mounted) return;
    HapticFeedback.selectionClick();
    setState(() => _copied = true);
    _copyTimer?.cancel();
    _copyTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.84;
    return ValueListenableBuilder<RunRoom>(
      valueListenable: widget.roomListenable,
      builder: (context, room, _) {
        final others = room.joinedCount - (widget.isHost ? 1 : 2);
        final distance = room.distanceKm;
        final pace = room.paceText?.trim();
        final hasRunInfo =
            (distance != null && distance > 0) ||
            (pace != null && pace.isNotEmpty);
        return Container(
          constraints: BoxConstraints(maxHeight: maxHeight),
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const SizedBox(height: 8),
                Container(
                  width: 36,
                  height: 5,
                  decoration: BoxDecoration(
                    color: c.textTertiary.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                  child: Row(
                    children: <Widget>[
                      ChatGroupAvatar(
                        hostName: widget.hostName,
                        selfName: widget.selfName,
                        size: 56,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              chatGroupTitle(room),
                              key: const ValueKey('chat-info-title'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.title.copyWith(
                                color: c.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${room.joinedCount} 人 · 房间码 ${room.code}',
                              style: AppText.caption.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      CupertinoButton(
                        key: const ValueKey('chat-info-close'),
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(36, 36),
                        onPressed: () => Navigator.of(context).pop(),
                        child: Icon(
                          CupertinoIcons.xmark_circle_fill,
                          size: 26,
                          color: c.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: c.bgSecondary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Icon(
                                    CupertinoIcons.person_2_fill,
                                    size: 16,
                                    color: c.textSecondary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '群成员',
                                    style: AppText.caption.copyWith(
                                      color: c.textSecondary,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    '${room.joinedCount} / ${room.maxMembers} 人',
                                    style: AppText.caption.copyWith(
                                      color: c.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 14,
                                runSpacing: 12,
                                children: <Widget>[
                                  _MemberTile(
                                    name: widget.hostName,
                                    isHost: true,
                                    highlightMe: widget.isHost,
                                    onTap: () {},
                                  ),
                                  if (!widget.isHost)
                                    _MemberTile(
                                      name: widget.selfName,
                                      highlightMe: true,
                                      onTap: () {},
                                    ),
                                  if (others > 0)
                                    _MemberTile.placeholder(
                                      placeholderLabel: '+$others 跑友',
                                    ),
                                  _MemberTile.invite(
                                    copied: _copied,
                                    onTap: () => _copyCode(room),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          decoration: BoxDecoration(
                            color: c.bgSecondary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            children: <Widget>[
                              _InfoRow(label: '集合点', value: room.spotName),
                              _indentDivider(c),
                              _InfoRow(
                                label: '出发时间',
                                value: _formatDateTime(room.startAt),
                              ),
                              if (hasRunInfo) ...<Widget>[
                                _indentDivider(c),
                                _InfoRow(
                                  label: '距离 / 配速',
                                  value: <String>[
                                    if (distance != null && distance > 0)
                                      '${distance % 1 == 0 ? distance.toInt() : distance} km',
                                    if (pace != null && pace.isNotEmpty) pace,
                                  ].join(' · '),
                                ),
                              ],
                              _indentDivider(c),
                              _InfoRow(label: '校区', value: widget.campusName),
                              _indentDivider(c),
                              _InfoRow(
                                label: '房间码',
                                value: room.code,
                                trailing: CupertinoButton(
                                  key: const ValueKey('chat-info-copy-code'),
                                  padding: EdgeInsets.zero,
                                  minimumSize: const Size(44, 32),
                                  onPressed: () => _copyCode(room),
                                  child: Text(
                                    _copied ? '已复制' : '复制',
                                    style: AppText.caption.copyWith(
                                      color: _copied
                                          ? c.textSecondary
                                          : c.accent,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: c.bgSecondary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: ListenableBuilder(
                            listenable: widget.controller,
                            builder: (context, _) {
                              final connected = widget.controller.connected;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Row(
                                    children: <Widget>[
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: connected
                                              ? c.chatSend
                                              : c.textTertiary,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          connected
                                              ? '本地直连中 · Wi-Fi / 蓝牙'
                                              : '未连接本地聊天通道',
                                          key: const ValueKey(
                                            'chat-info-connection',
                                          ),
                                          style: AppText.body.copyWith(
                                            color: c.textPrimary,
                                          ),
                                        ),
                                      ),
                                      if (connected)
                                        Icon(
                                          CupertinoIcons.check_mark,
                                          size: 16,
                                          color: c.chatSend,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Icon(
                                        CupertinoIcons.info_circle,
                                        size: 15,
                                        color: c.textSecondary,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          '消息仅通过局域网或蓝牙点对点传输，只在当前会话保留，不落盘、不上传。',
                                          style: AppText.caption.copyWith(
                                            color: c.textSecondary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: CupertinoButton(
                    key: const ValueKey('chat-info-done'),
                    color: c.bgSecondary,
                    borderRadius: BorderRadius.circular(12),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(
                      '完成',
                      style: AppText.body.copyWith(
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _indentDivider(AppColors c) {
    return Padding(
      padding: const EdgeInsets.only(left: 14),
      child: Container(height: 0.5, color: c.separator),
    );
  }
}

class _MemberTile extends StatelessWidget {
  const _MemberTile({
    required this.name,
    this.isHost = false,
    this.highlightMe = false,
    required this.onTap,
  }) : placeholderLabel = null,
       copied = false,
       isInvite = false;

  const _MemberTile.placeholder({required this.placeholderLabel})
    : name = '',
      isHost = false,
      highlightMe = false,
      onTap = null,
      copied = false,
      isInvite = false;

  const _MemberTile.invite({required this.copied, required this.onTap})
    : name = '',
      isHost = false,
      highlightMe = false,
      placeholderLabel = null,
      isInvite = true;

  final String name;
  final bool isHost;
  final bool highlightMe;
  final VoidCallback? onTap;
  final String? placeholderLabel;
  final bool copied;
  final bool isInvite;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    if (isInvite) {
      return GestureDetector(
        key: const ValueKey('chat-info-invite'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 56,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(
                  copied ? CupertinoIcons.check_mark : CupertinoIcons.plus,
                  size: 24,
                  color: c.accent,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                copied ? '已复制' : '邀请',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption.copyWith(color: c.textSecondary),
              ),
            ],
          ),
        ),
      );
    }
    if (placeholderLabel != null) {
      return SizedBox(
        width: 64,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: c.bg,
                borderRadius: BorderRadius.circular(6),
              ),
              alignment: Alignment.center,
              child: Text(
                placeholderLabel!,
                style: AppText.caption.copyWith(color: c.textSecondary),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              '其他跑友',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(color: c.textTertiary),
            ),
          ],
        ),
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 56,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                _ChatAvatar(name: name, seedName: name, size: 46),
                if (isHost)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: -2,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF5A623),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          highlightMe ? '我·房主' : '房主',
                          style: AppText.caption.copyWith(
                            color: const Color(0xFFFFFFFF),
                            fontWeight: FontWeight.w600,
                            height: 1.15,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(
                color: highlightMe ? c.textPrimary : c.textSecondary,
                fontWeight: highlightMe ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value, this.trailing});

  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 82,
            child: Text(
              label,
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: AppText.body.copyWith(color: c.textPrimary),
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 4),
            trailing!,
          ],
        ],
      ),
    );
  }
}
