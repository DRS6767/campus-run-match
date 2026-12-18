import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/gpx.dart';
import '../domain/run_session.dart';

/// 轨迹点达到该数量时把 GPX 拼接与写盘放到后台 isolate，避免导出卡 UI。
const int _gpxIsolateThreshold = 128;

Future<void> _writeGpxFile(String path, RunSession session) async {
  final file = File(path);
  await file.parent.create(recursive: true);
  await file.writeAsString(buildRunGpx(session), flush: true);
}

/// 把一条记录写成 `<root>/exports/<file>.gpx` 并返回文件。
///
/// 大轨迹记录（≥128 个点）在后台 isolate 拼接 GPX 并写盘，小记录直接写。
Future<File> writeRunGpxExport(Directory root, RunSession session) async {
  final directory = Directory('${root.path}${Platform.pathSeparator}exports');
  final file = File(
    '${directory.path}${Platform.pathSeparator}${gpxFileName(session)}',
  );
  if (session.points.length >= _gpxIsolateThreshold) {
    await Isolate.run(() => _writeGpxFile(file.path, session));
  } else {
    await _writeGpxFile(file.path, session);
  }
  return file;
}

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
    final file = await writeRunGpxExport(root, session);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/gpx+xml')],
        subject: '跑步记录 ${session.formattedDistance}',
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
  }
}
