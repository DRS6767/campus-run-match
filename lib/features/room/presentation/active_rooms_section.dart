import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../../../core/geo/geo_utils.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/ios_list.dart';
import '../../campus/domain/campus.dart';
import '../../location/data/location_service.dart';
import '../data/room_repository.dart';
import '../domain/active_rooms.dart';
import '../domain/run_room.dart';
import 'room_detail_page.dart';
import 'room_text.dart';

/// 校区主页的「当前房间」快捷入口：只展示当前校区未过期的本机房间，
/// 点按直接回到房间详情；退出房间返回后自动刷新。
class ActiveRoomsSection extends StatefulWidget {
  const ActiveRoomsSection({
    super.key,
    required this.campus,
    required this.repository,
    required this.reloadToken,
    this.clock,
    this.locationService,
  });

  final Campus campus;
  final RoomRepository repository;
  final int reloadToken;
  final DateTime Function()? clock;
  final LocationService? locationService;

  @override
  State<ActiveRoomsSection> createState() => _ActiveRoomsSectionState();
}

class _ActiveRoomsSectionState extends State<ActiveRoomsSection> {
  List<RunRoom> _rooms = const [];
  bool _loaded = false;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant ActiveRoomsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloadToken != widget.reloadToken ||
        oldWidget.campus.id != widget.campus.id ||
        oldWidget.repository != widget.repository) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final requestId = ++_requestId;
    try {
      final all = await widget.repository.listAll();
      if (!mounted || requestId != _requestId) return;
      final now = (widget.clock ?? DateTime.now)();
      setState(() {
        _rooms = activeRoomsForCampus(
          rooms: all,
          campusId: widget.campus.id,
          now: now,
        );
        _loaded = true;
      });
    } catch (_) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _rooms = const [];
        _loaded = true;
      });
    }
  }

  Future<void> _open(RunRoom room) async {
    Coordinate? spotCoordinate;
    for (final spot in widget.campus.spots) {
      if (spot.id == room.spotId) {
        spotCoordinate = spot.coordinate;
        break;
      }
    }
    var joinedMember = false;
    if (widget.repository is RoomMembershipAware) {
      try {
        joinedMember = await (widget.repository as RoomMembershipAware)
            .isJoinedMember(room.id);
      } catch (_) {
        joinedMember = false;
      }
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => RoomDetailPage(
          room: room,
          campusName: widget.campus.displayName,
          campus: widget.campus,
          repository: widget.repository,
          clock: widget.clock,
          remote: false,
          joinedMember: joinedMember,
          spotCoordinate: spotCoordinate,
          locationService: widget.locationService,
        ),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded || _rooms.isEmpty) return const SizedBox.shrink();
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.s3, bottom: AppSpacing.s2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '当前房间',
                  style: AppText.title.copyWith(color: c.textPrimary),
                ),
              ),
              Text(
                '${_rooms.length} 个进行中',
                style: AppText.caption.copyWith(color: c.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s1),
          GlassCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < _rooms.length; i++) ...[
                  if (i > 0) const IosInsetSeparator(),
                  _ActiveRoomRow(
                    key: ValueKey('active-room-${_rooms[i].code}'),
                    room: _rooms[i],
                    onTap: () => _open(_rooms[i]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveRoomRow extends StatelessWidget {
  const _ActiveRoomRow({super.key, required this.room, required this.onTap});

  final RunRoom room;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(0, 52),
      pressedOpacity: 0.55,
      onPressed: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s2),
          child: Row(
            children: [
              IosIconTile(
                room.isPool
                    ? CupertinoIcons.bolt_fill
                    : CupertinoIcons.house_fill,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '房间码 ${room.code}',
                      style: AppText.body.copyWith(
                        color: c.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${room.isPool ? '匹配池 · ' : ''}${room.spotName} · '
                      '${formatRoomStartLabel(room)}'
                      '${room.isPool ? ' · ${room.joinedCount}/${room.maxMembers} 人' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.s1),
              Icon(
                CupertinoIcons.chevron_forward,
                size: 18,
                color: c.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
