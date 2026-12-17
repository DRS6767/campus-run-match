import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/liquid_glass_page.dart';
import '../data/lan_room_finder.dart';
import '../data/local_room_repository.dart';
import '../data/room_repository.dart';
import '../domain/lan_room_protocol.dart';
import '../domain/room_qr.dart';
import 'room_detail_page.dart';

typedef RoomQrScannerBuilder = Widget Function(
  BuildContext context,
  ValueChanged<String> onCode,
);

/// 扫码加入：识别房间二维码，带局域网地址时直接申请加入（房主同意后进房和聊天室）；
/// 旧二维码只含房间信息时打开只读房间详情（不落盘）。
class ScanRoomQrPage extends StatefulWidget {
  const ScanRoomQrPage({
    super.key,
    this.scannerBuilder,
    this.clock,
    this.repository,
  });

  /// 测试注入假扫码区域；正常为 null（相机扫描）。
  final RoomQrScannerBuilder? scannerBuilder;

  /// 仅用于测试过期判断；正常为 null（取系统时间）。
  final DateTime Function()? clock;

  /// 房间仓库；支持 [RoomNearbyJoinable] 且二维码带局域网地址时扫码直接申请加入。
  final RoomRepository? repository;

  @override
  State<ScanRoomQrPage> createState() => _ScanRoomQrPageState();
}

class _ScanRoomQrPageState extends State<ScanRoomQrPage> {
  late final RoomRepository _fallbackRepository = LocalRoomRepository();
  bool _handled = false;
  bool _joining = false;
  String? _error;

  RoomRepository get _repository => widget.repository ?? _fallbackRepository;

  void _openRemote(LanOffer offer) {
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

  Future<void> _joinFromQr(LanOffer offer) async {
    final repository = _repository;
    if (repository is! RoomNearbyJoinable ||
        offer.hostAddress == null ||
        offer.hostPort == null) {
      _openRemote(offer);
      return;
    }
    final address = InternetAddress.tryParse(offer.hostAddress!);
    if (address == null) {
      _openRemote(offer);
      return;
    }
    setState(() {
      _joining = true;
      _error = null;
    });
    final RoomJoinOutcome outcome;
    try {
      outcome = await (repository as RoomNearbyJoinable).joinNearby(
        LanRoom(
          room: offer.room,
          campusName: offer.campusName,
          source: NearbyRoomSource.lan,
          hostAddress: address,
          hostPort: offer.hostPort,
          hostSummary: offer.hostSummary,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _joining = false;
        _handled = false;
        _error = '扫码加入失败：请确认与房主在同一 Wi-Fi / 热点后重试，或改用附近房间。';
      });
      return;
    }
    if (!mounted) return;
    final joined = outcome.room;
    if (outcome.pending) {
      Navigator.of(context).pushReplacement(
        CupertinoPageRoute<void>(
          builder: (_) => RoomDetailPage(
            room: joined ?? offer.room,
            campusName: offer.campusName,
            repository: repository,
            clock: widget.clock,
            pendingApproval: true,
            hostSummary: outcome.hostSummary.isNotEmpty
                ? outcome.hostSummary
                : offer.hostSummary,
            matchNotice: '已通过扫码提交加入申请，等待房主审批；同意后自动进入房间和聊天室。',
          ),
        ),
      );
      return;
    }
    if (!outcome.ok || joined == null) {
      final message = switch (outcome.reason) {
        'full' => '房间已满员，无法加入。',
        'expired' => '房间已过期或加入申请已过期。',
        'rejected' => '房主拒绝了你的加入申请。',
        _ => '没有收到房主确认：请确认与房主在同一 Wi-Fi / 热点后重试。',
      };
      setState(() {
        _joining = false;
        _handled = false;
        _error = message;
      });
      return;
    }
    Navigator.of(context).pushReplacement(
      CupertinoPageRoute<void>(
        builder: (_) => RoomDetailPage(
          room: joined,
          campusName: offer.campusName,
          repository: repository,
          clock: widget.clock,
          joinedMember: true,
          hostSummary: outcome.hostSummary.isNotEmpty
              ? outcome.hostSummary
              : offer.hostSummary,
          matchNotice:
              '已通过扫码加入房间，当前 ${joined.joinedCount} / ${joined.maxMembers} 人。',
        ),
      ),
    );
  }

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
    if (offer.hostAddress != null &&
        offer.hostPort != null &&
        _repository is RoomNearbyJoinable) {
      unawaited(_joinFromQr(offer));
      return;
    }
    _openRemote(offer);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final builder = widget.scannerBuilder ?? _buildScanner;
    return LiquidGlassPage(
      title: '扫码加入',
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.page),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.l),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      builder(context, _onCode),
                      const IgnorePointer(
                        child: CustomPaint(painter: _ViewfinderPainter()),
                      ),
                    ],
                  ),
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
              child: GlassCard(
                padding: const EdgeInsets.all(AppSpacing.s2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_joining) ...[
                      const CupertinoActivityIndicator(),
                      const SizedBox(height: AppSpacing.s1),
                      Text(
                        '正在向房主申请加入…',
                        textAlign: TextAlign.center,
                        style: AppText.caption.copyWith(color: c.textSecondary),
                      ),
                      const SizedBox(height: AppSpacing.s1),
                    ],
                    if (_error != null) ...[
                      Text(
                        _error!,
                        key: const ValueKey('scan-room-error'),
                        textAlign: TextAlign.center,
                        style: AppText.caption.copyWith(
                          color: c.danger,
                          fontWeight: FontWeight.w600,
                        ),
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

/// 取景框四角：静态绘制，不随相机帧重绘。
class _ViewfinderPainter extends CustomPainter {
  const _ViewfinderPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 24.0;
    const len = 28.0;
    final rect = Rect.fromLTRB(
      inset,
      inset,
      size.width - inset,
      size.height - inset,
    );
    final paint = Paint()
      ..color = const Color(0xE6FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(rect.left, rect.top + len)
      ..lineTo(rect.left, rect.top)
      ..lineTo(rect.left + len, rect.top)
      ..moveTo(rect.right - len, rect.top)
      ..lineTo(rect.right, rect.top)
      ..lineTo(rect.right, rect.top + len)
      ..moveTo(rect.right, rect.bottom - len)
      ..lineTo(rect.right, rect.bottom)
      ..lineTo(rect.right - len, rect.bottom)
      ..moveTo(rect.left + len, rect.bottom)
      ..lineTo(rect.left, rect.bottom)
      ..lineTo(rect.left, rect.bottom - len);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ViewfinderPainter oldDelegate) => false;
}
