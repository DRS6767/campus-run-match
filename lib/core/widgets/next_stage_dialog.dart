import 'package:flutter/cupertino.dart';

import 'glass_dialogs.dart';

/// M1 骨架阶段：还没接入的功能用一句话说明，不做假交互。
Future<void> showNextStageDialog(BuildContext context, String feature) {
  return showGlassAlert(context, title: feature, message: '下一阶段接入。');
}