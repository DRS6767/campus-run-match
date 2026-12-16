import 'dart:io';
import 'dart:ui';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/gpx.dart';
import '../domain/run_session.dart';

/// GPX 导出接口：默认写成文件并调系统分享；测试可注入假实现。
abstract interface class GpxExporter {
  Future<void> export(RunSession session, {Rect? sharePositionOrigin});
}

/// 把 GPX 写到 `<app documents>/exports/<file>.gpx`，再交给系统分享面板。
class ShareGpxExporter implements GpxExporter {
  const ShareGpxExporter({this.directoryProvider});

  /// 测试可注入输出根目录；正常为应用文档目录。
  final Future<Directory> Function()? directoryProvider;

  @override
  Future<void> export(RunSession session, {Rect? sharePositionOrigin}) async {
    final root =
        await (directoryProvider ?? getApplicationDocumentsDirectory)();
    final directory = Directory('${root.path}${Platform.pathSeparator}exports');
    await directory.create(recursive: true);
    final fileName = gpxFileName(session);
    final file = File('${directory.path}${Platform.pathSeparator}$fileName');
    await file.writeAsString(buildRunGpx(session), flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/gpx+xml')],
        subject: '跑步记录 ${session.formattedDistance}',
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
  }
}
