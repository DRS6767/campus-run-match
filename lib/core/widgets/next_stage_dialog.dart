import 'package:flutter/cupertino.dart';

/// M1 骨架阶段：还没接入的功能用一句话说明，不做假交互。
Future<void> showNextStageDialog(BuildContext context, String feature) {
  return showCupertinoDialog<void>(
    context: context,
    builder: (dialogContext) => CupertinoAlertDialog(
      title: Text(feature),
      content: const Text('下一阶段接入。'),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('好'),
        ),
      ],
    ),
  );
}