import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/room_qr_image.dart';

/// 房间二维码图片分享接口：默认写 PNG 并调系统分享；测试可注入假实现。
abstract interface class RoomQrExporter {
  Future<void> share({
    required Uint8List pngBytes,
    required String code,
    required String campusName,
    Rect? sharePositionOrigin,
  });
}

/// 把二维码写到 `<app documents>/exports/room_<code>.png`，再交给系统分享面板。
class ShareRoomQrExporter implements RoomQrExporter {
  const ShareRoomQrExporter({this.directoryProvider, this.shareInvoker});

  /// 测试可注入输出根目录；正常为应用文档目录。
  final Future<Directory> Function()? directoryProvider;

  /// 测试可注入分享调用；正常走 [SharePlus.instance.share]。
  final Future<void> Function(ShareParams params)? shareInvoker;

  @override
  Future<void> share({
    required Uint8List pngBytes,
    required String code,
    required String campusName,
    Rect? sharePositionOrigin,
  }) async {
    final root =
        await (directoryProvider ?? getApplicationDocumentsDirectory)();
    final directory = Directory('${root.path}${Platform.pathSeparator}exports');
    await directory.create(recursive: true);
    final file = File(
      '${directory.path}${Platform.pathSeparator}${roomQrFileName(code)}',
    );
    await file.writeAsBytes(pngBytes, flush: true);
    final params = ShareParams(
      files: [XFile(file.path, mimeType: 'image/png')],
      subject: '校园跑约伴房间 $code · $campusName',
      sharePositionOrigin: sharePositionOrigin,
    );
    final shareFn =
        shareInvoker ??
        (params) async {
          await SharePlus.instance.share(params);
        };
    await shareFn(params);
  }
}
