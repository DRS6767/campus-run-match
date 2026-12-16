import 'package:flutter/cupertino.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/theme/app_tokens.dart';
import '../domain/room_qr.dart';
import '../domain/run_room.dart';
import 'room_text.dart';

/// 房间二维码：给对方用「扫码加入」扫描，离线传递房间信息。
class RoomQrPage extends StatelessWidget {
  const RoomQrPage({super.key, required this.room, required this.campusName});

  final RunRoom room;
  final String campusName;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final data = encodeRoomQrText(room: room, campusName: campusName);
    return CupertinoPageScaffold(
      backgroundColor: c.bg,
      navigationBar: CupertinoNavigationBar(
        backgroundColor: c.bg,
        border: Border(bottom: BorderSide(color: c.separator, width: 0.5)),
        middle: Text(
          '房间二维码',
          style: AppText.title.copyWith(color: c.textPrimary),
        ),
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
            Center(
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.s2),
                decoration: BoxDecoration(
                  color: c.qrBackground,
                  borderRadius: BorderRadius.circular(AppRadius.l),
                ),
                child: QrImageView(
                  key: const ValueKey('room-qr-image'),
                  data: data,
                  size: 240,
                  backgroundColor: c.qrBackground,
                  errorCorrectionLevel: QrErrorCorrectLevel.M,
                  eyeStyle: QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: c.qrForeground,
                  ),
                  dataModuleStyle: QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: c.qrForeground,
                  ),
                  semanticsLabel: '房间二维码',
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.s3),
            Text(
              room.code,
              key: const ValueKey('room-qr-code'),
              textAlign: TextAlign.center,
              style: AppText.display.copyWith(color: c.textPrimary),
            ),
            const SizedBox(height: AppSpacing.s1),
            Text(
              '出发 ${formatRoomDateTime(room.startAt)} · '
              '${roomDistancePaceText(room)}',
              textAlign: TextAlign.center,
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: AppSpacing.s2),
            Text(
              '让对方打开校区主页的「扫码加入」扫描。二维码只包含本房间信息，不包含设备 ID，也不会上传。',
              textAlign: TextAlign.center,
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
