import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/ios_list.dart';
import '../../../core/widgets/liquid_glass_page.dart';
import '../../../core/widgets/primary_button.dart';
import '../data/room_qr_exporter.dart';
import '../domain/room_qr.dart';
import '../domain/room_qr_image.dart';
import '../domain/run_room.dart';
import 'room_text.dart';

typedef RoomQrPngRenderer = Future<Uint8List> Function({
  required String data,
  required Color foreground,
  required Color background,
});

/// 房间二维码：给对方用「扫码加入」扫描，离线传递房间信息；也可分享 PNG 图片。
class RoomQrPage extends StatefulWidget {
  const RoomQrPage({
    super.key,
    required this.room,
    required this.campusName,
    this.hostSummary,
    this.hostAddress,
    this.hostPort,
    this.exporter,
    this.pngRenderer,
  });

  final RunRoom room;
  final String campusName;

  /// 可选：局域网直连信息（含在二维码里，绕开组播被拦的场景）。
  final Map<String, String>? hostSummary;
  final String? hostAddress;
  final int? hostPort;

  /// 测试可注入假导出器；正常写成 PNG 并调系统分享。
  final RoomQrExporter? exporter;

  /// 测试可注入假渲染器；正常用 [renderRoomQrPng]。
  final RoomQrPngRenderer? pngRenderer;

  @override
  State<RoomQrPage> createState() => _RoomQrPageState();
}

class _RoomQrPageState extends State<RoomQrPage> {
  final GlobalKey _shareButtonKey = GlobalKey();
  late final RoomQrExporter _exporter =
      widget.exporter ?? const ShareRoomQrExporter();
  bool _sharing = false;
  bool _shareFailed = false;

  RoomQrPngRenderer get _renderer {
    final custom = widget.pngRenderer;
    if (custom != null) return custom;
    return ({required data, required foreground, required background}) =>
        renderRoomQrPng(
          data: data,
          foreground: foreground,
          background: background,
        );
  }

  Future<void> _share() async {
    if (_sharing) return;
    final c = AppColors.of(context);
    setState(() {
      _sharing = true;
      _shareFailed = false;
    });
    try {
      final bytes = await _renderer(
        data: encodeRoomQrText(
          room: widget.room,
          campusName: widget.campusName,
          hostSummary: widget.hostSummary,
          hostAddress: widget.hostAddress,
          hostPort: widget.hostPort,
        ),
        foreground: c.qrForeground,
        background: c.qrBackground,
      );
      if (!mounted) return;
      final box =
          _shareButtonKey.currentContext?.findRenderObject() as RenderBox?;
      final origin = box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size;
      await _exporter.share(
        pngBytes: bytes,
        code: widget.room.code,
        campusName: widget.campusName,
        sharePositionOrigin: origin,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _shareFailed = true);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final room = widget.room;
    final campusName = widget.campusName;
    final data = encodeRoomQrText(
      room: room,
      campusName: campusName,
      hostSummary: widget.hostSummary,
      hostAddress: widget.hostAddress,
      hostPort: widget.hostPort,
    );
    return LiquidGlassPage(
      title: '房间二维码',
      child: SafeArea(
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
                        const SizedBox(height: AppSpacing.s2),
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
                          style: AppText.caption.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const IosInsetSeparator(indent: 16),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.s2,
                      AppSpacing.s2,
                      AppSpacing.s2,
                      AppSpacing.s2,
                    ),
                    child: Text(
                      '让对方打开校区主页的「扫码加入」扫描。二维码只包含本房间信息，不包含设备 ID，也不会上传。',
                      textAlign: TextAlign.center,
                      style: AppText.caption.copyWith(color: c.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.s3),
            SizedBox(
              key: _shareButtonKey,
              child: PrimaryButton(
                key: const ValueKey('share-room-qr'),
                label: _sharing ? '生成中…' : '分享二维码图片',
                onPressed: _sharing ? null : _share,
              ),
            ),
            const SizedBox(height: AppSpacing.s1),
            Text(
              _shareFailed ? '分享失败，请重试。' : '生成白底黑码 PNG，可通过系统分享发送或保存。',
              key: ValueKey(_shareFailed ? 'qr-share-error' : 'qr-share-hint'),
              textAlign: TextAlign.center,
              style: AppText.caption.copyWith(
                color: _shareFailed ? c.danger : c.textSecondary,
                fontWeight: _shareFailed ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
