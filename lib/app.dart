import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';

import 'core/theme/app_theme.dart';
import 'features/campus/application/campus_selection_controller.dart';
import 'features/home/presentation/home_shell.dart';
import 'features/location/data/location_service.dart';
import 'features/room/data/room_repository.dart';
import 'features/run/application/run_list_controller.dart';

class CampusRunApp extends StatelessWidget {
  const CampusRunApp({
    super.key,
    this.campusController,
    this.locationService,
    this.tileProvider,
    this.runController,
    this.roomRepository,
  });

  /// 测试 / 假数据注入；正常启动为 null。
  final CampusSelectionController? campusController;
  final LocationService? locationService;
  final TileProvider? tileProvider;
  final RunListController? runController;
  final RoomRepository? roomRepository;

  @override
  Widget build(BuildContext context) {
    return CupertinoApp(
      title: '校园跑组团匹配软件',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      builder: (context, child) {
        final brightness = MediaQuery.platformBrightnessOf(context);
        return CupertinoTheme(
          data: brightness == Brightness.dark
              ? AppTheme.dark()
              : AppTheme.light(),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: HomeShell(
        campusController: campusController,
        locationService: locationService,
        tileProvider: tileProvider,
        runController: runController,
        roomRepository: roomRepository,
      ),
    );
  }
}
