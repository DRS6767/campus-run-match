import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' hide GlassCard;

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/glass_dialogs.dart';
import '../../../core/widgets/ios_form_card.dart';
import '../../../core/widgets/ios_list.dart';
import '../../../core/widgets/liquid_glass_page.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/secondary_button.dart';
import '../data/ble_room_finder.dart';
import '../data/composite_nearby_room_finder.dart';
import '../data/mdns_discovery.dart';
import '../data/lan_room_finder.dart';
import '../../profile/domain/user_profile.dart';
import '../data/room_repository.dart';
import 'room_detail_page.dart';
import 'room_text.dart';

/// 附近房间：同一 Wi-Fi / 热点（UDP / mDNS）与附近 10–50 m（蓝牙 BLE 前台）正在共享的房间。
/// 点开可查看房主备注与资料摘要，点「申请加入」等待房主同意后进入房间和聊天室。
class NearbyRoomsPage extends StatefulWidget {
  const NearbyRoomsPage({
    super.key,
    this.finder,
    this.bleFinder,
    this.campusId,
    this.repository,
    this.clock,
  });

  /// 测试注入假局域网发现器；正常为 null（UDP 广播）。
  final NearbyRoomFinder? finder;

  /// 测试注入假蓝牙发现器；正常为 null（BLE 前台扫描）。
  final NearbyRoomFinder? bleFinder;

  /// 当前校区 ID，用于过滤蓝牙发现的同校区房间。
  final String? campusId;

  /// 房间仓库；支持 [RoomNearbyJoinable] 时点击直接加入。
  /// 为 null 时保留旧行为（只读查看房间详情）。
  final RoomRepository? repository;

  /// 测试注入固定时间。
  final DateTime Function()? clock;

  @override
  State<NearbyRoomsPage> createState() => _NearbyRoomsPageState();
}

class _NearbyRoomsPageState extends State<NearbyRoomsPage> {
  late final NearbyRoomFinder _finder = _buildFinder();
  String? _joiningCode;

  NearbyRoomFinder _buildFinder() {
    final lan = widget.finder ?? UdpNearbyRoomFinder();
    final ble = widget.bleFinder;
    if (widget.finder != null && ble == null) return lan;
    if (ble != null) return CompositeNearbyRoomFinder(lan: lan, ble: ble);
    final campusId = widget.campusId;
    if (campusId == null) return lan;
    return CompositeNearbyRoomFinder(
      lan: lan,
      mdns: MdnsNearbyRoomFinder(),
      ble: BleNearbyRoomFinder(campusId: campusId),
    );
  }

  List<LanRoom>? _rooms;
  bool _loading = true;
  bool _failed = false;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _search();
  }

  Future<void> _search() async {
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final rooms = await _finder.find();
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _rooms = rooms;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  void _openRoom(LanRoom item) {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => RoomDetailPage(
          room: item.room,
          campusName: item.campusName,
          remote: true,
        ),
      ),
    );
  }

  String _joinFailureMessage(String? reason) {
    return switch (reason) {
      'full' => '房间已满员，换一个附近房间试试。',
      'expired' => '房间已过期或加入申请已过期，换一个附近房间试试。',
      'rejected' => '房主拒绝了你的加入申请，换一个附近房间试试。',
      'not_found' => '房主已解散房间，或已经不在附近了。',
      _ => '没有收到房主确认：请靠近对方（同一 Wi-Fi 或蓝牙 10–50 米）再试一次。',
    };
  }

  Future<void> _showJoinFailure(String? reason) {
    return showGlassAlert(
      context,
      title: '加入房间失败',
      message: _joinFailureMessage(reason),
      actionLabel: '知道了',
    );
  }

  Future<bool?> _showDetails(LanRoom item) {
    final joinable = widget.repository is RoomNearbyJoinable;
    final c = AppColors.of(context);
    final hostRows = UserProfile.summaryRows(item.hostSummary);
    final sourceLabel = switch (item.source) {
      NearbyRoomSource.ble => '蓝牙 BLE（10–50 米）',
      NearbyRoomSource.mdns => 'Wi-Fi mDNS',
      NearbyRoomSource.world => '世界频道',
      NearbyRoomSource.lan => 'Wi-Fi 局域网 UDP',
    };
    final noteText = item.room.note?.trim().isNotEmpty == true
        ? item.room.note!
        : '无';
    final hostText = hostRows.isEmpty
        ? '房主未展示资料'
        : hostRows.map((r) => '${r.label}：${r.value}').join('\n');
    return GlassModalSheet.show<bool>(
      context: context,
      detents: const {GlassSheetDetent.fitted},
      builder: (sheetContext) => InheritedGlassSurfaceStyle(
        surfaceStyle: GlassSurfaceStyle.solid,
        child: ConstrainedBox(
          key: const ValueKey('nearby-room-sheet'),
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.page,
                      AppSpacing.s2,
                      AppSpacing.page,
                      0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const IosIconTile(CupertinoIcons.wifi),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                '${item.campusName} · ${item.room.spotName}',
                                style: AppText.title.copyWith(
                                  color: c.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.s2),
                        IosFormCard(
                          padding: EdgeInsets.zero,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _SheetInfoRow(
                                label: '房间码',
                                value: item.room.code,
                              ),
                              const IosFormSeparator(),
                              _SheetInfoRow(
                                label: '出发时间',
                                value: formatRoomStartLabel(item.room),
                              ),
                              const IosFormSeparator(),
                              _SheetInfoRow(
                                label: '距离 · 配速',
                                value: roomDistancePaceText(item.room),
                              ),
                              const IosFormSeparator(),
                              _SheetInfoRow(
                                label: '人数',
                                value:
                                    '${item.room.joinedCount} / ${item.room.maxMembers} 人',
                              ),
                              const IosFormSeparator(),
                              _SheetInfoRow(label: '发现方式', value: sourceLabel),
                              const IosFormSeparator(),
                              _SheetInfoRow(
                                label: '备注',
                                value: noteText,
                                stacked: true,
                              ),
                              const IosFormSeparator(),
                              _SheetInfoRow(
                                label: '房主资料',
                                value: hostText,
                                stacked: true,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.s2),
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Text(
                            joinable
                                ? '点击「申请加入」后等待房主审批，房主能看到你选择「展示」的资料；同意后进入房间和本地聊天室，拒绝或过期会提示。'
                                : '当前为只读查看；此页面未连接本地房间仓库，无法直接申请加入。',
                            style: AppText.caption.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.s2),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.page,
                    AppSpacing.s1,
                    AppSpacing.page,
                    AppSpacing.s2,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (joinable) ...[
                        PrimaryButton(
                          key: const ValueKey('nearby-sheet-join'),
                          label: '申请加入',
                          onPressed: () => Navigator.of(sheetContext).pop(true),
                        ),
                        const SizedBox(height: AppSpacing.s1),
                      ],
                      SecondaryButton(
                        key: const ValueKey('nearby-sheet-close'),
                        label: '关闭',
                        onPressed: () => Navigator.of(sheetContext).pop(false),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _onRoomTap(LanRoom item) async {
    if (_joiningCode != null) return;
    if (widget.repository is! RoomNearbyJoinable) {
      _openRoom(item);
      return;
    }
    final join = await _showDetails(item);
    if (join == true && mounted) await _joinRoom(item);
  }

  Future<void> _joinRoom(LanRoom item) async {
    if (_joiningCode != null) return;
    final repository = widget.repository;
    if (repository is! RoomNearbyJoinable) return;
    final joinable = repository as RoomNearbyJoinable;
    setState(() => _joiningCode = item.room.code);
    final RoomJoinOutcome outcome;
    try {
      outcome = await joinable.joinNearby(item);
    } catch (_) {
      if (!mounted) return;
      setState(() => _joiningCode = null);
      await _showJoinFailure('unavailable');
      return;
    }
    if (!mounted) return;
    setState(() => _joiningCode = null);
    final joined = outcome.room;
    if (outcome.pending) {
      final pendingRoom = joined ?? item.room;
      final leftPending = await Navigator.of(context).push<Object?>(
        CupertinoPageRoute<Object?>(
          builder: (_) => RoomDetailPage(
            room: pendingRoom,
            campusName: item.campusName,
            repository: repository,
            clock: widget.clock,
            pendingApproval: true,
            hostSummary: outcome.hostSummary.isNotEmpty
                ? outcome.hostSummary
                : item.hostSummary,
            matchNotice: '已提交加入申请，等待房主审批；同意后自动进入房间和聊天室，被拒绝或过期会提示。',
          ),
        ),
      );
      if (leftPending == true && mounted) unawaited(_search());
      return;
    }
    if (!outcome.ok || joined == null) {
      await _showJoinFailure(outcome.reason);
      if (mounted) unawaited(_search());
      return;
    }
    final left = await Navigator.of(context).push<Object?>(
      CupertinoPageRoute<Object?>(
        builder: (_) => RoomDetailPage(
          room: joined,
          campusName: item.campusName,
          repository: repository,
          clock: widget.clock,
          joinedMember: true,
          hostSummary: outcome.hostSummary.isNotEmpty
              ? outcome.hostSummary
              : item.hostSummary,
          matchNotice:
              '已加入附近房间，当前 ${joined.joinedCount} / ${joined.maxMembers} 人。',
        ),
      ),
    );
    if (left == true && mounted) unawaited(_search());
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return LiquidGlassPage(
      title: '附近房间',
      child: SafeArea(child: _body(c)),
    );
  }

  Widget _body(AppColors c) {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CupertinoActivityIndicator(),
            const SizedBox(height: AppSpacing.s2),
            Text(
              '正在并行搜索同一 Wi-Fi（UDP / mDNS）与附近蓝牙房间…',
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      );
    }
    if (_failed) {
      return EmptyState(
        key: const ValueKey('nearby-rooms-error'),
        icon: CupertinoIcons.search,
        title: '搜索失败',
        message: '请确认已连接 Wi-Fi 或热点、开启蓝牙，并允许本地网络与附近设备权限。',
        primaryLabel: '重新搜索',
        onPrimary: _search,
      );
    }
    final rooms = _rooms ?? const <LanRoom>[];
    if (rooms.isEmpty) {
      return EmptyState(
        key: const ValueKey('nearby-rooms-empty'),
        icon: CupertinoIcons.search,
        title: '附近没有房间',
        message: '请确认大家连着同一个 Wi-Fi，或对方在房间详情页开启了「共享给附近设备」并靠近（蓝牙 10–50 米）。',
        primaryLabel: '重新搜索',
        onPrimary: _search,
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.s2,
        AppSpacing.page,
        AppSpacing.s3,
      ),
      children: [
        Text(
          '附近发现 ${rooms.length} 个房间 · 点开看备注，申请后等房主同意',
          key: const ValueKey('nearby-rooms-count'),
          style: AppText.caption.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: AppSpacing.s1),
        GlassCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < rooms.length; i++) ...[
                if (i > 0) const IosInsetSeparator(),
                _NearbyRoomRow(
                  key: ValueKey('nearby-room-${rooms[i].room.code}'),
                  item: rooms[i],
                  joining: _joiningCode == rooms[i].room.code,
                  showJoin: widget.repository is RoomNearbyJoinable,
                  joinEnabled: _joiningCode == null,
                  onTap: () => _onRoomTap(rooms[i]),
                  onJoin: () => _joinRoom(rooms[i]),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.s3),
        SecondaryButton(
          key: const ValueKey('nearby-refresh'),
          label: '重新搜索',
          onPressed: _search,
        ),
        const SizedBox(height: AppSpacing.s2),
        Text(
          '点开可查看完整备注和房主授权展示的资料；点「申请加入」后等待房主同意，同意后自动进入房间和本地聊天室，拒绝或过期会提示。支持同一 Wi-Fi（UDP / mDNS）与蓝牙 10–50 米前台发现；同一房间多通道只显示一个。若搜不到，可改用房间码、扫房间二维码，或开手机热点重试。',
          textAlign: TextAlign.center,
          style: AppText.caption.copyWith(color: c.textSecondary),
        ),
      ],
    );
  }
}

class _NearbyRoomRow extends StatelessWidget {
  const _NearbyRoomRow({
    super.key,
    required this.item,
    required this.joining,
    required this.showJoin,
    required this.joinEnabled,
    required this.onTap,
    required this.onJoin,
  });

  final LanRoom item;
  final bool joining;
  final bool showJoin;
  final bool joinEnabled;
  final VoidCallback onTap;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final room = item.room;
    final hostRows = UserProfile.summaryRows(item.hostSummary);
    final sourceLabel = item.source == NearbyRoomSource.ble
        ? '蓝牙'
        : item.source == NearbyRoomSource.mdns
        ? 'mDNS'
        : 'Wi-Fi';
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          Expanded(
            child: CupertinoButton(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s2,
                vertical: 12,
              ),
              minimumSize: const Size(0, 56),
              pressedOpacity: 0.55,
              onPressed: () {
                HapticFeedback.selectionClick();
                onTap();
              },
              child: Row(
                children: [
                  IosIconTile(
                    item.source == NearbyRoomSource.ble
                        ? CupertinoIcons.house_fill
                        : CupertinoIcons.wifi,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${item.campusName} · ${room.spotName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.body.copyWith(
                            color: c.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${room.joinedCount}/${room.maxMembers}人 · '
                          '出发 ${formatRoomDateTime(room.startAt)} · '
                          '${roomDistancePaceText(room)} · '
                          '$sourceLabel',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.caption.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                        if ((room.note ?? '').trim().isNotEmpty)
                          Text(
                            '备注：${room.note}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        if (hostRows.isNotEmpty)
                          Text(
                            '房主：${hostRows.map((r) => '${r.label} ${r.value}').join(' · ')}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(
              left: AppSpacing.s1,
              right: AppSpacing.s2,
            ),
            child: joining
                ? const CupertinoActivityIndicator()
                : showJoin
                ? SizedBox(
                    width: 88,
                    child: SecondaryButton(
                      key: ValueKey('nearby-join-${room.code}'),
                      label: '申请加入',
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s1,
                      ),
                      onPressed: joinEnabled ? onJoin : null,
                    ),
                  )
                : Icon(
                    CupertinoIcons.chevron_forward,
                    size: 18,
                    color: c.textTertiary,
                  ),
          ),
        ],
      ),
    );
  }
}

/// 附近房间详情表单行：短值左右排布，长文本（备注 / 房主资料）上下堆叠。
class _SheetInfoRow extends StatelessWidget {
  const _SheetInfoRow({
    required this.label,
    required this.value,
    this.stacked = false,
  });

  final String label;
  final String value;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    if (stacked) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.s2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: 4),
            Text(value, style: AppText.body.copyWith(color: c.textPrimary)),
          ],
        ),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s2),
        child: Row(
          children: [
            IosFormLabel(label),
            const SizedBox(width: AppSpacing.s1),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: AppText.body.copyWith(color: c.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
