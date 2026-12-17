import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../../../core/geo/geo_utils.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/primary_button.dart';
import '../../campus/domain/campus.dart';
import '../../location/data/location_service.dart';
import '../data/room_repository.dart';
import '../domain/run_room.dart';
import 'room_detail_page.dart';

/// 输入 6 位房间码加入本机已保存的房间（蓝图 M7）。
class JoinRoomPage extends StatefulWidget {
  const JoinRoomPage({
    super.key,
    required this.repository,
    required this.campuses,
    this.clock,
    this.locationService,
  });

  final RoomRepository repository;
  final List<Campus> campuses;
  final DateTime Function()? clock;
  final LocationService? locationService;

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
    } on RoomLookupException catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = switch (error.kind) {
          RoomLookupError.expired => '房间已过期',
          RoomLookupError.rateLimited => '操作太频繁，请稍后再试',
          _ => '查询房间失败，请重试',
        };
      });
      return;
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

    var cloudRemote = false;
    if (room.isCloud && widget.repository is RoomOwnershipAware) {
      try {
        cloudRemote = !await (widget.repository as RoomOwnershipAware)
            .isOwnedLocally(room.id);
      } catch (_) {
        cloudRemote = true;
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

    setState(() => _submitting = false);
    final left = await Navigator.of(context).push<bool>(
      CupertinoPageRoute<bool>(
        builder: (_) => RoomDetailPage(
          room: room!,
          campusName: _campusNameFor(room.campusId),
          campus: _campusFor(room.campusId),
          repository: widget.repository,
          clock: widget.clock,
          remote: cloudRemote || joinedMember,
          cloudRemote: cloudRemote || joinedMember,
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

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final cloudEnabled =
        widget.repository is CloudRoomAware &&
        (widget.repository as CloudRoomAware).cloudEnabled;
    return CupertinoPageScaffold(
      backgroundColor: c.bg,
      navigationBar: CupertinoNavigationBar(
        middle: const Text('输入房间码'),
        backgroundColor: c.bg,
        border: Border(bottom: BorderSide(color: c.separator, width: 0.5)),
      ),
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
              cloudEnabled
                  ? '输入 6 位数字房间码，先查本机房间，再查轻云房间。'
                  : '输入 6 位数字房间码，在本机查找已保存的房间。',
              key: const ValueKey('join-room-hint'),
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: AppSpacing.s2),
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
              placeholderStyle: AppText.display.copyWith(color: c.textTertiary),
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.s2),
              decoration: BoxDecoration(
                color: c.bgSecondary,
                borderRadius: BorderRadius.circular(AppRadius.s),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.s1),
              Text(
                _error!,
                key: const ValueKey('join-room-error'),
                style: AppText.caption.copyWith(color: c.textPrimary),
              ),
            ],
            const SizedBox(height: AppSpacing.s3),
            PrimaryButton(
              key: const ValueKey('join-room-submit'),
              label: _submitting ? '查找中…' : '进入房间',
              onPressed: _submitting ? null : _submit,
            ),
            const SizedBox(height: AppSpacing.s2),
            Text(
              cloudEnabled
                  ? '轻云房间：其他设备输入同一个房间码即可跨网络加入。'
                  : '本地演示：只有本机创建的房间码才能进入。',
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
