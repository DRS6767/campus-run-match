import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../../core/geo/geo_utils.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/glass_dialogs.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/tab_page_scaffold.dart';
import '../../location/data/location_service.dart';
import '../../room/data/default_room_repository.dart';
import '../../room/data/lan_room_finder.dart';
import '../../room/data/room_repository.dart';
import '../../room/data/world_channel_service.dart';
import '../../room/domain/active_rooms.dart';
import '../../room/domain/run_room.dart';
import '../../room/presentation/active_rooms_section.dart';
import '../../room/presentation/create_room_sheet.dart';
import '../../room/presentation/join_room_page.dart';
import '../../room/presentation/nearby_rooms_page.dart';
import '../../room/presentation/quick_match_sheet.dart';
import '../../room/presentation/room_detail_page.dart';
import '../../room/presentation/world_channel_page.dart';
import '../../room/presentation/world_channel_scope.dart';
import '../../room/presentation/scan_room_qr_page.dart';
import '../../run/application/run_list_controller.dart';
import '../../run/presentation/run_tracking_page.dart';
import '../application/campus_selection_controller.dart';
import '../domain/campus.dart';
import 'campus_map.dart';
import 'location_page.dart';

/// 校区主页（已确认校区后的约跑 tab）。
///
/// 与记录 / 设置一致的 iOS 大标题「约跑」+ 右上角切换校区胶囊
/// → 当前校区分组行 → 校区地图（中心圈 + 集合点 marker + 署名）
/// → 集合点分组列表 → 组队操作分组列表（快速匹配 / 创建房间 / 输入房间码 /
/// 附近房间 / 扫码加入）→ 当前房间 → 「开始跑步」。
class CampusHomePage extends StatefulWidget {
  const CampusHomePage({
    super.key,
    required this.campus,
    required this.controller,
    this.locationService,
    this.tileProvider,
    this.runController,
    this.roomRepository,
    this.nearbyRoomFinder,
    this.bleRoomFinder,
    this.qrScannerBuilder,
    this.clock,
    this.worldChannel,
  });

  final Campus campus;
  final CampusSelectionController controller;
  final LocationService? locationService;

  /// 测试注入假瓦片源；正常启动为 null。
  final TileProvider? tileProvider;

  /// 跑步记录 controller（由 HomeShell 共享；直接构造页面时可为 null）。
  final RunListController? runController;

  /// 房间仓库（由 HomeShell 共享；直接构造页面时按需自建）。
  final RoomRepository? roomRepository;

  /// 测试注入假局域网发现器；正常为 null（UDP 广播）。
  final NearbyRoomFinder? nearbyRoomFinder;

  /// 测试注入假蓝牙发现器；正常为 null（BLE 前台扫描当前校区）。
  final NearbyRoomFinder? bleRoomFinder;

  /// 测试注入假扫码区域；正常为 null（相机扫描）。
  final RoomQrScannerBuilder? qrScannerBuilder;

  /// 测试注入固定时钟（当前房间过期判断 / 详情时间）。
  final DateTime Function()? clock;

  /// App 级世界频道服务（自动加入附近公共频道）；直接构造页面时可为 null。
  final WorldChannelService? worldChannel;

  @override
  State<CampusHomePage> createState() => _CampusHomePageState();
}

class _CampusHomePageState extends State<CampusHomePage> {
  int _roomReloadToken = 0;
  WorldChannelService? _fallbackWorld;
  late final RoomRepository _fallbackRoomRepository =
      createDefaultRoomRepository();

  @override
  void dispose() {
    _fallbackWorld?.dispose();
    _fallbackWorld = null;
    super.dispose();
  }

  Future<void> _openWorldChannel(BuildContext context) async {
    var world = widget.worldChannel ?? WorldChannelScope.maybeOf(context);
    final created = world == null;
    if (world == null) {
      world = WorldChannelService();
      _fallbackWorld = world;
    }
    if (!world.isRunning) unawaited(world.start());
    final activeWorld = world;
    await Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => WorldChannelPage(
          worldChannel: activeWorld,
          repository: _roomRepository,
          campuses: widget.controller.campuses,
          locationService: widget.locationService,
          clock: widget.clock,
        ),
      ),
    );
    if (created) {
      _fallbackWorld?.dispose();
      _fallbackWorld = null;
    }
  }

  RoomRepository get _roomRepository =>
      widget.roomRepository ?? _fallbackRoomRepository;

  void _reloadRooms() {
    if (!mounted) return;
    setState(() => _roomReloadToken++);
  }

  Coordinate? _spotCoordinateFor(RunRoom room) {
    for (final spot in widget.campus.spots) {
      if (spot.id == room.spotId) return spot.coordinate;
    }
    return null;
  }

  Future<void> _createRoom(BuildContext context) async {
    final repository = _roomRepository;
    final room = await showCreateRoomSheet(
      context,
      campus: widget.campus,
      repository: repository,
    );
    if (room == null || !context.mounted) return;
    await Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => RoomDetailPage(
          room: room,
          campusName: widget.campus.displayName,
          campus: widget.campus,
          repository: repository,
          clock: widget.clock,
          spotCoordinate: _spotCoordinateFor(room),
          locationService: widget.locationService,
        ),
      ),
    );
    _reloadRooms();
  }

  Future<void> _joinRoom(BuildContext context) async {
    final repository = _roomRepository;
    await Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => JoinRoomPage(
          repository: repository,
          campuses: widget.controller.campuses,
          locationService: widget.locationService,
          clock: widget.clock,
          campusId: widget.campus.id,
          nearbyFinder: widget.nearbyRoomFinder,
        ),
      ),
    );
    _reloadRooms();
  }

  /// 当前校区仍在匹配时间窗内的已有匹配池（用于避免重复开池）。
  Future<RunRoom?> _activeMatchingPool() async {
    try {
      final all = await _roomRepository.listAll();
      final now = (widget.clock ?? DateTime.now)();
      final active = activeRoomsForCampus(
        rooms: all,
        campusId: widget.campus.id,
        now: now,
      );
      for (final room in active) {
        if (room.isPool &&
            room.matchUntil != null &&
            room.matchUntil!.isAfter(now)) {
          return room;
        }
      }
    } catch (_) {
      // 读取本机房间失败时按没有既有池处理，不阻塞快速匹配。
    }
    return null;
  }

  Future<void> _openPoolRoom(RunRoom room) async {
    final repository = _roomRepository;
    var joinedMember = false;
    if (repository is RoomMembershipAware) {
      try {
        joinedMember = await (repository as RoomMembershipAware).isJoinedMember(
          room.id,
        );
      } catch (_) {
        joinedMember = false;
      }
    }
    if (!mounted || !context.mounted) return;
    await Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => RoomDetailPage(
          room: room,
          campusName: widget.campus.displayName,
          campus: widget.campus,
          repository: repository,
          clock: widget.clock,
          remote: false,
          joinedMember: joinedMember,
          matchNotice: joinedMember
              ? '你正在这个匹配池里，当前 ${room.joinedCount} / ${room.maxMembers} 人。'
              : null,
          spotCoordinate: joinedMember ? null : _spotCoordinateFor(room),
          locationService: widget.locationService,
        ),
      ),
    );
    _reloadRooms();
  }

  Future<void> _quickMatch(BuildContext context) async {
    final repository = _roomRepository;
    final existing = await _activeMatchingPool();
    if (!context.mounted) return;
    if (existing != null) {
      final choice = await showGlassActionPicker<String>(
        context,
        title: '你已在一个匹配池中',
        message:
            '房间码 ${existing.code} · ${existing.spotName} · '
            '${existing.joinedCount} / ${existing.maxMembers} 人\n'
            '回到当前匹配池；或仍然重新匹配（将删除当前匹配记录，不再保留在匹配池与房间列表里）。',
        options: {'回到当前匹配池': 'reopen', '仍然重新匹配': 'rematch'},
      );
      if (!context.mounted) return;
      if (choice == 'reopen') {
        await _openPoolRoom(existing);
        return;
      }
      if (choice != 'rematch') return;
      // 重新匹配前先删掉旧匹配记录：退出/解散后不残留在匹配池或房间列表里。
      try {
        await repository.leave(existing.id);
      } catch (_) {
        // 清理失败不阻塞重新匹配；回到主页时仍会重新加载房间列表。
      }
      if (!mounted || !context.mounted) return;
      _reloadRooms();
    }
    if (repository is! RoomMatchmaker) {
      await showGlassAlert(
        context,
        title: '快速匹配不可用',
        message: '当前房间仓库不支持快速匹配，仍可使用本机创建房间、附近房间和扫码加入。',
        actionLabel: '知道了',
      );
      return;
    }
    final result = await showQuickMatchSheet(
      context,
      campus: widget.campus,
      matchmaker: repository as RoomMatchmaker,
    );
    if (result == null || !context.mounted) return;
    final member = !result.isOwner && !result.pending;
    final room = result.room;
    final notice = result.pending
        ? '已向附近匹配池提交加入申请，等待房主审批；同意后自动进入房间，被拒绝或过期会提示。'
        : member
        ? '已自动加入匹配池，当前 ${room.joinedCount} / ${room.maxMembers} 人。'
        : '已创建匹配池并自动向附近（Wi-Fi / 蓝牙）广播：附近的人搜索到后可看到你的备注与资料摘要并申请加入，需你同意。';
    await Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => RoomDetailPage(
          room: room,
          campusName: widget.campus.displayName,
          campus: widget.campus,
          repository: repository,
          clock: widget.clock,
          remote: false,
          joinedMember: member,
          pendingApproval: result.pending,
          hostSummary: result.hostSummary,
          matchNotice: notice,
          spotCoordinate: member || result.pending
              ? null
              : _spotCoordinateFor(room),
          locationService: widget.locationService,
        ),
      ),
    );
    _reloadRooms();
  }

  Future<void> _openNearbyRooms(BuildContext context) async {
    await Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => NearbyRoomsPage(
          finder: widget.nearbyRoomFinder,
          bleFinder: widget.bleRoomFinder,
          campusId: widget.campus.id,
          repository: _roomRepository,
          clock: widget.clock,
        ),
      ),
    );
    _reloadRooms();
  }

  void _scanRoomQr(BuildContext context) {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => ScanRoomQrPage(
          scannerBuilder: widget.qrScannerBuilder,
          repository: _roomRepository,
          clock: widget.clock,
        ),
      ),
    );
  }

  void _startRun(BuildContext context) {
    final shared = widget.runController;
    final controller = shared ?? RunListController();
    Navigator.of(context)
        .push(
          CupertinoPageRoute<void>(
            builder: (_) => RunTrackingPage(
              runController: controller,
              locationService: widget.locationService,
              tileProvider: widget.tileProvider,
              initialCenter: widget.campus.center,
            ),
          ),
        )
        .whenComplete(() {
          if (shared == null) controller.dispose();
        });
  }

  void _openSwitcher(BuildContext context) {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => LocationPage(
          controller: widget.controller,
          locationService: widget.locationService,
          inTab: false,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final campus = widget.campus;
    final world = widget.worldChannel ?? WorldChannelScope.maybeOf(context);
    final switchCampusPill = GlassPill(
      padding: EdgeInsets.zero,
      child: SizedBox(
        height: AppSpacing.minTouch,
        child: CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          minimumSize: const Size(0, AppSpacing.minTouch),
          onPressed: () => _openSwitcher(context),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '切换校区',
                style: AppText.caption.copyWith(
                  color: c.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 2),
              Icon(CupertinoIcons.chevron_forward, size: 14, color: c.accent),
            ],
          ),
        ),
      ),
    );
    return TabPageScaffold(
      title: '约跑',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (world != null) ...[
            GlassPill(
              padding: EdgeInsets.zero,
              child: SizedBox(
                height: AppSpacing.minTouch,
                child: CupertinoButton(
                  key: const ValueKey('world-channel-button'),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, AppSpacing.minTouch),
                  onPressed: () => _openWorldChannel(context),
                  child: ListenableBuilder(
                    listenable: world,
                    builder: (context, _) => Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(CupertinoIcons.globe, size: 14, color: c.accent),
                        const SizedBox(width: 4),
                        Text(
                          world.isRunning
                              ? '世界频道 ${world.onlineCount}'
                              : '世界频道',
                          style: AppText.caption.copyWith(
                            color: c.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          switchCampusPill,
        ],
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.page,
          AppSpacing.s2,
          AppSpacing.page,
          132,
        ),
        children: [
          GlassCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _CampusRow(campus: campus, onTap: () => _openSwitcher(context)),
                const _InsetSeparator(),
                Padding(
                  padding: const EdgeInsets.all(6),
                  child: CampusMap(
                    campus: campus,
                    tileProvider: widget.tileProvider,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.s3),
          Padding(
            padding: const EdgeInsets.only(
              left: AppSpacing.s1,
              bottom: AppSpacing.s1,
            ),
            child: Text(
              '集合点',
              style: AppText.caption.copyWith(
                color: c.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (campus.spots.isEmpty)
            GlassCard(
              padding: const EdgeInsets.all(AppSpacing.s2),
              child: Text(
                '这个校区还没有集合点。',
                style: AppText.caption.copyWith(color: c.textSecondary),
              ),
            )
          else
            GlassCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < campus.spots.length; i++) ...[
                    if (i > 0) const _InsetSeparator(),
                    _SpotRow(
                      key: ValueKey('spot-row-${campus.spots[i].id}'),
                      name: campus.spots[i].name,
                    ),
                  ],
                ],
              ),
            ),
          const SizedBox(height: AppSpacing.s3),
          GlassCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _HomeActionRow(
                  key: const ValueKey('quick-match-button'),
                  icon: CupertinoIcons.bolt_fill,
                  label: '快速匹配',
                  onTap: () => _quickMatch(context),
                ),
                const _InsetSeparator(),
                _HomeActionRow(
                  key: const ValueKey('create-room-button'),
                  icon: CupertinoIcons.house_fill,
                  label: '我要当房主',
                  onTap: () => _createRoom(context),
                ),
                const _InsetSeparator(),
                _HomeActionRow(
                  key: const ValueKey('join-room-button'),
                  icon: CupertinoIcons.number,
                  label: '输入房间码加入',
                  onTap: () => _joinRoom(context),
                ),
                const _InsetSeparator(),
                _HomeActionRow(
                  key: const ValueKey('nearby-rooms-button'),
                  icon: CupertinoIcons.wifi,
                  label: '附近房间',
                  onTap: () => _openNearbyRooms(context),
                ),
                const _InsetSeparator(),
                _HomeActionRow(
                  key: const ValueKey('scan-room-qr-button'),
                  icon: CupertinoIcons.qrcode_viewfinder,
                  label: '扫码加入',
                  onTap: () => _scanRoomQr(context),
                ),
              ],
            ),
          ),
          ActiveRoomsSection(
            campus: campus,
            repository: _roomRepository,
            reloadToken: _roomReloadToken,
            clock: widget.clock,
            locationService: widget.locationService,
          ),
          const SizedBox(height: AppSpacing.s2),
          PrimaryButton(label: '开始跑步', onPressed: () => _startRun(context)),
        ],
      ),
    );
  }
}

/// 28×28 强调色图标底（分组列表 leading），对齐耄耋阅读的设置 / 列表行。
class _AccentIconTile extends StatelessWidget {
  const _AccentIconTile(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Icon(icon, size: 17, color: c.accent),
    );
  }
}

/// 分组列表内的缩进行分隔线（与文字起始位置对齐）。
class _InsetSeparator extends StatelessWidget {
  const _InsetSeparator();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 56),
      child: SizedBox(height: 0.5, child: ColoredBox(color: c.separator)),
    );
  }
}

/// 当前校区行：点按同样进入切换校区。
class _CampusRow extends StatelessWidget {
  const _CampusRow({required this.campus, required this.onTap});

  final Campus campus;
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
              const _AccentIconTile(CupertinoIcons.location_fill),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  campus.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body.copyWith(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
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

/// 集合点分组行。
class _SpotRow extends StatelessWidget {
  const _SpotRow({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s2),
        child: Row(
          children: [
            const _AccentIconTile(CupertinoIcons.location),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '· $name',
                style: AppText.body.copyWith(color: c.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 约跑操作行：图标底 + 文案 + 右箭头，保留各按钮原有 key。
class _HomeActionRow extends StatelessWidget {
  const _HomeActionRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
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
              _AccentIconTile(icon),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: AppText.body.copyWith(color: c.textPrimary),
                ),
              ),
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
