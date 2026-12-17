import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';

import 'core/theme/app_theme.dart';
import 'core/theme/appearance_controller.dart';
import 'features/campus/application/campus_selection_controller.dart';
import 'features/home/presentation/home_shell.dart';
import 'features/location/data/location_service.dart';
import 'features/room/data/room_repository.dart';
import 'features/run/application/run_list_controller.dart';

class CampusRunApp extends StatefulWidget {
  const CampusRunApp({
    super.key,
    this.campusController,
    this.locationService,
    this.tileProvider,
    this.runController,
    this.roomRepository,
    this.appearanceController,
  });

  /// 测试 / 假数据注入；正常启动为 null。
  final CampusSelectionController? campusController;
  final LocationService? locationService;
  final TileProvider? tileProvider;
  final RunListController? runController;
  final RoomRepository? roomRepository;
  final AppearanceController? appearanceController;

  @override
  State<CampusRunApp> createState() => _CampusRunAppState();
}

class _CampusRunAppState extends State<CampusRunApp> {
  late final AppearanceController _appearance =
      widget.appearanceController ?? AppearanceController();
  late final bool _ownsAppearance = widget.appearanceController == null;

  @override
  void initState() {
    super.initState();
    _appearance.ensureLoaded();
  }

  @override
  void dispose() {
    if (_ownsAppearance) _appearance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoApp(
      title: '校园跑组团匹配软件',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      builder: (context, child) {
        return ListenableBuilder(
          listenable: _appearance,
          builder: (context, _) {
            final platform = MediaQuery.platformBrightnessOf(context);
            final brightness = _appearance.resolveBrightness(platform);
            final theme = brightness == Brightness.light
                ? AppTheme.light()
                : AppTheme.dark();
            return MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(platformBrightness: brightness),
              child: CupertinoTheme(
                data: theme,
                child: child ?? const SizedBox.shrink(),
              ),
            );
          },
        );
      },
      home: HomeShell(
        campusController: widget.campusController,
        locationService: widget.locationService,
        tileProvider: widget.tileProvider,
        runController: widget.runController,
        roomRepository: widget.roomRepository,
        appearanceController: _appearance,
      ),
    );
  }
}
