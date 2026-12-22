import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../../../core/geo/geo_utils.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/glass_dialogs.dart';
import '../../../core/widgets/ios_form_card.dart';
import '../../../core/widgets/ios_list.dart';
import '../../../core/widgets/liquid_glass_page.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/secondary_button.dart';
import '../../campus/domain/campus.dart';
import '../../location/data/location_service.dart';
import '../../profile/data/profile_store.dart';
import '../../profile/domain/user_profile.dart';
import '../data/ble_room_announcer.dart';
import '../data/lan_room_finder.dart';
import '../data/lan_room_announcer.dart';
import '../data/mdns_discovery.dart';
import '../data/local_room_host.dart';
import '../data/room_arrival_store.dart';
import '../data/room_chat_service.dart';
import '../data/room_code_copier.dart';
import '../data/room_invite_sharer.dart';
import '../data/room_repository.dart';
import '../data/world_channel_service.dart';
import '../domain/arrival_check.dart';
import '../domain/lan_room_protocol.dart';
import '../domain/room_invite.dart';
import '../domain/run_room.dart';
import 'create_room_sheet.dart';
import 'room_chat_controller.dart';
import 'room_chat_page.dart';
import 'room_qr_page.dart';
import 'room_text.dart';
import 'world_channel_scope.dart';

typedef LanAnnouncerFactory = LanRoomAnnouncer Function(
  LocalRoomHostSession session,
);

typedef BleAnnouncerFactory = BleRoomAnnouncer Function(
  LocalRoomHostSession session,
);

/// 房间详情（蓝图 §7.5 E）：房间码（display）/ 校区 + 集合点 / 出发时间 /
/// 距离 · 配速 / 人数 / 备注 / 「退出房间」。
///
/// - 本机房主：进入页面自动通过局域网 UDP + 蓝牙 BLE 广播，附近的人可以一键加入，
///   成员加入 / 退出 / 租约过期时人数实时更新；也可手动停止共享；
/// - 附近加入的房间 [joinedMember]：显示最新人数与「退出」语义（只释放名额）；
/// - 扫码打开的远程房间 [remote]：只读展示，底部为「关闭」。
class RoomDetailPage extends StatefulWidget {
  const RoomDetailPage({
    super.key,
    required this.room,
    required this.campusName,
    this.repository,
    this.clock,
    this.campus,
    this.remote = false,
    this.joinedMember = false,
    this.matchNotice,
    this.announcerFactory,
    this.bleAnnouncerFactory,
    this.spotCoordinate,
    this.locationService,
    this.arrivalStore,
    this.inviteSharer,
    this.codeCopier,
    this.pendingApproval = false,
    this.hostSummary = const <String, String>{},
    this.chatChannelFactory,
    this.pendingPollInterval = const Duration(milliseconds: 1500),
    this.worldChannel,
  }) : assert(remote || repository != null, '本地房间需要 repository'),
       assert(!joinedMember || repository != null, '成员房间需要 repository');

  final RunRoom room;
  final String campusName;
  final RoomRepository? repository;
  final DateTime Function()? clock;

  /// 房间所属校区；提供且仓库支持 [RoomEditable] 时，本机房主可编辑房间信息。
  final Campus? campus;

  /// true 表示只读远程房间（扫码快照），不弹退出确认。
  final bool remote;

  /// true 表示本机以成员身份加入了这间附近房间（只读，退出只释放名额）。
  final bool joinedMember;

  /// 刚匹配 / 加入成功时的提示文案。
  final String? matchNotice;

  /// 测试注入假局域网共享器；正常为 null（UDP 广播回应发现与加入请求）。
  final LanAnnouncerFactory? announcerFactory;

  /// 测试注入假蓝牙共享器；正常为 null（BLE 前台广播 + 动态 offer / join 特征）。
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

  /// true 表示已提交加入申请、正在等待房主审批。
  final bool pendingApproval;

  /// 房主授权展示的资料摘要（申请 / 待审批 / 房间详情展示）。
  final Map<String, String> hostSummary;

  /// 测试注入聊天通道工厂；正常为 null（局域网 UDP / 蓝牙 BLE 直连）。
  final RoomChatChannel Function(JoinedRoomSession session)? chatChannelFactory;

  /// 测试可缩短待审批轮询间隔。
  final Duration pendingPollInterval;

  /// 测试 / 页面注入世界频道服务；正常从 [WorldChannelScope] 获取。
  final WorldChannelService? worldChannel;

  @override
  State<RoomDetailPage> createState() => _RoomDetailPageState();
}

class _RoomDetailPageState extends State<RoomDetailPage> {
  static const Duration _heartbeatInterval = Duration(seconds: 15);

  late RunRoom _room;
  late final ValueNotifier<RunRoom> _roomNotifier;
  bool _leaving = false;
  bool _sharing = false;
  bool _shareBusy = false;
  bool _shareFailed = false;
  LocalRoomHostSession? _session;
  LanRoomAnnouncer? _lanAnnouncer;
  BleRoomAnnouncer? _bleAnnouncer;
  Timer? _heartbeatTimer;
  bool _heartbeatInFlight = false;
  RoomArrivalStore? _arrivalStore;
  DateTime? _arrivalAt;
  bool _arrivalBusy = false;
  String? _arrivalMessage;
  final GlobalKey _inviteButtonKey = GlobalKey();
  bool _inviteBusy = false;
  bool _inviteFailed = false;
  bool _inviteHintVisible = false;
  bool _worldPublishing = false;
  String? _worldHint;
  bool _worldHintError = false;
  WorldChannelService? _hostWorld;
  bool _copyingCode = false;
  bool _codeCopied = false;
  bool _copyFailed = false;
  late bool _joinedMember;
  late bool _pending;
  late Map<String, String> _hostSummary;
  String? _localIpv4;
  String? _noticeOverride;
  Timer? _pendingPollTimer;
  bool _pendingPollInFlight = false;
  final RoomChatController _chatController = RoomChatController();
  final ValueNotifier<int> _applicantsRevision = ValueNotifier<int>(0);
  String _selfName = '我';

  bool get _isHostRoom => !widget.remote && !_joinedMember && !_pending;

  WorldChannelService? get _worldChannel =>
      widget.worldChannel ?? WorldChannelScope.maybeOf(context);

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
      _isHostRoom &&
      widget.campus != null &&
      widget.repository is RoomEditable &&
      !_room.isExpiredAt((widget.clock ?? DateTime.now)());

  String _joinedLabel(RunRoom room) =>
      '${room.joinedCount} / ${room.maxMembers} 人'
      '${room.isPool && room.joinedCount >= room.maxMembers ? ' · 已满员' : ''}';

  @override
  void initState() {
    super.initState();
    _room = widget.room;
    _roomNotifier = ValueNotifier<RunRoom>(_room);
    _joinedMember = widget.joinedMember;
    _pending = widget.pendingApproval && !widget.joinedMember;
    _hostSummary = Map<String, String>.of(widget.hostSummary);
    if (_isHostRoom) {
      unawaited(() async {
        try {
          final ip = await localLanIpv4();
          if (mounted && ip != null) {
            _localIpv4 = ip;
            final session = _session;
            if (_sharing && session != null) {
              final world = _hostWorld ?? _worldChannel;
              if (world != null) {
                _hostWorld = world;
                world.attachHost(
                  session,
                  campusName: widget.campusName,
                  hostAddress: ip,
                  hostPort: lanDiscoveryPort,
                );
              }
            }
          }
        } catch (_) {}
      }());
    }
    if (!widget.remote && _spotCoordinate != null) {
      _arrivalStore =
          widget.arrivalStore ?? SharedPreferencesRoomArrivalStore();
      unawaited(_loadArrival());
    }
    if (_isHostRoom && !_room.isExpiredAt((widget.clock ?? DateTime.now)())) {
      unawaited(_startSharing());
    }
    if (_pending) {
      _pendingPollTimer ??= Timer.periodic(
        widget.pendingPollInterval,
        (_) => _pendingPollTick(),
      );
    }
    if (_joinedMember) {
      _startHeartbeat();
      unawaited(_startMemberChat());
    }
  }

  void _startHeartbeat() {
    _heartbeatTimer ??= Timer.periodic(
      _heartbeatInterval,
      (_) => _heartbeatTick(),
    );
  }

  void _pendingPollTick() {
    if (!mounted || !_pending || _pendingPollInFlight) return;
    final repository = widget.repository;
    if (repository is! RoomJoinApprovalAware) return;
    _pendingPollInFlight = true;
    unawaited(() async {
      try {
        final result = await (repository as RoomJoinApprovalAware)
            .pollPendingJoin(_room);
        if (!mounted || !_pending) return;
        switch (result.status) {
          case 'approved':
            final joined = result.room ?? _room;
            _pendingPollTimer?.cancel();
            _pendingPollTimer = null;
            setState(() {
              _pending = false;
              _joinedMember = true;
              _applyRoom(joined);
              if (result.hostSummary.isNotEmpty) {
                _hostSummary = Map<String, String>.of(result.hostSummary);
              }
              _noticeOverride =
                  '房主已同意，已加入房间，当前 ${joined.joinedCount} / ${joined.maxMembers} 人。';
            });
            _startHeartbeat();
            unawaited(_startMemberChat());
          case 'rejected':
            await _finishPending('房主拒绝了你的加入申请', '未能加入房间');
          case 'expired':
            await _finishPending('加入申请已过期：房主没有在有效期内处理', '申请已过期');
          default:
            return;
        }
      } catch (_) {
        // 轮询失败静默处理，下次再试。
      } finally {
        _pendingPollInFlight = false;
      }
    }());
  }

  Future<void> _finishPending(String message, String title) async {
    _pendingPollTimer?.cancel();
    _pendingPollTimer = null;
    if (!mounted) return;
    setState(() => _pending = false);
    await showGlassAlert(
      context,
      title: title,
      message: message,
      actionLabel: '知道了',
    );
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _cancelPending() async {
    final repository = widget.repository;
    if (repository == null) return;
    _pendingPollTimer?.cancel();
    _pendingPollTimer = null;
    try {
      await repository.leave(_room.id);
    } catch (_) {
      // 取消失败也允许关闭页面（房主租约到期后自动清理）。
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  String get _resolvedSelfName {
    if (!_isHostRoom) return _selfName;
    if (_hostSummary.isEmpty) return '我';
    return UserProfile.displayNameOf(_hostSummary);
  }

  String get _resolvedHostName {
    if (_isHostRoom) return _resolvedSelfName;
    if (_hostSummary.isEmpty) return '房主';
    return UserProfile.displayNameOf(_hostSummary);
  }

  Future<void> _startMemberChat() async {
    if (_chatController.connected || _chatController.starting) return;
    final repository = widget.repository;
    if (repository is! RoomJoinedSessionAware) return;
    _chatController.setStarting(true);
    try {
      final session = await (repository as RoomJoinedSessionAware)
          .joinedSessionFor(_room.id);
      if (session == null || !mounted) return;
      final senderName = UserProfile.displayNameOf(session.profileSummary);
      _selfName = senderName;
      _chatController.setSelfName(senderName);
      final factory = widget.chatChannelFactory;
      final RoomChatChannel? channel;
      if (factory != null) {
        channel = factory(session);
      } else {
        channel = _buildMemberChannel(session);
      }
      if (channel == null) {
        if (mounted) {
          _chatController.setHint('未能建立本地聊天通道：请保持同一 Wi-Fi 或蓝牙在附近。');
        }
        return;
      }
      _attachChat(channel);
      try {
        await channel.start();
        if (identical(_chatController.channel, channel)) {
          _chatController.setHint(null);
        }
      } catch (_) {
        if (identical(_chatController.channel, channel)) _detachChat();
        if (mounted) {
          _chatController.setHint('聊天通道启动失败，请确认已连接同一 Wi-Fi 或蓝牙在附近。');
        }
      }
    } finally {
      _chatController.setStarting(false);
    }
  }

  void _retryMemberChat() {
    if (_chatController.starting) return;
    _chatController.setHint(null);
    unawaited(_startMemberChat());
  }

  RoomChatChannel? _buildMemberChannel(JoinedRoomSession session) {
    final target = session.target;
    final senderName = UserProfile.displayNameOf(session.profileSummary);
    final address = target.hostAddress;
    final port = target.hostPort;
    final bleId = target.blePeripheralId;
    RoomChatChannel? lan;
    RoomChatChannel? ble;
    if (address != null && port != null) {
      lan = LanRoomChatService(
        code: session.code,
        token: session.token,
        hostAddress: address,
        hostPort: port,
        senderName: senderName,
        clock: widget.clock,
      );
    }
    if (bleId != null) {
      ble = BleRoomChatService(
        code: session.code,
        token: session.token,
        peripheralId: bleId,
        senderName: senderName,
        profile: session.profileSummary,
        clock: widget.clock,
      );
    }
    return target.source == NearbyRoomSource.ble ? (ble ?? lan) : (lan ?? ble);
  }

  void _attachChat(RoomChatChannel channel) {
    _chatController.attach(channel);
  }

  void _detachChat() {
    _chatController.detach();
  }

  Future<void> _openChat() async {
    if (_chatController.channel == null) return;
    _chatController.setViewing(true);
    await Navigator.of(context).push<void>(
      CupertinoPageRoute<void>(
        builder: (_) => RoomChatPage(
          roomListenable: _roomNotifier,
          campusName: widget.campusName,
          controller: _chatController,
          isHost: _isHostRoom,
          hostName: _resolvedHostName,
          selfName: _resolvedSelfName,
          clock: widget.clock,
          disconnectedHint: _isHostRoom
              ? '开启「共享给附近设备」后即可与已加入成员聊天。'
              : '正在连接本地聊天通道（局域网 UDP / 蓝牙 BLE）…',
          onRetry: _joinedMember ? _retryMemberChat : null,
        ),
      ),
    );
    if (mounted) _chatController.setViewing(false);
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
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _pendingPollTimer?.cancel();
    _pendingPollTimer = null;
    _chatController.dispose();
    _roomNotifier.dispose();
    _applicantsRevision.dispose();
    final lan = _lanAnnouncer;
    _lanAnnouncer = null;
    if (lan != null) _stopSilently(lan.stop());
    final ble = _bleAnnouncer;
    _bleAnnouncer = null;
    if (ble != null) _stopSilently(ble.stop());
    final hostSession = _session;
    if (hostSession != null) {
      _hostWorld?.detachHost(_room.code, session: hostSession);
      _hostWorld = null;
    }
    _session?.dispose();
    _session = null;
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

  void _applyRoom(RunRoom room) {
    _room = room;
    _roomNotifier.value = room;
  }

  void _onHostRoomChanged(RunRoom updated) {
    if (!mounted) return;
    setState(() => _applyRoom(updated));
    final repository = widget.repository;
    if (repository is RoomMemberCountSync) {
      final sync = repository as RoomMemberCountSync;
      unawaited(
        sync
            .updateJoinedCount(updated.id, updated.joinedCount)
            .catchError((_) {}),
      );
    }
  }

  Future<void> _startSharing() async {
    if (_sharing || _shareBusy || !_isHostRoom) return;
    setState(() {
      _shareBusy = true;
      _shareFailed = false;
    });
    final hostSummary = _hostSummary;
    final session = LocalRoomHostSession(
      room: _room,
      campusName: widget.campusName,
      clock: widget.clock,
      requireApproval: true,
      hostSummary: hostSummary,
      onRoomChanged: _onHostRoomChanged,
      onApplicantsChanged: () {
        if (mounted) _applicantsRevision.value++;
      },
    );
    _session = session;
    if (hostSummary.isEmpty) {
      // 异步读本机资料摘要，不阻塞共享启动；读取完成后下一次 offer 生效。
      unawaited(() async {
        try {
          final loaded = await const ProfileStore().visibleSummary();
          if (!mounted || loaded.isEmpty || _session != session) return;
          session.updateHostSummary(loaded);
          setState(() => _hostSummary = loaded);
        } catch (_) {}
      }());
    }
    final lanFactory =
        widget.announcerFactory ??
        (LocalRoomHostSession s) => UdpLanRoomAnnouncer(session: s);
    final bleFactory =
        widget.bleAnnouncerFactory ??
        (LocalRoomHostSession s) => BluetoothBleRoomAnnouncer(session: s);
    final lan = lanFactory(session);
    final ble = bleFactory(session);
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
      session.dispose();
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
    if (!sharing) {
      session.dispose();
      if (_session == session) _session = null;
    } else {
      if (lanOk || bleOk) {
        final world = _worldChannel;
        if (world != null) {
          _hostWorld = world;
          world.attachHost(
            session,
            campusName: widget.campusName,
            hostAddress: _localIpv4,
            hostPort: _localIpv4 == null ? null : lanDiscoveryPort,
          );
        }
      }
      final lanChannel = lanOk && lan is UdpLanRoomAnnouncer ? lan : null;
      final bleChannel = bleOk && ble is BluetoothBleRoomAnnouncer ? ble : null;
      final chat = HostRoomChatChannel(
        session: session,
        lanAnnouncer: lanChannel,
        bleAnnouncer: bleChannel,
      )..setActive(lan: lanChannel != null, ble: bleChannel != null);
      _attachChat(chat);
    }
    setState(() {
      _sharing = sharing;
      _shareBusy = false;
      _shareFailed = !sharing;
    });
  }

  Future<void> _stopSharing() async {
    if (_shareBusy || !_sharing) return;
    setState(() => _shareBusy = true);
    _detachChat();
    final lan = _lanAnnouncer;
    _lanAnnouncer = null;
    final ble = _bleAnnouncer;
    _bleAnnouncer = null;
    final session = _session;
    _session = null;
    if (session != null) {
      _hostWorld?.detachHost(_room.code, session: session);
      _hostWorld = null;
    }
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
    session?.dispose();
    if (!mounted) return;
    setState(() {
      _sharing = false;
      _shareBusy = false;
      _shareFailed = false;
    });
  }

  Future<void> _toggleSharing() async {
    if (_shareBusy || widget.remote || _joinedMember || _pending) return;
    if (_sharing) {
      await _stopSharing();
      return;
    }
    await _startSharing();
  }

  void _heartbeatTick() {
    if (!mounted || !_joinedMember || _heartbeatInFlight) return;
    final repository = widget.repository;
    if (repository is! RoomMemberCountSync) return;
    final sync = repository as RoomMemberCountSync;
    _heartbeatInFlight = true;
    unawaited(() async {
      try {
        final fresh = await sync.heartbeatMembership(_room);
        if (!mounted || fresh == null) return;
        if (fresh.joinedCount != _room.joinedCount) {
          setState(() => _applyRoom(fresh));
        }
      } catch (_) {
        // 心跳失败静默处理，下次再续期。
      } finally {
        _heartbeatInFlight = false;
      }
    }());
  }

  Future<void> _publishWorldRoom() async {
    if (_worldPublishing) return;
    final world = _worldChannel;
    final session = _session;
    if (world == null) {
      setState(() {
        _worldHintError = true;
        _worldHint = '世界频道未启动，请确认已连接 Wi-Fi 或热点。';
      });
      return;
    }
    if (!_sharing || session == null) {
      setState(() {
        _worldHintError = true;
        _worldHint = '请先开启「共享给附近设备」，再发到世界频道。';
      });
      return;
    }
    setState(() {
      _worldPublishing = true;
      _worldHint = null;
    });
    final result = world.publishRoom(
      room: _room,
      campusName: widget.campusName,
      hostName: _resolvedHostName,
      hostSummary: _hostSummary,
      hostAddress: _localIpv4,
      hostPort: _localIpv4 == null ? null : lanDiscoveryPort,
      joinedCount: session.room.joinedCount,
    );
    if (!mounted) return;
    if (result.ok) HapticFeedback.selectionClick();
    setState(() {
      _worldPublishing = false;
      _worldHintError = !result.ok;
      _worldHint = result.ok
          ? '已发到世界频道：附近的人点房间卡片即可申请加入，需你同意。'
          : (result.hint ?? '发布失败，请重试。');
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

  void _openRoomQr() {
    final ip = _localIpv4;
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => RoomQrPage(
          room: _room,
          campusName: widget.campusName,
          hostSummary: _hostSummary.isEmpty ? null : _hostSummary,
          hostAddress: ip,
          hostPort: ip == null ? null : lanDiscoveryPort,
        ),
      ),
    );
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
    setState(() => _applyRoom(updated));
    _session?.updateRoom(updated);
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
    await showGlassAlert(
      context,
      title: title,
      message: message,
      actionLabel: '知道了',
    );
  }

  Future<void> _confirmLeave() async {
    if (_leaving) return;
    final member = _joinedMember;
    final poolOwner = !member && _room.isPool;
    final confirmed = await showGlassConfirm(
      context,
      title: member
          ? (_room.isPool ? '退出匹配？' : '退出房间？')
          : poolOwner
          ? '解散匹配池？'
          : '退出这个房间？',
      message: member
          ? '退出后会把你的名额放回房间，其他人可以继续加入；房间仍会保留。'
          : poolOwner
          ? '解散后会删除这个本机匹配池记录，附近设备无法再加入；已经匹配进来的成员也会被移出。'
          : '退出后本机将删除这条房间记录，房间码随之失效。',
      confirmLabel: member
          ? (_room.isPool ? '退出匹配' : '退出房间')
          : poolOwner
          ? '解散'
          : '退出',
      destructive: !member,
    );
    if (confirmed != true || !mounted) return;

    setState(() => _leaving = true);
    try {
      if (member) _worldChannel?.releaseMembership(_room.code);
      final hostSession = _session;
      if (hostSession != null) {
        _hostWorld?.detachHost(_room.code, session: hostSession);
        _hostWorld = null;
      }
      await widget.repository!.leave(_room.id);
      try {
        await _arrivalStore?.clear(_room.code);
      } catch (_) {
        // 房间已删除，到场记录清理失败不阻塞退出。
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _leaving = false);
      await _showLeaveFailure(
        member
            ? '没有退出房间，请再试一次。'
            : poolOwner
            ? '没有解散匹配池，请再试一次。'
            : '没有删除本机记录，请再试一次。',
        title: poolOwner ? '解散失败' : '退出失败',
      );
    }
  }

  String get _hostSummaryText {
    final rows = UserProfile.summaryRows(_hostSummary);
    if (rows.isEmpty) return '房主未展示资料';
    return rows.map((row) => '${row.label}：${row.value}').join('\n');
  }

  Widget _buildPendingPanel(AppColors c) {
    return GlassCard(
      key: const ValueKey('pending-approval-panel'),
      padding: const EdgeInsets.all(AppSpacing.s2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CupertinoActivityIndicator(radius: 7),
              const SizedBox(width: AppSpacing.s1),
              Text(
                '已申请加入，等待房主审批…',
                style: AppText.body.copyWith(color: c.textPrimary),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s1),
          Text(
            '房主能看到你选择「展示」的资料；同意后自动进入房间和聊天室，被拒绝或过期会有提示。请保持同一 Wi-Fi 或靠近（蓝牙 10–50 米）。',
            textAlign: TextAlign.center,
            style: AppText.caption.copyWith(color: c.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildApplicantsPanel(AppColors c) {
    final session = _session;
    if (session == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpacing.s3),
          Text(
            '加入申请',
            key: const ValueKey('applicants-title'),
            style: AppText.title.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.s1),
          Text(
            '正在开启附近共享，稍后即可在这里查看并审批加入申请。',
            key: const ValueKey('applicants-empty'),
            style: AppText.caption.copyWith(color: c.textSecondary),
          ),
        ],
      );
    }
    return ValueListenableBuilder<int>(
      valueListenable: _applicantsRevision,
      builder: (context, _, _) {
        final session = _session;
        if (session == null) return const SizedBox.shrink();
        final applicants = session.applicants;
        final pendingCount = applicants
            .where((item) => item.status == 'pending')
            .length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: AppSpacing.s3),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '加入申请',
                    key: const ValueKey('applicants-title'),
                    style: AppText.title.copyWith(color: c.textPrimary),
                  ),
                ),
                Text(
                  pendingCount > 0 ? '待审批 $pendingCount 人' : '暂无申请',
                  key: const ValueKey('applicants-count'),
                  style: AppText.caption.copyWith(
                    color: pendingCount > 0 ? c.accent : c.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.s1),
            Text(
              pendingCount > 0
                  ? '有附近跑友申请加入，请查看对方授权展示的资料后选择同意或拒绝；同意后才计入人数。'
                  : '附近跑友申请加入后会显示在这里；房主同意后才进入房间和聊天室。',
              key: const ValueKey('applicants-hint'),
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: AppSpacing.s1),
            if (applicants.isNotEmpty)
              GlassCard(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < applicants.length; i++) ...[
                      if (i > 0) const IosFormSeparator(),
                      _ApplicantBlock(
                        key: ValueKey('applicant-${applicants[i].token}'),
                        applicant: applicants[i],
                        onApprove: () => _approveApplicant(applicants[i].token),
                        onReject: () => _rejectApplicant(applicants[i].token),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  void _approveApplicant(String token) {
    final session = _session;
    if (session == null) return;
    final ok = session.approve(token);
    if (!mounted) return;
    setState(() {
      if (ok) {
        _applyRoom(session.room);
        _noticeOverride =
            '已同意加入，当前 ${session.room.joinedCount} / ${session.room.maxMembers} 人；对方进入房间后可在聊天室交流。';
      } else {
        _noticeOverride = '未能同意：房间可能已满员或申请已失效。';
      }
    });
  }

  void _rejectApplicant(String token) {
    final session = _session;
    if (session == null) return;
    session.reject(token);
    if (mounted) {
      setState(() => _noticeOverride = '已拒绝该加入申请，对方会收到提示。');
    }
  }

  List<Widget> _buildChatPanel(AppColors c) {
    if (widget.remote || _pending) return const <Widget>[];
    if (!_isHostRoom && !_joinedMember) return const <Widget>[];
    final expired = _room.isExpiredAt((widget.clock ?? DateTime.now)());
    if (expired) return const <Widget>[];
    final room = _room;
    final title = chatGroupTitle(room);
    return <Widget>[
      const SizedBox(height: AppSpacing.s3),
      Row(
        children: [
          Expanded(
            child: Text(
              '房间聊天室',
              key: const ValueKey('room-chat-title'),
              style: AppText.title.copyWith(color: c.textPrimary),
            ),
          ),
          ListenableBuilder(
            listenable: _chatController,
            builder: (context, _) => Text(
              _chatController.connected ? '本地直连' : '连接中…',
              key: const ValueKey('room-chat-connection'),
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.s1),
      Text(
        '仅通过 Wi-Fi / 蓝牙本地直连，不经过服务器；消息只在当前会话内保留。',
        key: const ValueKey('room-chat-note'),
        style: AppText.caption.copyWith(color: c.textSecondary),
      ),
      const SizedBox(height: AppSpacing.s1),
      GlassCard(
        padding: EdgeInsets.zero,
        child: ListenableBuilder(
          listenable: _chatController,
          child: ChatGroupAvatar(
            hostName: _resolvedHostName,
            selfName: _resolvedSelfName,
            size: 46,
          ),
          builder: (context, avatar) {
            final connected = _chatController.connected;
            final messages = _chatController.messages;
            final latest = messages.isEmpty ? null : messages.last;
            return Column(
              children: [
                GestureDetector(
                  key: const ValueKey('open-chat'),
                  behavior: HitTestBehavior.opaque,
                  onTap: connected ? _openChat : null,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.s2),
                    child: Row(
                      children: [
                        avatar!,
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      '$title (${room.joinedCount})',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppText.body.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: c.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (_chatController.unread > 0) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      key: const ValueKey('chat-unread-badge'),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1,
                                      ),
                                      constraints: const BoxConstraints(
                                        minWidth: 18,
                                      ),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: c.danger,
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                      child: Text(
                                        '${_chatController.unread}',
                                        style: AppText.caption.copyWith(
                                          color: c.onAccent,
                                          fontWeight: FontWeight.w600,
                                          height: 1.2,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                latest == null
                                    ? '还没有消息，进入群聊打个招呼吧'
                                    : '${latest.mine ? '我' : latest.from}：${latest.text.replaceAll('\n', ' ')}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.caption.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (connected)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: c.chatSend,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  CupertinoIcons.chat_bubble_2_fill,
                                  size: 13,
                                  color: c.onAccent,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '进入群聊',
                                  style: AppText.caption.copyWith(
                                    color: c.onAccent,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          Icon(
                            CupertinoIcons.chevron_forward,
                            size: 16,
                            color: c.textTertiary,
                          ),
                      ],
                    ),
                  ),
                ),
                if (!connected) ...[
                  Container(height: 0.5, color: c.separator),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _isHostRoom
                                ? '开启「共享给附近设备」后即可与已加入成员聊天。'
                                : '正在连接本地聊天通道（局域网 UDP / 蓝牙 BLE）…',
                            key: const ValueKey('room-chat-status'),
                            style: AppText.caption.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                        if (_joinedMember)
                          CupertinoButton(
                            key: const ValueKey('room-chat-retry'),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: const Size(0, 36),
                            onPressed: _chatController.starting
                                ? null
                                : _retryMemberChat,
                            child: Text(
                              _chatController.starting ? '连接中…' : '重试连接',
                              style: AppText.caption.copyWith(
                                color: c.accent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                if (_chatController.hint != null && !connected)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _chatController.hint!,
                        key: const ValueKey('chat-hint'),
                        style: AppText.caption.copyWith(color: c.accent),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final room = _room;
    final now = (widget.clock ?? DateTime.now)();
    final expired = room.isExpiredAt(now);

    return LiquidGlassPage(
      title: '房间详情',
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
                  GlassCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.s3,
                            AppSpacing.s3,
                            AppSpacing.s3,
                            AppSpacing.s2,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                '房间码',
                                textAlign: TextAlign.center,
                                style: AppText.caption.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.s1),
                              Text(
                                room.code,
                                key: const ValueKey('room-code'),
                                textAlign: TextAlign.center,
                                style: AppText.display.copyWith(
                                  color: c.textPrimary,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.s1),
                              Text(
                                expired
                                    ? '已过期'
                                    : '有效至 ${formatRoomDateTime(room.expiresAt)}',
                                key: const ValueKey('room-expiry-text'),
                                textAlign: TextAlign.center,
                                style: AppText.caption.copyWith(
                                  color: expired ? c.danger : c.textSecondary,
                                ),
                              ),
                              if ((_noticeOverride ?? widget.matchNotice) !=
                                  null) ...[
                                const SizedBox(height: AppSpacing.s2),
                                Text(
                                  (_noticeOverride ?? widget.matchNotice)!,
                                  key: const ValueKey('match-notice'),
                                  textAlign: TextAlign.center,
                                  style: AppText.body.copyWith(
                                    color: c.textPrimary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const IosInsetSeparator(indent: 16),
                        _InfoRow(label: '校区', value: widget.campusName),
                        const IosInsetSeparator(indent: 16),
                        _InfoRow(label: '集合点', value: room.spotName),
                        const IosInsetSeparator(indent: 16),
                        _InfoRow(
                          label: '出发时间',
                          value: formatRoomStartLabel(room),
                        ),
                        const IosInsetSeparator(indent: 16),
                        if (room.isPool) ...[
                          _InfoRow(
                            label: '距离范围',
                            value: formatRoomDistanceRange(
                              room.matchDistanceMinKm,
                              room.matchDistanceMaxKm,
                            ),
                          ),
                          const IosInsetSeparator(indent: 16),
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
                        const IosInsetSeparator(indent: 16),
                        _InfoRow(
                          label: '人数',
                          value: _joinedLabel(room),
                          valueKey: const ValueKey('room-joined-count'),
                        ),
                        if (!_isHostRoom && _hostSummary.isNotEmpty) ...[
                          const IosInsetSeparator(indent: 16),
                          _InfoRow(
                            label: '房主资料',
                            value: _hostSummaryText,
                            valueKey: const ValueKey('room-host-summary'),
                            stacked: true,
                          ),
                        ],
                        const IosInsetSeparator(indent: 16),
                        _InfoRow(
                          label: '备注',
                          value: room.note ?? '无',
                          stacked: (room.note ?? '').length > 12,
                        ),
                        if (_joinedMember)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              AppSpacing.s2,
                              AppSpacing.s1,
                              AppSpacing.s2,
                              AppSpacing.s2,
                            ),
                            child: Text(
                              '每 15 秒自动向房主续期并同步最新人数，退出只释放名额。',
                              key: const ValueKey('member-heartbeat-hint'),
                              style: AppText.caption.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                          )
                        else
                          const SizedBox(height: AppSpacing.s1),
                      ],
                    ),
                  ),
                  if (_pending) ...[
                    const SizedBox(height: AppSpacing.s3),
                    _buildPendingPanel(c),
                  ],
                  if (_isHostRoom) _buildApplicantsPanel(c),
                  ..._buildChatPanel(c),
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
                  if (_isHostRoom) ...[
                    Text(
                      room.isPool
                          ? '匹配池只保存在本机；已自动通过同一 Wi-Fi 与蓝牙向附近广播，附近的人点「快速匹配」或「附近房间」可查看你的备注和资料摘要并申请加入，需你在上方「加入申请」中同意后才计入人数；退出房间会解散匹配池。'
                          : '房间只保存在本机；已自动通过同一 Wi-Fi 与蓝牙向附近广播，附近的人点「附近房间」查看备注后申请加入，需你在上方「加入申请」中同意后才进入房间和聊天室。',
                      key: const ValueKey('room-storage-note'),
                      textAlign: TextAlign.center,
                      style: AppText.caption.copyWith(color: c.textSecondary),
                    ),
                    const SizedBox(height: AppSpacing.s2),
                    GlassCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          SizedBox(
                            key: _inviteButtonKey,
                            child: _RoomActionRow(
                              key: const ValueKey('share-room-text'),
                              icon: CupertinoIcons.share,
                              label: _inviteBusy ? '处理中…' : '分享房间信息',
                              onTap: _inviteBusy ? null : _shareInvite,
                            ),
                          ),
                          if (_inviteFailed || _inviteHintVisible)
                            _ActionHint(
                              text: _inviteFailed
                                  ? '分享失败，请重试。'
                                  : '已生成房间邀请文字，可通过系统分享发送。',
                              textKey: ValueKey(
                                _inviteFailed
                                    ? 'room-invite-error'
                                    : 'room-invite-hint',
                              ),
                              isError: _inviteFailed,
                            ),
                          const IosInsetSeparator(),
                          _RoomActionRow(
                            key: const ValueKey('publish-world-room'),
                            icon: CupertinoIcons.globe,
                            label: _worldPublishing ? '发布中…' : '发到世界频道',
                            onTap: _worldPublishing ? null : _publishWorldRoom,
                          ),
                          if (_worldHint != null)
                            _ActionHint(
                              text: _worldHint!,
                              textKey: const ValueKey('world-publish-hint'),
                              isError: _worldHintError,
                            ),
                          const IosInsetSeparator(),
                          _RoomActionRow(
                            key: const ValueKey('show-room-qr'),
                            icon: CupertinoIcons.qrcode,
                            label: '显示房间二维码',
                            onTap: _openRoomQr,
                          ),
                          const IosInsetSeparator(),
                          _RoomActionRow(
                            key: const ValueKey('toggle-lan-share'),
                            icon: CupertinoIcons.wifi,
                            label: _sharing
                                ? '停止共享给附近设备'
                                : _shareBusy
                                ? '处理中…'
                                : '共享给附近设备',
                            onTap: _shareBusy ? null : _toggleSharing,
                          ),
                          if (_sharing)
                            const _ActionHint(
                              text: '正在自动共享给附近设备：同一 Wi-Fi / 蓝牙 10–50 米可见，退出页面自动停止。',
                              textKey: ValueKey('lan-share-status'),
                              isError: false,
                            ),
                          if (_shareFailed)
                            const _ActionHint(
                              text: '共享失败：请确认已连接 Wi-Fi、开启蓝牙，并允许附近设备权限。',
                              textKey: ValueKey('lan-share-error'),
                              isError: true,
                            ),
                          const IosInsetSeparator(),
                          _RoomActionRow(
                            key: const ValueKey('copy-room-code'),
                            icon: CupertinoIcons.doc_on_doc,
                            label: _copyingCode ? '处理中…' : '复制房间码',
                            onTap: _copyingCode ? null : _copyCode,
                          ),
                          if (_copyFailed || _codeCopied)
                            _ActionHint(
                              text: _copyFailed ? '复制失败，请重试。' : '已复制房间码。',
                              textKey: ValueKey(
                                _copyFailed
                                    ? 'copy-room-error'
                                    : 'copy-room-hint',
                              ),
                              isError: _copyFailed,
                            ),
                          if (_canEdit) ...[
                            const IosInsetSeparator(),
                            _RoomActionRow(
                              key: const ValueKey('edit-room-button'),
                              icon: CupertinoIcons.pencil,
                              label: '编辑房间信息',
                              onTap: _editRoom,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (_isHostRoom && _hostSummary.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.s3),
                    GlassCard(
                      padding: EdgeInsets.zero,
                      child: _InfoRow(
                        label: '我展示给附近跑友的资料',
                        value: _hostSummaryText,
                        valueKey: const ValueKey('host-self-summary'),
                        stacked: true,
                      ),
                    ),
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
              child: _pending
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '已提交加入申请，等待房主同意；被拒绝或过期会在这里提示。',
                          key: const ValueKey('pending-approval-note'),
                          textAlign: TextAlign.center,
                          style: AppText.caption.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.s1),
                        SecondaryButton(
                          key: const ValueKey('cancel-pending-button'),
                          label: '取消申请',
                          onPressed: _leaving ? null : _cancelPending,
                        ),
                      ],
                    )
                  : _joinedMember
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _room.isPool && _room.matchUntil != null
                              ? '已加入匹配池：出发时间窗 ${formatRoomStartLabel(_room)}；退出只释放名额，不会删除房主的房间。'
                              : '已加入房间：退出只释放名额，不会删除房主的房间。',
                          key: const ValueKey('match-member-note'),
                          textAlign: TextAlign.center,
                          style: AppText.caption.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.s1),
                        SecondaryButton(
                          key: const ValueKey('leave-room-button'),
                          label: _leaving
                              ? '处理中…'
                              : (_room.isPool ? '退出匹配' : '退出房间'),
                          destructive: true,
                          onPressed: _leaving ? null : _confirmLeave,
                        ),
                      ],
                    )
                  : widget.remote
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '来自附近设备（局域网 / 蓝牙）：房间只保存在对方设备上，对方关闭共享或离开后可能消失。',
                          key: const ValueKey('lan-remote-note'),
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
                      destructive: true,
                      onPressed: _leaving ? null : _confirmLeave,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoomActionRow extends StatelessWidget {
  const _RoomActionRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final enabled = onTap != null;
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(0, 52),
      pressedOpacity: 0.55,
      onPressed: onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              onTap!();
            },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s2),
          child: Row(
            children: [
              IosIconTile(
                icon,
                backgroundColor: enabled
                    ? null
                    : c.separator.withValues(alpha: 0.35),
                foregroundColor: enabled ? null : c.textTertiary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: AppText.body.copyWith(
                    color: enabled ? c.textPrimary : c.textTertiary,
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

class _ActionHint extends StatelessWidget {
  const _ActionHint({
    required this.text,
    required this.textKey,
    required this.isError,
  });

  final String text;
  final Key textKey;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s2,
        0,
        AppSpacing.s2,
        AppSpacing.s2,
      ),
      child: Text(
        text,
        key: textKey,
        style: AppText.caption.copyWith(
          color: isError ? c.danger : c.textSecondary,
          fontWeight: isError ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.valueKey,
    this.stacked = false,
  });

  final String label;
  final String value;
  final Key? valueKey;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    if (stacked) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s2,
          vertical: 12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              key: valueKey,
              style: AppText.body.copyWith(color: c.textPrimary),
            ),
          ],
        ),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s2,
          vertical: 10,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 88,
              child: Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  label,
                  style: AppText.caption.copyWith(color: c.textSecondary),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.s1),
            Expanded(
              child: Text(
                value,
                key: valueKey,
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

class _ApplicantBlock extends StatelessWidget {
  const _ApplicantBlock({
    super.key,
    required this.applicant,
    required this.onApprove,
    required this.onReject,
  });

  final RoomApplicant applicant;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final rows = UserProfile.summaryRows(applicant.profile);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.s2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const IosIconTile(CupertinoIcons.person_fill),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '申请人资料（仅展示授权字段）',
                  style: AppText.caption.copyWith(color: c.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s1),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 40),
              child: Text(
                '申请人未展示资料',
                style: AppText.body.copyWith(color: c.textSecondary),
              ),
            )
          else
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.only(left: 40, bottom: 2),
                child: Text(
                  '${row.label}：${row.value}',
                  style: AppText.body.copyWith(color: c.textPrimary),
                ),
              ),
          const SizedBox(height: AppSpacing.s1),
          if (applicant.status == 'pending')
            Row(
              children: [
                Expanded(
                  child: PrimaryButton(
                    key: ValueKey('approve-applicant-${applicant.token}'),
                    label: '同意加入',
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s1,
                    ),
                    onPressed: onApprove,
                  ),
                ),
                const SizedBox(width: AppSpacing.s1),
                Expanded(
                  child: SecondaryButton(
                    key: ValueKey('reject-applicant-${applicant.token}'),
                    label: '拒绝',
                    onPressed: onReject,
                  ),
                ),
              ],
            )
          else
            Text(
              applicant.status == 'rejected' ? '已拒绝' : '已过期',
              key: ValueKey('applicant-status-${applicant.token}'),
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
        ],
      ),
    );
  }
}
