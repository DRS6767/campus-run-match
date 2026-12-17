import 'dart:io';

import 'package:path_provider/path_provider.dart';

typedef DocumentsDirectoryProvider = Future<Directory> Function();

/// 清理本机导出目录 `<app documents>/exports`（GPX 与房间二维码图片）。
///
/// 目录不存在、无权限或插件不可用时静默忽略，不阻塞设置页的清除流程。
class LocalFilesCleaner {
  const LocalFilesCleaner({this.directoryProvider});

  /// 测试可注入文档目录；正常为应用文档目录。
  final DocumentsDirectoryProvider? directoryProvider;

  Future<void> clearExports() async {
    try {
      final root =
          await (directoryProvider ?? getApplicationDocumentsDirectory)();
      final directory = Directory(
        '${root.path}${Platform.pathSeparator}exports',
      );
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    } catch (_) {
      // 清理失败不阻塞设置页其它本地数据清除。
    }
  }
}
