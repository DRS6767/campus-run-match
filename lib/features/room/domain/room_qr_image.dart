import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:qr_flutter/qr_flutter.dart';

/// 导出二维码图片的默认边长与四周留白（白边保证扫码枪 / 相机可识别）。
const double roomQrImageSize = 1024;
const double roomQrImageMargin = 128;

/// 二维码图片文件名的安全处理：只保留数字 / 字母 / `_` / `-`。
String roomQrFileName(String code) {
  final safe = code.replaceAll(RegExp(r'[^0-9A-Za-z_-]'), '_');
  return 'room_${safe.isEmpty ? 'room' : safe}.png';
}

/// 把房间二维码渲染成白底高对比 PNG（固定黑白 token 色，深色模式也不反色）。
Future<Uint8List> renderRoomQrPng({
  required String data,
  required ui.Color foreground,
  required ui.Color background,
  double size = roomQrImageSize,
  double margin = roomQrImageMargin,
}) async {
  if (size <= 0 || margin < 0 || margin * 2 >= size) {
    throw ArgumentError('二维码图片尺寸或留白不合法');
  }
  final validation = QrValidator.validate(
    data: data,
    version: QrVersions.auto,
    errorCorrectionLevel: QrErrorCorrectLevel.M,
  );
  final qrCode = validation.qrCode;
  if (!validation.isValid || qrCode == null) {
    throw StateError('二维码数据无效');
  }

  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, size, size),
    ui.Paint()..color = background,
  );
  canvas.save();
  canvas.translate(margin, margin);
  final painter = QrPainter.withQr(
    qr: qrCode,
    gapless: true,
    eyeStyle: QrEyeStyle(eyeShape: QrEyeShape.square, color: foreground),
    dataModuleStyle: QrDataModuleStyle(
      dataModuleShape: QrDataModuleShape.square,
      color: foreground,
    ),
  );
  painter.paint(canvas, ui.Size(size - margin * 2, size - margin * 2));
  canvas.restore();

  final picture = recorder.endRecording();
  final ui.Image image;
  try {
    image = await picture.toImage(size.round(), size.round());
  } finally {
    picture.dispose();
  }
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) throw StateError('二维码图片编码失败');
    return bytes.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}
