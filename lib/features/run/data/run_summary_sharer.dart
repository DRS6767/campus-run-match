import 'dart:ui';

import 'package:share_plus/share_plus.dart';

/// 跑步摘要文字分享接口：默认调系统分享面板；测试可注入假实现。
abstract interface class RunSummarySharer {
  Future<void> share({
    required String text,
    required String subject,
    Rect? sharePositionOrigin,
  });
}

/// 把跑步摘要文字交给系统分享面板（仅调起系统分享，不上传）。
class ShareRunSummarySharer implements RunSummarySharer {
  const ShareRunSummarySharer({this.shareInvoker});

  /// 测试可注入分享调用；正常走 [SharePlus.instance.share]。
  final Future<void> Function(ShareParams params)? shareInvoker;

  @override
  Future<void> share({
    required String text,
    required String subject,
    Rect? sharePositionOrigin,
  }) async {
    final params = ShareParams(
      text: text,
      subject: subject,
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
