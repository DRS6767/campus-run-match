import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/liquid_glass_page.dart';
import '../../campus/domain/campus.dart';
import '../../location/data/location_service.dart';
import '../data/room_repository.dart';
import '../data/world_channel_service.dart';
import '../domain/run_room.dart';
import '../domain/world_channel.dart';
import 'room_detail_page.dart';
import 'world_channel_scope.dart';

String _initialOf(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '跑';
  return String.fromCharCode(trimmed.runes.first).toUpperCase();
}

String _formatInviteTime(DateTime at) {
  final local = at.toLocal();
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '${local.month}月${local.day}日 $hh:$mm';
}

String _formatClock(DateTime at) {
  final local = at.toLocal();
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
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

/// 公共世界频道页：打开 App 自动加入，展示同频道所有设备的消息与房间卡片，
/// 点房间卡片会通过多跳链路向房主申请加入（房主同意后进入房间详情）。
class WorldChannelPage extends StatefulWidget {
  const WorldChannelPage({
    super.key,
    this.worldChannel,
    this.repository,
    this.campuses = const <Campus>[],
    this.locationService,
    this.clock,
    this.joinPollInterval = const Duration(milliseconds: 1500),
  });

  final WorldChannelService? worldChannel;
  final RoomRepository? repository;
  final List<Campus> campuses;
  final LocationService? locationService;
  final DateTime Function()? clock;
  final Duration joinPollInterval;

  @override
  State<WorldChannelPage> createState() => _WorldChannelPageState();
}

class _WorldChannelPageState extends State<WorldChannelPage> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  WorldChannelService? _world;
  String? _joiningCode;
  WorldRoomInvite? _joiningInvite;
  String? _toast;
  Timer? _toastTimer;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    final world = widget.worldChannel ?? WorldChannelScope.maybeOf(context);
    _world = world;
    if (world != null && !world.isRunning) {
      unawaited(world.start());
    }
  }

  @override
  void dispose() {
    _joiningCode = null;
    _toastTimer?.cancel();
    _input.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  void _showToast(String message) {
    _toastTimer?.cancel();
    if (!mounted) return;
    setState(() => _toast = message);
    _toastTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  void _cancelJoining() {
    if (_joiningCode == null) return;
    HapticFeedback.selectionClick();
    setState(() {
      _joiningCode = null;
      _joiningInvite = null;
    });
  }

  void _finishJoining(String message) {
    if (!mounted) return;
    setState(() {
      _joiningCode = null;
      _joiningInvite = null;
    });
    _showToast(message);
  }

  String _joinFailureMessage(String? reason) {
    return switch (reason) {
      'full' => '房间已满员，暂时无法加入。',
      'expired' => '房间已过期，或加入申请已过期。',
      'rejected' => '房主拒绝了你的加入申请。',
      'invalid' => '加入申请校验失败，请重试。',
      'not_found' => '房主已解散房间。',
      _ => '未能加入房间，请稍后重试。',
    };
  }

  void _send() {
    final world = _world;
    if (world == null) {
      _showToast('世界频道不可用');
      return;
    }
    final result = world.sendChat(_input.text);
    if (!result.ok) {
      _showToast(result.hint ?? '发送失败');
      return;
    }
    HapticFeedback.selectionClick();
    _input.clear();
  }

  Future<void> _applyToJoin(WorldRoomInvite invite) async {
    if (_joiningCode != null) {
      _showToast('正在申请加入房间，请稍候…');
      return;
    }
    if (invite.isExpiredAt(_now())) {
      _showToast('房间已过期');
      return;
    }
    final repository = widget.repository;
    if (repository is RoomJoinedSessionAware) {
      try {
        final existing = await (repository as RoomJoinedSessionAware)
            .joinedSessionFor(invite.code);
        if (!mounted) return;
        if (existing != null) {
          _openJoinedRoom(
            invite,
            existing.target.room,
            existing.profileSummary,
          );
          return;
        }
      } catch (_) {
        // 本地记录读取失败时继续向房主申请。
      }
    }
    if (repository is! RoomWorldJoinStore) {
      _showToast('当前房间仓库不支持世界频道加入');
      return;
    }
    final world = _world;
    if (world == null || !world.isRunning) {
      _showToast('世界频道尚未启动，请先连接 Wi-Fi 或热点');
      return;
    }
    final token = const Uuid().v4();
    HapticFeedback.lightImpact();
    setState(() {
      _joiningCode = invite.code;
      _joiningInvite = invite;
    });
    final startedAt = _now();
    var timeouts = 0;
    while (mounted && _joiningCode == invite.code) {
      final ack = await world.requestJoin(invite: invite, token: token);
      if (!mounted || _joiningCode != invite.code) return;
      if (ack == null) {
        timeouts += 1;
        if (timeouts >= 3) {
          _finishJoining('没有联系到房主：请确认房主在房间详情页并已开启共享。');
          return;
        }
      } else if (ack.accepted) {
        final joinedInvite = ack.invite ?? invite;
        final outcome = await (repository as RoomWorldJoinStore)
            .recordWorldJoin(
              invite: joinedInvite,
              token: token,
              joinedCount:
                  ack.joinedCount ??
                  (invite.joinedCount + 1).clamp(1, invite.maxMembers),
            );
        if (!mounted) return;
        if (!outcome.ok || outcome.room == null) {
          world.releaseMembership(invite.code);
          _finishJoining('加入成功但保存房间失败，请重试。');
          return;
        }
        setState(() {
          _joiningCode = null;
          _joiningInvite = null;
        });
        _showToast('房主已同意，已加入房间');
        _openJoinedRoom(
          joinedInvite,
          outcome.room!,
          outcome.hostSummary.isNotEmpty
              ? outcome.hostSummary
              : joinedInvite.hostSummary,
        );
        return;
      } else if (ack.reason != 'pending') {
        _finishJoining(_joinFailureMessage(ack.reason));
        return;
      }
      if (_now().difference(startedAt) > const Duration(seconds: 90)) {
        _finishJoining('房主暂未处理申请，请稍后再试。');
        return;
      }
      await Future<void>.delayed(widget.joinPollInterval);
    }
  }

  void _openJoinedRoom(
    WorldRoomInvite invite,
    RunRoom room,
    Map<String, String> hostSummary,
  ) {
    if (!mounted) return;
    Campus? campus;
    for (final item in widget.campuses) {
      if (item.id == invite.campusId) {
        campus = item;
        break;
      }
    }
    final spotCoordinate = campus == null
        ? null
        : () {
            for (final spot in campus!.spots) {
              if (spot.id == invite.spotId) return spot.coordinate;
            }
            return null;
          }();
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => RoomDetailPage(
          room: room,
          campusName: invite.campusName,
          campus: campus,
          repository: widget.repository,
          clock: widget.clock,
          joinedMember: true,
          hostSummary: hostSummary,
          spotCoordinate: spotCoordinate,
          locationService: widget.locationService,
          worldChannel: _world,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final world = _world;
    return LiquidGlassPage(
      title: '世界频道',
      child: world == null
          ? Center(
              child: Text(
                '世界频道不可用，请重新打开 App 再试。',
                style: AppText.body.copyWith(color: c.textSecondary),
              ),
            )
          : ListenableBuilder(
              listenable: world,
              builder: (context, _) {
                final messages = world.messages;
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.page,
                        AppSpacing.s1,
                        AppSpacing.page,
                        AppSpacing.s1,
                      ),
                      child: _StatusStrip(
                        world: world,
                        onRetry: world.isRunning
                            ? null
                            : () => unawaited(world.start()),
                      ),
                    ),
                    if (_joiningInvite != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.page,
                          0,
                          AppSpacing.page,
                          AppSpacing.s1,
                        ),
                        child: _JoiningBanner(
                          invite: _joiningInvite!,
                          onCancel: _cancelJoining,
                        ),
                      ),
                    Expanded(
                      child: Stack(
                        children: [
                          messages.isEmpty
                              ? _EmptyChannel(online: world.onlineCount)
                              : ListView.builder(
                                  key: const ValueKey('world-message-list'),
                                  padding: const EdgeInsets.fromLTRB(
                                    AppSpacing.s2,
                                    AppSpacing.s1,
                                    AppSpacing.s2,
                                    AppSpacing.s2,
                                  ),
                                  reverse: true,
                                  itemCount: messages.length,
                                  itemBuilder: (context, index) {
                                    final message =
                                        messages[messages.length - 1 - index];
                                    return Padding(
                                      key: ValueKey(
                                        'world-message-${message.packetId}',
                                      ),
                                      padding: const EdgeInsets.only(
                                        bottom: AppSpacing.s2,
                                      ),
                                      child: _MessageRow(
                                        message: message,
                                        now: _now(),
                                        joiningCode: _joiningCode,
                                        onJoin: _applyToJoin,
                                        onCopy: (text) {
                                          Clipboard.setData(
                                            ClipboardData(text: text),
                                          );
                                          _showToast('已复制');
                                        },
                                      ),
                                    );
                                  },
                                ),
                          if (_toast != null)
                            Positioned(
                              left: AppSpacing.s2,
                              right: AppSpacing.s2,
                              bottom: AppSpacing.s2,
                              child: IgnorePointer(
                                child: Center(
                                  child: Container(
                                    key: const ValueKey('world-toast'),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 9,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c.toastBackground,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      _toast!,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: AppText.caption.copyWith(
                                        color: c.toastForeground,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    _Composer(
                      controller: _input,
                      focusNode: _inputFocus,
                      enabled: world.isRunning,
                      onSend: _send,
                    ),
                  ],
                );
              },
            ),
    );
  }
}

class _StatusStrip extends StatelessWidget {
  const _StatusStrip({required this.world, this.onRetry});

  final WorldChannelService world;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final running = world.isRunning;
    final peers = world.onlineCount - 1;
    final relayed = world.relayedPeerCount;
    final statusText = !running
        ? (world.lastError ?? '正在启动世界频道…')
        : peers <= 0
        ? '已自动加入 · 正在寻找附近跑友…'
        : '已自动加入 · ${world.onlineCount} 人在线'
              '${relayed > 0 ? ' · $relayed 人经中继连通' : ''}';
    return GlassCard(
      key: const ValueKey('world-channel-status'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      borderRadius: AppRadius.l,
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: running ? c.chatSend : c.textTertiary,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              statusText,
              key: const ValueKey('world-online-count'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(
                color: c.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (onRetry != null)
            CupertinoButton(
              key: const ValueKey('world-retry'),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 30),
              onPressed: onRetry,
              child: Text(
                '重试',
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
}

class _JoiningBanner extends StatelessWidget {
  const _JoiningBanner({required this.invite, required this.onCancel});

  final WorldRoomInvite invite;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return GlassCard(
      key: const ValueKey('world-joining-banner'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      borderRadius: AppRadius.l,
      child: Row(
        children: [
          CupertinoActivityIndicator(radius: 7, color: c.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '已申请加入「${invite.displayTitle}」，等待房主同意…',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(color: c.textPrimary),
            ),
          ),
          CupertinoButton(
            key: const ValueKey('world-join-cancel'),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            minimumSize: const Size(0, 30),
            onPressed: onCancel,
            child: Text(
              '取消',
              style: AppText.caption.copyWith(
                color: c.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyChannel extends StatelessWidget {
  const _EmptyChannel({required this.online});

  final int online;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Center(
      key: const ValueKey('world-channel-empty'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
        child: GlassCard(
          padding: const EdgeInsets.all(AppSpacing.s2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(CupertinoIcons.globe, size: 30, color: c.accent),
              const SizedBox(height: 8),
              Text(
                '已自动进入世界频道',
                style: AppText.body.copyWith(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '频道 $online 人在线。发句话打个招呼；房主在房间详情页点「发到世界频道」，别人点卡片就能申请加入。',
                textAlign: TextAlign.center,
                style: AppText.caption.copyWith(color: c.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageRow extends StatelessWidget {
  const _MessageRow({
    required this.message,
    required this.now,
    required this.joiningCode,
    required this.onJoin,
    required this.onCopy,
  });

  final WorldChannelMessage message;
  final DateTime now;
  final String? joiningCode;
  final ValueChanged<WorldRoomInvite> onJoin;
  final ValueChanged<String> onCopy;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final mine = message.mine;
    final invite = message.invite;
    final bubbleColor = mine ? c.chatBubbleMine : c.chatBubbleOther;
    final textColor = mine ? c.chatBubbleMineText : c.chatBubbleOtherText;
    final avatar = Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _avatarColor(message.fromName),
        shape: BoxShape.circle,
      ),
      child: Text(
        _initialOf(message.fromName),
        style: const TextStyle(
          color: Color(0xFFFFFFFF),
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
    final meta = Padding(
      padding: EdgeInsets.only(
        left: mine ? 0 : 8,
        right: mine ? 8 : 0,
        bottom: 3,
      ),
      child: Text(
        mine
            ? '我 · ${_formatClock(message.at)}'
            : '${message.fromName} · ${_formatClock(message.at)}'
                  '${message.hop > 0 ? ' · ${message.hop + 1} 跳' : ''}',
        style: AppText.caption.copyWith(color: c.textTertiary),
      ),
    );
    final body = invite != null
        ? _RoomInviteCard(
            invite: invite,
            mine: mine,
            expired: invite.isExpiredAt(now),
            joining: joiningCode == invite.code,
            onJoin: () => onJoin(invite),
          )
        : GestureDetector(
            onLongPress: () => onCopy(message.text),
            child: Container(
              constraints: BoxConstraints(
                maxWidth: math.min(MediaQuery.sizeOf(context).width * 0.7, 280),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: bubbleColor,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Text(
                message.text,
                style: AppText.body.copyWith(color: textColor),
              ),
            ),
          );
    return Row(
      mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!mine) ...[avatar, const SizedBox(width: 8)],
        Flexible(
          child: Column(
            crossAxisAlignment: mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [meta, body],
          ),
        ),
        if (mine) ...[const SizedBox(width: 8), avatar],
      ],
    );
  }
}

class _RoomInviteCard extends StatelessWidget {
  const _RoomInviteCard({
    required this.invite,
    required this.mine,
    required this.expired,
    required this.joining,
    required this.onJoin,
  });

  final WorldRoomInvite invite;
  final bool mine;
  final bool expired;
  final bool joining;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final width = math.min(MediaQuery.sizeOf(context).width * 0.72, 300.0);
    return GestureDetector(
      key: ValueKey('world-room-card-${invite.code}'),
      behavior: HitTestBehavior.opaque,
      onTap: expired ? null : onJoin,
      child: Container(
        width: width,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: c.bgSecondary,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: c.separator, width: 0.5),
          boxShadow: [
            BoxShadow(
              color: c.glassShadow,
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.accentSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    CupertinoIcons.house_fill,
                    size: 17,
                    color: c.accent,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        invite.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${invite.campusName} · ${invite.spotName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.copyWith(color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: c.accentSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${invite.joinedCount}/${invite.maxMembers} 人',
                    style: AppText.caption.copyWith(
                      color: c.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(CupertinoIcons.time, size: 13, color: c.textTertiary),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '${_formatInviteTime(invite.startAt)} 出发',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(color: c.textSecondary),
                  ),
                ),
                if (invite.paceText != null)
                  Text(
                    invite.paceText!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(color: c.textSecondary),
                  ),
              ],
            ),
            if (invite.note != null && invite.note!.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                invite.note!.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption.copyWith(color: c.textSecondary),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    invite.hostName == null || invite.hostName!.trim().isEmpty
                        ? '房主约跑房间'
                        : '房主：${invite.hostName!.trim()}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(color: c.textTertiary),
                  ),
                ),
                const SizedBox(width: 8),
                CupertinoButton(
                  key: ValueKey('world-room-join-${invite.code}'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  minimumSize: const Size(0, 30),
                  color: expired ? c.bgSecondary : c.accent,
                  disabledColor: c.bgSecondary,
                  borderRadius: BorderRadius.circular(15),
                  onPressed: expired || joining ? null : onJoin,
                  child: Text(
                    expired
                        ? '已过期'
                        : joining
                        ? '申请中…'
                        : '申请加入',
                    style: AppText.caption.copyWith(
                      color: expired
                          ? c.textTertiary
                          : joining
                          ? c.textSecondary
                          : c.onAccent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.onSend,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.s2,
          AppSpacing.s1,
          AppSpacing.s2,
          AppSpacing.s1,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: GlassCard(
                padding: EdgeInsets.zero,
                borderRadius: 21,
                shadow: false,
                child: CupertinoTextField(
                  key: const ValueKey('world-input'),
                  controller: controller,
                  focusNode: focusNode,
                  enabled: enabled,
                  maxLines: 4,
                  minLines: 1,
                  maxLength: worldTextMaxChars,
                  textInputAction: TextInputAction.send,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  placeholder: enabled ? '发消息到世界频道…' : '世界频道未连接',
                  placeholderStyle: AppText.body.copyWith(
                    color: c.textTertiary,
                  ),
                  style: AppText.body.copyWith(color: c.textPrimary),
                  decoration: null,
                  onSubmitted: (_) => onSend(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) {
                final canSend = enabled && value.text.trim().isNotEmpty;
                return CupertinoButton(
                  key: const ValueKey('world-send'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  minimumSize: const Size(0, 42),
                  color: c.chatSend,
                  disabledColor: c.separator,
                  borderRadius: BorderRadius.circular(21),
                  onPressed: canSend ? onSend : null,
                  child: Text(
                    '发送',
                    style: AppText.body.copyWith(
                      color: canSend ? const Color(0xFFFFFFFF) : c.textTertiary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
