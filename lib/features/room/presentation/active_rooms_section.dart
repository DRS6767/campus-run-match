import 'dart:async';

import 'package:flutter/cupertino.dart';

import '../../../core/geo/geo_utils.dart';
import '../../../core/theme/app_tokens.dart';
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
          remote: joinedMember,
          cloudRemote: joinedMember,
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
          Text('当前房间', style: AppText.title.copyWith(color: c.textPrimary)),
          const SizedBox(height: AppSpacing.s1),
          for (final room in _rooms) ...[
            CupertinoButton(
              key: ValueKey('active-room-${room.code}'),
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, AppSpacing.minTouch),
              onPressed: () => _open(room),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.s2),
                decoration: BoxDecoration(
                  color: c.bgSecondary,
                  borderRadius: BorderRadius.circular(AppRadius.l),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '房间码 ${room.code}',
                            style: AppText.body.copyWith(color: c.textPrimary),
                          ),
                          const SizedBox(height: AppSpacing.s1),
                          Text(
                            '${room.isPool ? '匹配池 · ' : ''}${room.spotName} · '
                            '${formatRoomStartLabel(room)}'
                            '${room.isPool ? ' · ${room.joinedCount}/${room.maxMembers} 人' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      CupertinoIcons.chevron_forward,
                      size: 20,
                      color: c.textTertiary,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.s1),
          ],
        ],
      ),
    );
  }
}
