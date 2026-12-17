import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../../../core/geo/geo_utils.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/liquid_glass_page.dart';
import '../../../core/widgets/primary_button.dart';
import '../../campus/domain/campus.dart';
import '../../location/data/location_service.dart';
import '../data/ble_room_finder.dart';
import '../data/composite_nearby_room_finder.dart';
import '../data/lan_room_finder.dart';
import '../data/mdns_discovery.dart';
import '../data/room_repository.dart';
import '../domain/run_room.dart';
import 'room_detail_page.dart';

/// 输入 6 位房间码加入：先查本机房间，找不到时搜索附近同一 Wi-Fi / 蓝牙房间并申请加入。
class JoinRoomPage extends StatefulWidget {
  const JoinRoomPage({
    super.key,
    required this.repository,
    required this.campuses,
    this.clock,
    this.locationService,
    this.campusId,
    this.nearbyFinder,
  });

  final RoomRepository repository;
  final List<Campus> campuses;
  final DateTime Function()? clock;
  final LocationService? locationService;

  /// 当前校区 ID；提供且仓库支持附近加入时，本机找不到会继续搜索附近房间。
  final String? campusId;

  /// 测试注入附近发现器；正常为 null（并行 UDP / mDNS / BLE）。
  final NearbyRoomFinder? nearbyFinder;

  @override
  State<JoinRoomPage> createState() => _JoinRoomPageState();
}

class _JoinRoomPageState extends State<JoinRoomPage> {
  final TextEditingController _codeController = TextEditingController();
  String? _error;
  bool _submitting = false;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  String _campusNameFor(String campusId) {
    for (final campus in widget.campuses) {
      if (campus.id == campusId) return campus.displayName;
    }
    return campusId;
  }

  Campus? _campusFor(String campusId) {
    for (final campus in widget.campuses) {
      if (campus.id == campusId) return campus;
    }
    return null;
  }

  Coordinate? _spotCoordinateFor(RunRoom room) {
    for (final campus in widget.campuses) {
      if (campus.id != room.campusId) continue;
      for (final spot in campus.spots) {
        if (spot.id == room.spotId) return spot.coordinate;
      }
      return null;
    }
    return null;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final code = RoomCode.normalize(_codeController.text);
    if (!RoomCode.isValid(code)) {
      setState(() => _error = '请输入 6 位数字房间码');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    final RunRoom? room;
    try {
      room = await widget.repository.findByCode(code);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = '查询房间失败，请重试';
      });
      return;
    }
    if (!mounted) return;

    if (room == null) {
      if (widget.campusId != null && widget.repository is RoomNearbyJoinable) {
        await _submitNearby(code);
        return;
      }
      setState(() {
        _submitting = false;
        _error = '没有找到这个房间';
      });
      return;
    }

    final now = (widget.clock ?? DateTime.now)();
    if (room.isExpiredAt(now)) {
      setState(() {
        _submitting = false;
        _error = '房间已过期';
      });
      return;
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

    setState(() => _submitting = false);
    final left = await Navigator.of(context).push<bool>(
      CupertinoPageRoute<bool>(
        builder: (_) => RoomDetailPage(
          room: room!,
          campusName: _campusNameFor(room.campusId),
          campus: _campusFor(room.campusId),
          repository: widget.repository,
          clock: widget.clock,
          remote: false,
          joinedMember: joinedMember,
          spotCoordinate: _spotCoordinateFor(room),
          locationService: widget.locationService,
        ),
      ),
    );
    if (left == true && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  String _nearbyFailureMessage(String? reason) {
    return switch (reason) {
      'full' => '房间已满员，无法加入。',
      'expired' => '房间已过期或加入申请已过期。',
      'rejected' => '房主拒绝了你的加入申请。',
      'not_found' => '房主已解散房间，或已经不在附近了。',
      _ => '没有收到房主确认：请确认与房主在同一 Wi-Fi / 热点或蓝牙范围内后重试。',
    };
  }

  Future<void> _submitNearby(String code) async {
    final repository = widget.repository;
    final campusId = widget.campusId;
    if (repository is! RoomNearbyJoinable || campusId == null) {
      setState(() {
        _submitting = false;
        _error = '没有找到这个房间';
      });
      return;
    }
    final finder =
        widget.nearbyFinder ??
        CompositeNearbyRoomFinder(
          lan: UdpNearbyRoomFinder(clock: widget.clock),
          mdns: MdnsNearbyRoomFinder(clock: widget.clock),
          ble: BleNearbyRoomFinder(campusId: campusId, clock: widget.clock),
        );
    List<LanRoom> rooms;
    try {
      rooms = await finder.find();
    } catch (_) {
      rooms = const <LanRoom>[];
    }
    if (!mounted) return;
    LanRoom? target;
    for (final item in rooms) {
      if (item.room.code == code) {
        target = item;
        break;
      }
    }
    if (target == null) {
      setState(() {
        _submitting = false;
        _error = '没有找到这个房间，附近也没有搜索到该房间码；请确认房间码或改用附近房间 / 扫码加入。';
      });
      return;
    }
    if (target.room.isExpiredAt((widget.clock ?? DateTime.now)())) {
      setState(() {
        _submitting = false;
        _error = '房间已过期';
      });
      return;
    }
    final RoomJoinOutcome outcome;
    try {
      outcome = await (repository as RoomNearbyJoinable).joinNearby(target);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = '申请加入失败：请靠近房主（同一 Wi-Fi 或蓝牙 10–50 米）后重试。';
      });
      return;
    }
    if (!mounted) return;
    final joined = outcome.room;
    if (outcome.pending) {
      final leftPending = await Navigator.of(context).push<bool>(
        CupertinoPageRoute<bool>(
          builder: (_) => RoomDetailPage(
            room: joined ?? target!.room,
            campusName: target!.campusName,
            campus: _campusFor(target.room.campusId),
            repository: repository,
            clock: widget.clock,
            pendingApproval: true,
            hostSummary: outcome.hostSummary.isNotEmpty
                ? outcome.hostSummary
                : target.hostSummary,
            matchNotice: '已提交加入申请，等待房主审批；同意后自动进入房间和聊天室，被拒绝或过期会提示。',
          ),
        ),
      );
      if (!mounted) return;
      setState(() => _submitting = false);
      if (leftPending == true && mounted) Navigator.of(context).pop(true);
      return;
    }
    if (!outcome.ok || joined == null) {
      setState(() {
        _submitting = false;
        _error = _nearbyFailureMessage(outcome.reason);
      });
      return;
    }
    final left = await Navigator.of(context).push<bool>(
      CupertinoPageRoute<bool>(
        builder: (_) => RoomDetailPage(
          room: joined,
          campusName: target!.campusName,
          campus: _campusFor(target.room.campusId),
          repository: repository,
          clock: widget.clock,
          joinedMember: true,
          hostSummary: outcome.hostSummary.isNotEmpty
              ? outcome.hostSummary
              : target.hostSummary,
          matchNotice:
              '已加入附近房间，当前 ${joined.joinedCount} / ${joined.maxMembers} 人。',
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _submitting = false);
    if (left == true && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return LiquidGlassPage(
      title: '输入房间码',
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.s3,
            AppSpacing.page,
            AppSpacing.s3,
          ),
          children: [
            Text(
              '输入 6 位数字房间码：先查找本机房间；找不到时会搜索附近同一 Wi-Fi / 蓝牙房间并申请加入，需房主同意后进入。',
              key: const ValueKey('join-room-hint'),
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: AppSpacing.s2),
            GlassCard(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s2,
                vertical: AppSpacing.s3,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '6 位数字房间码',
                    textAlign: TextAlign.center,
                    style: AppText.caption.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: AppSpacing.s1),
                  CupertinoTextField(
                    key: const ValueKey('room-code-input'),
                    controller: _codeController,
                    autofocus: true,
                    maxLength: RoomCode.length,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    textAlign: TextAlign.center,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(RoomCode.length),
                    ],
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                    onSubmitted: (_) => _submit(),
                    style: AppText.display.copyWith(
                      color: c.textPrimary,
                      letterSpacing: AppSpacing.s1,
                    ),
                    placeholder: '000000',
                    placeholderStyle: AppText.display.copyWith(
                      color: c.textTertiary,
                    ),
                    cursorColor: c.accent,
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.s1,
                    ),
                    decoration: const BoxDecoration(),
                  ),
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.s1),
              Text(
                _error!,
                key: const ValueKey('join-room-error'),
                style: AppText.caption.copyWith(
                  color: c.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.s3),
            PrimaryButton(
              key: const ValueKey('join-room-submit'),
              label: _submitting ? '查找中…' : '查找并申请加入',
              onPressed: _submitting ? null : _submit,
            ),
            const SizedBox(height: AppSpacing.s2),
            Text(
              '本机房间直接进入；附近设备创建的房间会通过同一 Wi-Fi / 蓝牙查找，提交申请后等待房主同意，也可改用「附近房间」或让房主分享二维码扫码加入。',
              key: const ValueKey('join-room-footer-hint'),
              textAlign: TextAlign.center,
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
