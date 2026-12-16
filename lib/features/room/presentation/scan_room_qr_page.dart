import 'package:flutter/cupertino.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/theme/app_tokens.dart';
import '../domain/room_qr.dart';
import 'room_detail_page.dart';

typedef RoomQrScannerBuilder = Widget Function(
  BuildContext context,
  ValueChanged<String> onCode,
);

/// 扫码加入：识别房间二维码，直接打开只读的房间详情（不落盘）。
class ScanRoomQrPage extends StatefulWidget {
  const ScanRoomQrPage({super.key, this.scannerBuilder, this.clock});

  /// 测试注入假扫码区域；正常为 null（相机扫描）。
  final RoomQrScannerBuilder? scannerBuilder;

  /// 仅用于测试过期判断；正常为 null（取系统时间）。
  final DateTime Function()? clock;

  @override
  State<ScanRoomQrPage> createState() => _ScanRoomQrPageState();
}

class _ScanRoomQrPageState extends State<ScanRoomQrPage> {
  bool _handled = false;
  String? _error;

  void _onCode(String raw) {
    if (_handled) return;
    final offer = decodeRoomQrText(raw);
    if (offer == null) {
      if (_error != '不是有效的房间二维码') {
        setState(() => _error = '不是有效的房间二维码');
      }
      return;
    }
    if (offer.room.isExpiredAt((widget.clock ?? DateTime.now)())) {
      if (_error != '房间已过期') {
        setState(() => _error = '房间已过期');
      }
      return;
    }
    setState(() {
      _handled = true;
      _error = null;
    });
    Navigator.of(context).pushReplacement(
      CupertinoPageRoute<void>(
        builder: (_) => RoomDetailPage(
          room: offer.room,
          campusName: offer.campusName,
          remote: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final builder = widget.scannerBuilder ?? _buildScanner;
    return CupertinoPageScaffold(
      backgroundColor: c.bg,
      navigationBar: CupertinoNavigationBar(
        backgroundColor: c.bg,
        border: Border(bottom: BorderSide(color: c.separator, width: 0.5)),
        middle: Text(
          '扫码加入',
          style: AppText.title.copyWith(color: c.textPrimary),
        ),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.page),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.l),
                  child: builder(context, _onCode),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                0,
                AppSpacing.page,
                AppSpacing.s3,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_error != null) ...[
                    Text(
                      _error!,
                      key: const ValueKey('scan-room-error'),
                      textAlign: TextAlign.center,
                      style: AppText.caption.copyWith(color: c.textPrimary),
                    ),
                    const SizedBox(height: AppSpacing.s1),
                  ],
                  Text(
                    '对准房间详情页的二维码；仅本地识别，不保存照片。',
                    textAlign: TextAlign.center,
                    style: AppText.caption.copyWith(color: c.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScanner(BuildContext context, ValueChanged<String> onCode) {
    final c = AppColors.of(context);
    return MobileScanner(
      key: const ValueKey('room-qr-scanner'),
      onDetect: (capture) {
        for (final barcode in capture.barcodes) {
          final value = barcode.rawValue;
          if (value != null && value.isNotEmpty) {
            onCode(value);
            break;
          }
        }
      },
      errorBuilder: (context, error) => Container(
        color: c.bgSecondary,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(AppSpacing.page),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('无法打开相机', style: AppText.title.copyWith(color: c.textPrimary)),
            const SizedBox(height: AppSpacing.s1),
            Text(
              '请允许相机权限，或改用「输入房间码加入」/「附近房间」。',
              textAlign: TextAlign.center,
              style: AppText.caption.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      ),
      placeholderBuilder: (context) =>
          Center(child: CupertinoActivityIndicator(color: c.textSecondary)),
    );
  }
}
