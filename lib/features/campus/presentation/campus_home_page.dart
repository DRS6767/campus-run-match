import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../../core/geo/geo_utils.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/glass_dialogs.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/secondary_button.dart';
import '../../location/data/location_service.dart';
import '../../room/data/default_room_repository.dart';
import '../../room/data/lan_room_finder.dart';
import '../../room/data/room_repository.dart';
import '../../room/domain/active_rooms.dart';
import '../../room/domain/run_room.dart';
import '../../room/presentation/active_rooms_section.dart';
import '../../room/presentation/create_room_sheet.dart';
import '../../room/presentation/join_room_page.dart';
import '../../room/presentation/nearby_rooms_page.dart';
import '../../room/presentation/quick_match_sheet.dart';
import '../../room/presentation/room_detail_page.dart';
import '../../room/presentation/scan_room_qr_page.dart';
import '../../run/application/run_list_controller.dart';
import '../../run/presentation/run_tracking_page.dart';
import '../application/campus_selection_controller.dart';
import '../domain/campus.dart';
import 'campus_map.dart';
import 'location_page.dart';

/// 校区主页（已确认校区后的约跑 tab）。
///
/// 头部「‹ 切换校区 + 校区名」→ 校区地图（中心圈 + 集合点 marker + 署名）
/// → 集合点列表 → 「创建房间 / 输入房间码加入 / 附近房间 / 扫码加入」
/// → 当前房间 → 「开始跑步」。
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

  @override
  State<CampusHomePage> createState() => _CampusHomePageState();
}

class _CampusHomePageState extends State<CampusHomePage> {
  int _roomReloadToken = 0;
  late final RoomRepository _fallbackRoomRepository =
      createDefaultRoomRepository();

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
        options: {
          '回到当前匹配池': 'reopen',
          '仍然重新匹配': 'rematch',
        },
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
          spotCoordinate: member || result.pending ? null : _spotCoordinateFor(room),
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
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.page,
          AppSpacing.s1,
          AppSpacing.page,
          132,
        ),
        children: [
          Row(
            children: [
              GlassPill(
                padding: EdgeInsets.zero,
                child: SizedBox(
                  height: AppSpacing.minTouch,
                  child: CupertinoButton(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s2,
                    ),
                    minimumSize: const Size(0, AppSpacing.minTouch),
                    onPressed: () => _openSwitcher(context),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          CupertinoIcons.chevron_back,
                          size: 18,
                          color: c.accent,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '切换校区',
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
              const SizedBox(width: AppSpacing.s2),
              Expanded(
                child: Text(
                  campus.displayName,
                  style: AppText.title.copyWith(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s2),
          GlassCard(
            padding: const EdgeInsets.all(6),
            borderRadius: 24,
            child: CampusMap(campus: campus, tileProvider: widget.tileProvider),
          ),
          const SizedBox(height: AppSpacing.s3),
          GlassCard(
            padding: const EdgeInsets.all(AppSpacing.s2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      CupertinoIcons.location_fill,
                      size: 16,
                      color: c.accent,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '集合点',
                      style: AppText.body.copyWith(
                        color: c.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.s1),
                if (campus.spots.isEmpty)
                  Text(
                    '这个校区还没有集合点。',
                    style: AppText.caption.copyWith(color: c.textSecondary),
                  )
                else
                  for (final spot in campus.spots)
                    ConstrainedBox(
                      key: ValueKey('spot-row-${spot.id}'),
                      constraints: const BoxConstraints(
                        minHeight: AppSpacing.minTouch,
                      ),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '· ${spot.name}',
                          style: AppText.body.copyWith(color: c.textPrimary),
                        ),
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.s3),
          Row(
            children: [
              Expanded(
                child: SecondaryButton(
                  key: const ValueKey('create-room-button'),
                  label: '我要当房主',
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s1,
                  ),
                  onPressed: () => _createRoom(context),
                ),
              ),
              const SizedBox(width: AppSpacing.s2),
              Expanded(
                child: SecondaryButton(
                  key: const ValueKey('join-room-button'),
                  label: '输入房间码加入',
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s1,
                  ),
                  onPressed: () => _joinRoom(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s2),
          Row(
            children: [
              Expanded(
                child: SecondaryButton(
                  key: const ValueKey('nearby-rooms-button'),
                  label: '附近房间',
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s1,
                  ),
                  onPressed: () => _openNearbyRooms(context),
                ),
              ),
              const SizedBox(width: AppSpacing.s2),
              Expanded(
                child: SecondaryButton(
                  key: const ValueKey('scan-room-qr-button'),
                  label: '扫码加入',
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s1,
                  ),
                  onPressed: () => _scanRoomQr(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s2),
          SecondaryButton(
            key: const ValueKey('quick-match-button'),
            label: '快速匹配',
            onPressed: () => _quickMatch(context),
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
