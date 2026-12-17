import 'dart:async';

import 'package:flutter/cupertino.dart';

import '../../../core/geo/geo_utils.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/secondary_button.dart';
import '../../campus/domain/campus.dart';
import '../../location/data/location_service.dart';
import '../data/ble_room_announcer.dart';
import '../data/lan_room_announcer.dart';
import '../data/room_arrival_store.dart';
import '../data/room_code_copier.dart';
import '../data/room_invite_sharer.dart';
import '../data/room_repository.dart';
import '../domain/arrival_check.dart';
import '../domain/room_invite.dart';
import '../domain/run_room.dart';
import 'create_room_sheet.dart';
import 'room_qr_page.dart';
import 'room_text.dart';

typedef LanAnnouncerFactory = LanRoomAnnouncer Function(
  RunRoom room,
  String campusName,
);

typedef BleAnnouncerFactory = BleRoomAnnouncer Function(
  RunRoom room,
  String campusName,
);

/// 房间详情（蓝图 §7.5 E）：房间码（display）/ 校区 + 集合点 / 出发时间 /
/// 距离 · 配速 / 人数 / 备注 / 「退出房间」。
///
/// 本地房间可手动开启「共享给附近设备」（局域网 UDP + 蓝牙 BLE 前台共享，
/// 任意一路成功即可）；从「附近房间」打开的远程房间 [remote] 只读展示，
/// 底部为「关闭」。
class RoomDetailPage extends StatefulWidget {
  const RoomDetailPage({
    super.key,
    required this.room,
    required this.campusName,
    this.repository,
    this.clock,
    this.campus,
    this.remote = false,
    this.cloudRemote = false,
    this.joinedMember = false,
    this.matchNotice,
    this.announcerFactory,
    this.bleAnnouncerFactory,
    this.spotCoordinate,
    this.locationService,
    this.arrivalStore,
    this.inviteSharer,
    this.codeCopier,
  }) : assert(remote || repository != null, '本地房间需要 repository'),
       assert(!cloudRemote || remote, 'cloudRemote 需要同时 remote'),
       assert(!joinedMember || repository != null, '匹配成员需要 repository');

  final RunRoom room;
  final String campusName;
  final RoomRepository? repository;
  final DateTime Function()? clock;

  /// 房间所属校区；提供且仓库支持 [RoomEditable] 时，本机房主可编辑房间信息。
  final Campus? campus;

  /// true 表示从附近（局域网 / 蓝牙）或轻云发现的只读房间，不弹退出确认。
  final bool remote;

  /// true 表示从轻云（Cloudflare Workers + D1）查到的跨网络房间。
  final bool cloudRemote;

  /// true 表示本机是通过自动匹配加入这间池房间的成员（只读，退出只释放名额）。
  final bool joinedMember;

  /// 刚匹配成功时的提示文案（如「已加入自习室的匹配池」）。
  final String? matchNotice;

  /// 测试注入假局域网共享器；正常为 null（UDP 广播回应发现请求）。
  final LanAnnouncerFactory? announcerFactory;

  /// 测试注入假蓝牙共享器；正常为 null（BLE 前台广播 + 只读 GATT 特征）。
  final BleAnnouncerFactory? bleAnnouncerFactory;

  /// 集合点 WGS-84 坐标；为 null（如远程房间或测试未提供）时不显示到场确认。
  final Coordinate? spotCoordinate;

  /// 测试注入假定位；正常为 null（geolocator 单次定位）。
  final LocationService? locationService;

  /// 测试注入假到场记录仓库；正常为 null（SharedPreferences）。
  final RoomArrivalStore? arrivalStore;

  /// 测试注入假房间邀请分享器；正常为 null（系统分享面板）。
  final RoomInviteSharer? inviteSharer;

  /// 测试注入假房间码复制器；正常为 null（系统剪贴板）。
  final RoomCodeCopier? codeCopier;

  @override
  State<RoomDetailPage> createState() => _RoomDetailPageState();
}

class _RoomDetailPageState extends State<RoomDetailPage>
    with WidgetsBindingObserver {
  static const Duration _autoRefreshInterval = Duration(seconds: 20);

  late RunRoom _room;
  bool _leaving = false;
  bool _sharing = false;
  bool _shareBusy = false;
  bool _shareFailed = false;
  LanRoomAnnouncer? _lanAnnouncer;
  BleRoomAnnouncer? _bleAnnouncer;
  RoomArrivalStore? _arrivalStore;
  DateTime? _arrivalAt;
  bool _arrivalBusy = false;
  String? _arrivalMessage;
  final GlobalKey _inviteButtonKey = GlobalKey();
  bool _inviteBusy = false;
  bool _inviteFailed = false;
  bool _inviteHintVisible = false;
  bool _copyingCode = false;
  bool _codeCopied = false;
  bool _copyFailed = false;
  bool _refreshBusy = false;
  bool _refreshInFlight = false;
  bool _roomGone = false;
  bool _refreshFailed = false;
  bool _autoRefreshStopped = false;
  bool _appActive = true;
  Timer? _autoRefreshTimer;
  String? _refreshMessage;

  Coordinate? get _spotCoordinate {
    final campus = widget.campus;
    if (campus == null) return widget.spotCoordinate;
    for (final spot in campus.spots) {
      if (spot.id == _room.spotId) return spot.coordinate;
    }
    return null;
  }

  bool get _showArrival =>
      !widget.remote && _spotCoordinate != null && _arrivalStore != null;

  bool get _canEdit =>
      !widget.remote &&
      !widget.joinedMember &&
      widget.campus != null &&
      widget.repository is RoomEditable &&
      !_room.isExpiredAt((widget.clock ?? DateTime.now)());

  bool get _canRefresh =>
      _room.isPool &&
      _room.isCloud &&
      !_roomGone &&
      widget.repository is RoomRefreshable &&
      !_room.isExpiredAt((widget.clock ?? DateTime.now)());

  String _joinedLabel(RunRoom room) =>
      '${room.joinedCount} / ${room.maxMembers} 人'
      '${room.isPool && room.joinedCount >= room.maxMembers ? ' · 已满员' : ''}';

  bool get _matchWindowOpen {
    final until = _room.matchUntil;
    if (until == null) return false;
    return until.isAfter((widget.clock ?? DateTime.now)());
  }

  bool get _autoRefreshActive =>
      _canRefresh && _matchWindowOpen && _appActive && !_autoRefreshStopped;

  void _syncAutoRefresh() {
    if (!_autoRefreshActive) {
      _autoRefreshTimer?.cancel();
      _autoRefreshTimer = null;
      return;
    }
    _autoRefreshTimer ??= Timer.periodic(
      _autoRefreshInterval,
      (_) => _autoRefreshTick(),
    );
  }

  void _autoRefreshTick() {
    if (!mounted) return;
    if (!_autoRefreshActive) {
      _syncAutoRefresh();
      setState(() {});
      return;
    }
    unawaited(_refreshPool(silent: true));
  }

  Future<void> _refreshPool({bool silent = false}) async {
    if (_refreshInFlight || !_canRefresh) return;
    final refresher = widget.repository as RoomRefreshable;
    _refreshInFlight = true;
    if (!silent) {
      setState(() {
        _refreshBusy = true;
        _refreshFailed = false;
        _refreshMessage = null;
      });
    }
    try {
      final fresh = await refresher.refresh(_room);
      if (!mounted) return;
      final unchanged =
          fresh.joinedCount == _room.joinedCount &&
          fresh.maxMembers == _room.maxMembers;
      setState(() {
        _refreshInFlight = false;
        if (!silent) _refreshBusy = false;
        _room = fresh;
        _autoRefreshStopped = false;
        if (!silent) {
          _refreshMessage = unchanged
              ? '已是最新：${_joinedLabel(fresh)}'
              : '已刷新：当前 ${_joinedLabel(fresh)}';
        }
      });
      _syncAutoRefresh();
    } on RoomRefreshException catch (error) {
      if (!mounted) return;
      final stopAuto =
          error.kind == RoomRefreshError.notFound ||
          error.kind == RoomRefreshError.expired ||
          error.kind == RoomRefreshError.disabled ||
          error.kind == RoomRefreshError.rateLimited;
      setState(() {
        _refreshInFlight = false;
        if (!silent) _refreshBusy = false;
        if (stopAuto) _autoRefreshStopped = true;
        if (silent && !stopAuto) return;
        _refreshFailed = true;
        if (error.kind == RoomRefreshError.notFound) _roomGone = true;
        _refreshMessage = switch (error.kind) {
          RoomRefreshError.disabled => '快速匹配暂未开启',
          RoomRefreshError.notFound => '房间已不存在，可能房主已退出或已过期',
          RoomRefreshError.expired => '房间已过期',
          RoomRefreshError.rateLimited =>
            silent ? '自动刷新已暂停，请稍后手动刷新' : '操作太频繁，请稍后再试',
          RoomRefreshError.network => '刷新失败，请检查网络后重试',
          RoomRefreshError.invalidResponse => '刷新失败：服务返回异常',
        };
      });
      _syncAutoRefresh();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _refreshInFlight = false;
        if (!silent) {
          _refreshBusy = false;
          _refreshFailed = true;
          _refreshMessage = '刷新失败，请重试';
        }
      });
      _syncAutoRefresh();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (active == _appActive) return;
    _appActive = active;
    _syncAutoRefresh();
    if (active && _autoRefreshActive) {
      unawaited(_refreshPool(silent: true));
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _room = widget.room;
    if (!widget.remote && _spotCoordinate != null) {
      _arrivalStore =
          widget.arrivalStore ?? SharedPreferencesRoomArrivalStore();
      unawaited(_loadArrival());
    }
    _syncAutoRefresh();
  }

  Future<void> _loadArrival() async {
    try {
      final at = await _arrivalStore?.read(_room.code);
      if (!mounted || at == null) return;
      setState(() => _arrivalAt = at);
    } catch (_) {
      // 读取失败按未到场处理，不影响其它功能。
    }
  }

  Future<void> _confirmArrival() async {
    if (_arrivalBusy || !_showArrival) return;
    final spot = _spotCoordinate;
    final store = _arrivalStore;
    if (spot == null || store == null) return;
    setState(() {
      _arrivalBusy = true;
      _arrivalMessage = null;
    });
    final service = widget.locationService ?? const GeolocatorLocationService();
    try {
      final fix = (await service.getCurrentFix()).normalized();
      final check = evaluateArrival(userWgs84: fix.coordinate, spotWgs84: spot);
      if (!mounted) return;
      if (!check.arrived) {
        setState(() {
          _arrivalBusy = false;
          _arrivalMessage =
              '距离集合点约 ${formatArrivalDistance(check.distanceM)}，'
              '进入 ${arrivalRadiusM.round()} 米内再确认。';
        });
        return;
      }
      final at = (widget.clock ?? DateTime.now)();
      await store.write(_room.code, at);
      if (!mounted) return;
      setState(() {
        _arrivalAt = at;
        _arrivalBusy = false;
        _arrivalMessage = null;
      });
    } on LocationException catch (error) {
      if (!mounted) return;
      final message = switch (error.kind) {
        LocationFailureKind.permissionDenied => '未开启定位权限，无法到场确认。',
        LocationFailureKind.serviceDisabled => '定位服务已关闭，无法到场确认。',
        LocationFailureKind.timeout => '定位超时，请重试。',
        LocationFailureKind.unknown => '定位失败，请重试。',
      };
      setState(() {
        _arrivalBusy = false;
        _arrivalMessage = message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _arrivalBusy = false;
        _arrivalMessage = '到场确认失败，请重试。';
      });
    }
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = null;
    WidgetsBinding.instance.removeObserver(this);
    final lan = _lanAnnouncer;
    _lanAnnouncer = null;
    if (lan != null) _stopSilently(lan.stop());
    final ble = _bleAnnouncer;
    _bleAnnouncer = null;
    if (ble != null) _stopSilently(ble.stop());
    super.dispose();
  }

  void _stopSilently(Future<void> future) {
    unawaited(future.catchError((_) {}));
  }

  Future<bool> _tryStart(Future<void> Function() start) async {
    try {
      await start();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _toggleSharing() async {
    if (_shareBusy || widget.remote) return;
    if (_sharing) {
      setState(() => _shareBusy = true);
      final lan = _lanAnnouncer;
      _lanAnnouncer = null;
      final ble = _bleAnnouncer;
      _bleAnnouncer = null;
      try {
        await lan?.stop();
      } catch (_) {
        // 停止失败也恢复为未共享状态，页面退出时会再次清理。
      }
      try {
        await ble?.stop();
      } catch (_) {
        // 同上。
      }
      if (!mounted) return;
      setState(() {
        _sharing = false;
        _shareBusy = false;
        _shareFailed = false;
      });
      return;
    }

    setState(() {
      _shareBusy = true;
      _shareFailed = false;
    });
    final lanFactory =
        widget.announcerFactory ??
        (RunRoom room, String campusName) =>
            UdpLanRoomAnnouncer(room: room, campusName: campusName);
    final bleFactory =
        widget.bleAnnouncerFactory ??
        (RunRoom room, String campusName) =>
            BluetoothBleRoomAnnouncer(room: room, campusName: campusName);
    final lan = lanFactory(_room, widget.campusName);
    final ble = bleFactory(_room, widget.campusName);
    final lanOkFuture = _tryStart(lan.start);
    final bleOkFuture = _tryStart(ble.start);
    final lanOk = await lanOkFuture;
    final bleOk = await bleOkFuture;
    if (!mounted) {
      try {
        await lan.stop();
      } catch (_) {}
      try {
        await ble.stop();
      } catch (_) {}
      return;
    }
    if (lanOk) {
      _lanAnnouncer = lan;
    } else {
      _stopSilently(lan.stop());
    }
    if (bleOk) {
      _bleAnnouncer = ble;
    } else {
      _stopSilently(ble.stop());
    }
    final sharing = lanOk || bleOk;
    setState(() {
      _sharing = sharing;
      _shareBusy = false;
      _shareFailed = !sharing;
    });
  }

  Future<void> _shareInvite() async {
    if (_inviteBusy) return;
    setState(() {
      _inviteBusy = true;
      _inviteFailed = false;
      _inviteHintVisible = false;
    });
    try {
      final text = buildRoomInviteText(
        room: _room,
        campusName: widget.campusName,
      );
      final box =
          _inviteButtonKey.currentContext?.findRenderObject() as RenderBox?;
      final origin = box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size;
      final sharer = widget.inviteSharer ?? const ShareRoomInviteSharer();
      await sharer.share(
        text: text,
        subject: '校园跑约伴房间 ${_room.code} · ${widget.campusName}',
        sharePositionOrigin: origin,
      );
      if (!mounted) return;
      setState(() => _inviteHintVisible = true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _inviteFailed = true);
    } finally {
      if (mounted) setState(() => _inviteBusy = false);
    }
  }

  Future<void> _copyCode() async {
    if (_copyingCode) return;
    setState(() {
      _copyingCode = true;
      _codeCopied = false;
      _copyFailed = false;
    });
    try {
      final copier = widget.codeCopier ?? const ClipboardRoomCodeCopier();
      await copier.copy(_room.code);
      if (!mounted) return;
      setState(() => _codeCopied = true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _copyFailed = true);
    } finally {
      if (mounted) setState(() => _copyingCode = false);
    }
  }

  Future<void> _editRoom() async {
    final campus = widget.campus;
    final repository = widget.repository;
    if (campus == null || repository is! RoomEditable) return;
    final editable = repository as RoomEditable;
    final previous = _room;
    final updated = await showEditRoomSheet(
      context,
      campus: campus,
      room: previous,
      editable: editable,
      clock: widget.clock,
    );
    if (updated == null || !mounted) return;
    setState(() => _room = updated);
    _syncAutoRefresh();
    final spotChanged = updated.spotId != previous.spotId;
    if (spotChanged) {
      try {
        await _arrivalStore?.clear(updated.code);
      } catch (_) {
        // 集合点变更后到场记录清理失败不阻塞编辑。
      }
      if (!mounted) return;
      setState(() {
        _arrivalAt = null;
        _arrivalMessage = null;
      });
    }
    if (spotChanged &&
        _arrivalStore == null &&
        !widget.remote &&
        _spotCoordinate != null) {
      _arrivalStore =
          widget.arrivalStore ?? SharedPreferencesRoomArrivalStore();
      unawaited(_loadArrival());
    }
  }

  Future<void> _showLeaveFailure(
    String message, {
    String title = '退出失败',
  }) async {
    await showCupertinoDialog<void>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLeave() async {
    if (_leaving) return;
    final cloud = _room.isCloud;
    final member = widget.joinedMember;
    final poolOwner = !member && cloud && _room.isPool;
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: Text(
          member
              ? '退出匹配？'
              : poolOwner
              ? '解散匹配池？'
              : cloud
              ? '退出这个轻云房间？'
              : '退出这个房间？',
        ),
        content: Text(
          member
              ? '退出后会把你的名额放回匹配池，其他人可以继续加入；房间仍会保留。'
              : poolOwner
              ? '解散后会从云端删除这个匹配池，已经匹配进来的成员也会被移出。'
              : cloud
              ? '退出后将从云端删除这个房间，其他设备无法再用房间码加入。'
              : '退出后本机将删除这条房间记录，房间码随之失效。',
        ),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            key: const ValueKey('confirm-leave-room'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              member
                  ? '退出匹配'
                  : poolOwner
                  ? '解散'
                  : '退出',
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _leaving = true);
    try {
      await widget.repository!.leave(_room.id);
      try {
        await _arrivalStore?.clear(_room.code);
      } catch (_) {
        // 房间已删除，到场记录清理失败不阻塞退出。
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on RoomRateLimitedException {
      if (!mounted) return;
      setState(() => _leaving = false);
      await _showLeaveFailure('操作太频繁，请稍后再试。');
    } catch (_) {
      if (!mounted) return;
      setState(() => _leaving = false);
      await _showLeaveFailure(
        widget.joinedMember
            ? '没有退出匹配，请检查网络后再试一次。'
            : poolOwner
            ? '没有解散匹配池，请检查网络后再试一次。'
            : cloud
            ? '没有删除云端房间，请检查网络后再试一次。'
            : '没有删除本机记录，请再试一次。',
        title: poolOwner ? '解散失败' : '退出失败',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final room = _room;
    final now = (widget.clock ?? DateTime.now)();
    final expired = room.isExpiredAt(now);

    return CupertinoPageScaffold(
      backgroundColor: c.bg,
      navigationBar: CupertinoNavigationBar(
        middle: const Text('房间详情'),
        backgroundColor: c.bg,
        border: Border(bottom: BorderSide(color: c.separator, width: 0.5)),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.page,
                  AppSpacing.s3,
                  AppSpacing.page,
                  AppSpacing.s3,
                ),
                children: [
                  Column(
                    children: [
                      Text(
                        '房间码',
                        style: AppText.caption.copyWith(color: c.textSecondary),
                      ),
                      const SizedBox(height: AppSpacing.s1),
                      Text(
                        room.code,
                        key: const ValueKey('room-code'),
                        style: AppText.display.copyWith(color: c.textPrimary),
                      ),
                      const SizedBox(height: AppSpacing.s1),
                      Text(
                        expired
                            ? '已过期'
                            : '有效至 ${formatRoomDateTime(room.expiresAt)}',
                        key: const ValueKey('room-expiry-text'),
                        style: AppText.caption.copyWith(color: c.textSecondary),
                      ),
                    ],
                  ),
                  if (widget.matchNotice != null) ...[
                    const SizedBox(height: AppSpacing.s2),
                    Text(
                      widget.matchNotice!,
                      key: const ValueKey('match-notice'),
                      textAlign: TextAlign.center,
                      style: AppText.body.copyWith(color: c.textPrimary),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.s3),
                  _InfoRow(label: '校区', value: widget.campusName),
                  const SizedBox(height: AppSpacing.s2),
                  _InfoRow(label: '集合点', value: room.spotName),
                  const SizedBox(height: AppSpacing.s2),
                  _InfoRow(label: '出发时间', value: formatRoomStartLabel(room)),
                  const SizedBox(height: AppSpacing.s2),
                  if (room.isPool) ...[
                    _InfoRow(
                      label: '距离范围',
                      value: formatRoomDistanceRange(
                        room.matchDistanceMinKm,
                        room.matchDistanceMaxKm,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s2),
                    _InfoRow(
                      label: '配速范围',
                      value: formatRoomPaceRange(
                        room.matchPaceMinS,
                        room.matchPaceMaxS,
                      ),
                    ),
                  ] else
                    _InfoRow(
                      label: '距离 · 配速',
                      value: roomDistancePaceText(room),
                    ),
                  const SizedBox(height: AppSpacing.s2),
                  _InfoRow(
                    label: '人数',
                    value: _joinedLabel(room),
                    valueKey: const ValueKey('room-joined-count'),
                  ),
                  if (_canRefresh) ...[
                    const SizedBox(height: AppSpacing.s2),
                    SecondaryButton(
                      key: const ValueKey('refresh-pool-button'),
                      label: _refreshBusy ? '刷新中…' : '刷新匹配进度',
                      onPressed: _refreshBusy ? null : _refreshPool,
                    ),
                    if (_autoRefreshActive) ...[
                      const SizedBox(height: AppSpacing.s1),
                      Text(
                        '等待新成员时每 20 秒自动刷新',
                        key: const ValueKey('refresh-pool-auto-hint'),
                        textAlign: TextAlign.center,
                        style: AppText.caption.copyWith(color: c.textSecondary),
                      ),
                    ] else if (!_matchWindowOpen) ...[
                      const SizedBox(height: AppSpacing.s1),
                      Text(
                        '匹配时间窗已结束，不再自动刷新',
                        key: const ValueKey('refresh-pool-closed-hint'),
                        textAlign: TextAlign.center,
                        style: AppText.caption.copyWith(color: c.textSecondary),
                      ),
                    ],
                  ],
                  if (_refreshMessage != null) ...[
                    const SizedBox(height: AppSpacing.s1),
                    Text(
                      _refreshMessage!,
                      key: const ValueKey('refresh-pool-message'),
                      textAlign: TextAlign.center,
                      style: AppText.caption.copyWith(
                        color: _refreshFailed ? c.textPrimary : c.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.s2),
                  _InfoRow(label: '备注', value: room.note ?? '无'),
                  const SizedBox(height: AppSpacing.s3),
                  if (_showArrival) ...[
                    Text(
                      '到场确认',
                      textAlign: TextAlign.center,
                      style: AppText.caption.copyWith(color: c.textSecondary),
                    ),
                    const SizedBox(height: AppSpacing.s1),
                    if (_arrivalAt != null) ...[
                      Text(
                        '已到场 · ${formatRoomDateTime(_arrivalAt!)}',
                        key: const ValueKey('arrival-status'),
                        textAlign: TextAlign.center,
                        style: AppText.body.copyWith(color: c.textPrimary),
                      ),
                      const SizedBox(height: AppSpacing.s1),
                    ],
                    if (_arrivalMessage != null) ...[
                      Text(
                        _arrivalMessage!,
                        key: const ValueKey('arrival-message'),
                        textAlign: TextAlign.center,
                        style: AppText.caption.copyWith(color: c.textPrimary),
                      ),
                      const SizedBox(height: AppSpacing.s1),
                    ],
                    SecondaryButton(
                      key: const ValueKey('arrival-confirm-button'),
                      label: _arrivalBusy
                          ? '定位中…'
                          : _arrivalAt != null
                          ? '重新确认到场'
                          : '到场确认',
                      onPressed: _arrivalBusy ? null : _confirmArrival,
                    ),
                    const SizedBox(height: AppSpacing.s1),
                    Text(
                      '只在本机记录：需在集合点 ${arrivalRadiusM.round()} 米内定位成功。',
                      textAlign: TextAlign.center,
                      style: AppText.caption.copyWith(color: c.textSecondary),
                    ),
                    const SizedBox(height: AppSpacing.s3),
                  ],
                  if (!widget.remote && !widget.joinedMember) ...[
                    Text(
                      room.isPool
                          ? '匹配池房间保存在云端；其他人在同一校区选择兼容范围点「快速匹配」会自动进入这间房，退出房间会从云端删除。'
                          : room.isCloud
                          ? '轻云房间保存在云端；其他设备输入房间码即可跨网络加入，退出房间会从云端删除。'
                          : '房间只保存在本机；开启下方共享后，同一 Wi-Fi 或蓝牙附近的「附近房间」可以发现。',
                      key: const ValueKey('room-storage-note'),
                      textAlign: TextAlign.center,
                      style: AppText.caption.copyWith(color: c.textSecondary),
                    ),
                    const SizedBox(height: AppSpacing.s2),
                    SizedBox(
                      key: _inviteButtonKey,
                      child: SecondaryButton(
                        key: const ValueKey('share-room-text'),
                        label: _inviteBusy ? '处理中…' : '分享房间信息',
                        onPressed: _inviteBusy ? null : _shareInvite,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s1),
                    if (_inviteFailed || _inviteHintVisible) ...[
                      Text(
                        _inviteFailed ? '分享失败，请重试。' : '已生成房间邀请文字，可通过系统分享发送。',
                        key: ValueKey(
                          _inviteFailed
                              ? 'room-invite-error'
                              : 'room-invite-hint',
                        ),
                        textAlign: TextAlign.center,
                        style: AppText.caption.copyWith(
                          color: _inviteFailed
                              ? c.textPrimary
                              : c.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.s1),
                    ],
                    SecondaryButton(
                      key: const ValueKey('show-room-qr'),
                      label: '显示房间二维码',
                      onPressed: () => Navigator.of(context).push(
                        CupertinoPageRoute<void>(
                          builder: (_) => RoomQrPage(
                            room: _room,
                            campusName: widget.campusName,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s1),
                    if (_sharing) ...[
                      Text(
                        '正在共享给附近设备：仅前台可见，退出页面自动停止。',
                        key: const ValueKey('lan-share-status'),
                        textAlign: TextAlign.center,
                        style: AppText.caption.copyWith(color: c.textSecondary),
                      ),
                      const SizedBox(height: AppSpacing.s1),
                    ],
                    if (_shareFailed) ...[
                      Text(
                        '共享失败：请确认已连接 Wi-Fi、开启蓝牙，并允许附近设备权限。',
                        key: const ValueKey('lan-share-error'),
                        textAlign: TextAlign.center,
                        style: AppText.caption.copyWith(color: c.textPrimary),
                      ),
                      const SizedBox(height: AppSpacing.s1),
                    ],
                    SecondaryButton(
                      key: const ValueKey('toggle-lan-share'),
                      label: _sharing
                          ? '停止共享给附近设备'
                          : _shareBusy
                          ? '处理中…'
                          : '共享给附近设备',
                      onPressed: _shareBusy ? null : _toggleSharing,
                    ),
                    const SizedBox(height: AppSpacing.s1),
                    SecondaryButton(
                      key: const ValueKey('copy-room-code'),
                      label: _copyingCode ? '处理中…' : '复制房间码',
                      onPressed: _copyingCode ? null : _copyCode,
                    ),
                    if (_copyFailed || _codeCopied) ...[
                      const SizedBox(height: AppSpacing.s1),
                      Text(
                        _copyFailed ? '复制失败，请重试。' : '已复制房间码。',
                        key: ValueKey(
                          _copyFailed ? 'copy-room-error' : 'copy-room-hint',
                        ),
                        textAlign: TextAlign.center,
                        style: AppText.caption.copyWith(
                          color: _copyFailed ? c.textPrimary : c.textSecondary,
                        ),
                      ),
                    ],
                    if (_canEdit) ...[
                      const SizedBox(height: AppSpacing.s1),
                      SecondaryButton(
                        key: const ValueKey('edit-room-button'),
                        label: '编辑房间信息',
                        onPressed: _editRoom,
                      ),
                    ],
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                AppSpacing.s1,
                AppSpacing.page,
                AppSpacing.s2,
              ),
              child: widget.joinedMember
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _room.isPool && _room.matchUntil != null
                              ? '已匹配进房：出发时间窗 ${formatRoomStartLabel(_room)}；退出只释放名额，不会删除房间。'
                              : '已匹配进房：退出只释放名额，不会删除房间。',
                          key: const ValueKey('match-member-note'),
                          textAlign: TextAlign.center,
                          style: AppText.caption.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.s1),
                        SecondaryButton(
                          key: const ValueKey('leave-room-button'),
                          label: _leaving ? '退出中…' : '退出匹配',
                          onPressed: _leaving ? null : _confirmLeave,
                        ),
                      ],
                    )
                  : widget.remote
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          widget.cloudRemote
                              ? '来自轻云房间：房间保存在云端，关闭不会删除房间；房主退出或到期后房间会消失。'
                              : '来自附近设备（局域网 / 蓝牙）：房间只保存在对方设备上，对方关闭共享或离开后可能消失。',
                          key: ValueKey(
                            widget.cloudRemote
                                ? 'cloud-remote-note'
                                : 'lan-remote-note',
                          ),
                          textAlign: TextAlign.center,
                          style: AppText.caption.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.s1),
                        SecondaryButton(
                          key: const ValueKey('close-nearby-room'),
                          label: '关闭',
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    )
                  : SecondaryButton(
                      key: const ValueKey('leave-room-button'),
                      label: _leaving
                          ? (_room.isPool ? '处理中…' : '退出中…')
                          : (_room.isPool ? '解散匹配池' : '退出房间'),
                      onPressed: _leaving ? null : _confirmLeave,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value, this.valueKey});

  final String label;
  final String value;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppText.caption.copyWith(color: c.textSecondary)),
        Text(
          value,
          key: valueKey,
          style: AppText.body.copyWith(color: c.textPrimary),
        ),
      ],
    );
  }
}
