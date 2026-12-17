import 'package:flutter/services.dart';

/// 复制房间码接口：默认写系统剪贴板；测试可注入假实现。
abstract interface class RoomCodeCopier {
  Future<void> copy(String code);
}

/// 把房间码写入系统剪贴板（仅本机，不上传）。
class ClipboardRoomCodeCopier implements RoomCodeCopier {
  const ClipboardRoomCodeCopier();

  @override
  Future<void> copy(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
  }
}
