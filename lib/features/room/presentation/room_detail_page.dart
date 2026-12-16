import 'package:flutter/cupertino.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/secondary_button.dart';
import '../data/room_repository.dart';
import '../domain/run_room.dart';
import 'room_text.dart';

/// 房间详情（蓝图 §7.5 E）：房间码（display）/ 校区 + 集合点 / 出发时间 /
/// 距离 · 配速 / 人数 / 备注 / 「退出房间」。
class RoomDetailPage extends StatefulWidget {
  const RoomDetailPage({
    super.key,
    required this.room,
    required this.campusName,
    required this.repository,
    this.clock,
  });

  final RunRoom room;
  final String campusName;
  final RoomRepository repository;
  final DateTime Function()? clock;

  @override
  State<RoomDetailPage> createState() => _RoomDetailPageState();
}

class _RoomDetailPageState extends State<RoomDetailPage> {
  bool _leaving = false;

  Future<void> _confirmLeave() async {
    if (_leaving) return;
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('退出这个房间？'),
        content: const Text('退出后本机将删除这条房间记录，房间码随之失效。'),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            key: const ValueKey('confirm-leave-room'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _leaving = true);
    try {
      await widget.repository.leave(widget.room.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _leaving = false);
      await showCupertinoDialog<void>(
        context: context,
        builder: (dialogContext) => CupertinoAlertDialog(
          title: const Text('退出失败'),
          content: const Text('没有删除本机记录，请再试一次。'),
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
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final room = widget.room;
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
                  const SizedBox(height: AppSpacing.s3),
                  _InfoRow(label: '校区', value: widget.campusName),
                  const SizedBox(height: AppSpacing.s2),
                  _InfoRow(label: '集合点', value: room.spotName),
                  const SizedBox(height: AppSpacing.s2),
                  _InfoRow(
                    label: '出发时间',
                    value: formatRoomDateTime(room.startAt),
                  ),
                  const SizedBox(height: AppSpacing.s2),
                  _InfoRow(label: '距离 · 配速', value: roomDistancePaceText(room)),
                  const SizedBox(height: AppSpacing.s2),
                  _InfoRow(label: '人数', value: '1 / ${room.maxMembers} 人'),
                  const SizedBox(height: AppSpacing.s2),
                  _InfoRow(label: '备注', value: room.note ?? '无'),
                  const SizedBox(height: AppSpacing.s3),
                  Text(
                    '本地演示：房间只保存在本机，其他设备还不能加入。',
                    textAlign: TextAlign.center,
                    style: AppText.caption.copyWith(color: c.textSecondary),
                  ),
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
              child: SecondaryButton(
                key: const ValueKey('leave-room-button'),
                label: _leaving ? '退出中…' : '退出房间',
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
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppText.caption.copyWith(color: c.textSecondary)),
        Text(value, style: AppText.body.copyWith(color: c.textPrimary)),
      ],
    );
  }
}
