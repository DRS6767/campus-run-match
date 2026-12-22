import 'package:flutter/widgets.dart';

import '../data/world_channel_service.dart';

/// 把 App 级世界频道服务注入全路由树（含 Navigator 推入的详情页）。
class WorldChannelScope extends InheritedWidget {
  const WorldChannelScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final WorldChannelService controller;

  static WorldChannelService? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<WorldChannelScope>()?.controller;

  @override
  bool updateShouldNotify(WorldChannelScope oldWidget) =>
      oldWidget.controller != controller;
}
