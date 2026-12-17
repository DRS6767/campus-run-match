import 'package:flutter/cupertino.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// 真实液态玻璃提示框（替代 `CupertinoAlertDialog`）。
Future<void> showGlassAlert(
  BuildContext context, {
  required String title,
  String? message,
  String actionLabel = '好',
}) {
  return GlassDialog.show<void>(
    context: context,
    title: title,
    message: message,
    actions: [
      GlassDialogAction(
        label: actionLabel,
        isPrimary: true,
        onPressed: () =>
            Navigator.of(context, rootNavigator: true).pop(),
      ),
    ],
  );
}

/// 真实液态玻璃二次确认框；确认返回 true，取消返回 false。
Future<bool?> showGlassConfirm(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = '确定',
  String cancelLabel = '取消',
  bool destructive = false,
}) {
  return GlassDialog.show<bool>(
    context: context,
    title: title,
    message: message,
    actions: [
      GlassDialogAction(
        label: cancelLabel,
        onPressed: () =>
            Navigator.of(context, rootNavigator: true).pop(false),
      ),
      GlassDialogAction(
        label: confirmLabel,
        isPrimary: !destructive,
        isDestructive: destructive,
        onPressed: () =>
            Navigator.of(context, rootNavigator: true).pop(true),
      ),
    ],
  );
}

/// 真实液态玻璃单选动作表（替代 `CupertinoActionSheet` 的小型动作表）。
/// 返回被点中的值；取消或点遮罩返回 null。
Future<T?> showGlassActionPicker<T>(
  BuildContext context, {
  required String title,
  String? message,
  required Map<String, T> options,
  String cancelLabel = '取消',
}) async {
  T? picked;
  await showGlassConfirmationDialog<void>(
    context: context,
    title: title,
    message: message,
    cancelLabel: cancelLabel,
    actions: [
      for (final entry in options.entries)
        GlassConfirmationDialogAction(
          label: entry.key,
          isPrimary: entry.value == true,
          onPressed: () => picked = entry.value,
        ),
    ],
  );
  return picked;
}