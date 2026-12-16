import 'package:flutter/cupertino.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/secondary_button.dart';
import '../data/ble_room_finder.dart';
import '../data/composite_nearby_room_finder.dart';
import '../data/lan_room_finder.dart';
import 'room_detail_page.dart';
import 'room_text.dart';

/// 附近房间：同一 Wi-Fi / 热点（UDP）与附近 10–50 m（蓝牙 BLE 前台）正在共享的房间。
class NearbyRoomsPage extends StatefulWidget {
  const NearbyRoomsPage({
    super.key,
    this.finder,
    this.bleFinder,
    this.campusId,
  });

  /// 测试注入假局域网发现器；正常为 null（UDP 广播）。
  final NearbyRoomFinder? finder;

  /// 测试注入假蓝牙发现器；正常为 null（BLE 前台扫描）。
  final NearbyRoomFinder? bleFinder;

  /// 当前校区 ID，用于过滤蓝牙发现的同校区房间。
  final String? campusId;

  @override
  State<NearbyRoomsPage> createState() => _NearbyRoomsPageState();
}

class _NearbyRoomsPageState extends State<NearbyRoomsPage> {
  late final NearbyRoomFinder _finder = _buildFinder();

  NearbyRoomFinder _buildFinder() {
    final lan = widget.finder ?? UdpNearbyRoomFinder();
    final ble = widget.bleFinder;
    if (widget.finder != null && ble == null) return lan;
    if (ble != null) return CompositeNearbyRoomFinder(lan: lan, ble: ble);
    final campusId = widget.campusId;
    if (campusId == null) return lan;
    return CompositeNearbyRoomFinder(
      lan: lan,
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

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return CupertinoPageScaffold(
      backgroundColor: c.bg,
      navigationBar: CupertinoNavigationBar(
        backgroundColor: c.bg,
        border: Border(bottom: BorderSide(color: c.separator, width: 0.5)),
        middle: Text(
          '附近房间',
          style: AppText.title.copyWith(color: c.textPrimary),
        ),
      ),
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
              '正在搜索同一 Wi-Fi 与附近蓝牙房间…',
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
          '附近发现 ${rooms.length} 个房间',
          key: const ValueKey('nearby-rooms-count'),
          style: AppText.caption.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: AppSpacing.s1),
        for (final item in rooms) ...[
          GestureDetector(
            key: ValueKey('nearby-room-${item.room.code}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _openRoom(item),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${item.campusName} · ${item.room.spotName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.body.copyWith(color: c.textPrimary),
                        ),
                        Text(
                          '出发 ${formatRoomDateTime(item.room.startAt)} · '
                          '${roomDistancePaceText(item.room)} · '
                          '${item.source == NearbyRoomSource.ble ? '蓝牙' : 'Wi-Fi'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.caption.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.s1),
                  Icon(
                    CupertinoIcons.chevron_right,
                    size: 20,
                    color: c.textTertiary,
                  ),
                ],
              ),
            ),
          ),
          Container(height: 0.5, color: c.separator),
        ],
        const SizedBox(height: AppSpacing.s3),
        SecondaryButton(
          key: const ValueKey('nearby-refresh'),
          label: '重新搜索',
          onPressed: _search,
        ),
        const SizedBox(height: AppSpacing.s2),
        Text(
          '仅同一 Wi-Fi 或蓝牙 10–50 米内（前台）可见；对方关闭共享或离开房间详情页后可能消失。',
          textAlign: TextAlign.center,
          style: AppText.caption.copyWith(color: c.textSecondary),
        ),
      ],
    );
  }
}
