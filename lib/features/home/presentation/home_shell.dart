import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/appearance_controller.dart';
import '../../../core/widgets/app_wallpaper.dart';
import '../../campus/application/campus_selection_controller.dart';
import '../../campus/data/campus_data_updater.dart';
import '../../campus/data/campus_remote_fetcher.dart';
import '../../campus/presentation/campus_root_page.dart';
import '../../location/data/location_service.dart';
import '../../room/data/default_room_repository.dart';
import '../../room/data/lan_room_finder.dart';
import '../../room/data/room_repository.dart';
import '../../run/application/run_list_controller.dart';
import '../../run/presentation/run_list_page.dart';
import '../../settings/presentation/settings_page.dart';

/// 底部三 tab 外壳：约跑 / 记录 / 设置。
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    this.campusController,
    this.locationService,
    this.tileProvider,
    this.runController,
    this.roomRepository,
    this.nearbyRoomFinder,
    this.bleRoomFinder,
    this.appearanceController,
  });

  /// 测试 / 假数据注入；默认自建并负责释放。
  final CampusSelectionController? campusController;
  final LocationService? locationService;
  final TileProvider? tileProvider;
  final RunListController? runController;
  final RoomRepository? roomRepository;
  final NearbyRoomFinder? nearbyRoomFinder;
  final NearbyRoomFinder? bleRoomFinder;
  final AppearanceController? appearanceController;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  final Set<int> _visitedTabs = <int>{0};
  late final CampusSelectionController _controller =
      widget.campusController ??
      CampusSelectionController(
        updater: const CampusDataUpdater(fetcher: HttpCampusRemoteFetcher()),
      );
  late final bool _ownsController = widget.campusController == null;
  late final RunListController _runController =
      widget.runController ?? RunListController();
  late final bool _ownsRunController = widget.runController == null;
  late final RoomRepository _roomRepository =
      widget.roomRepository ?? createDefaultRoomRepository();

  @override
  void initState() {
    super.initState();
    _controller.ensureLoaded();
  }

  @override
  void dispose() {
    if (_ownsController) _controller.dispose();
    if (_ownsRunController) _runController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return GlassScaffold(
      background: const AppWallpaper(),
      extendBody: true,
      contentAwareBrightness: true,
      bottomBar: GlassTabBar.bottom(
        selectedIndex: _tab,
        onTabSelected: (index) {
          setState(() {
            _tab = index;
            _visitedTabs.add(index);
          });
        },
        selectedIconColor: c.accent,
        unselectedIconColor: c.textSecondary,
        selectedLabelColor: c.accent,
        unselectedLabelColor: c.textSecondary,
        tabs: const [
          GlassTab(
            icon: KeyedSubtree(
              key: ValueKey('tab-run'),
              child: Icon(CupertinoIcons.location),
            ),
            label: '约跑',
          ),
          GlassTab(
            icon: KeyedSubtree(
              key: ValueKey('tab-records'),
              child: Icon(CupertinoIcons.chart_bar),
            ),
            label: '记录',
          ),
          GlassTab(
            icon: KeyedSubtree(
              key: ValueKey('tab-settings'),
              child: Icon(CupertinoIcons.settings),
            ),
            label: '设置',
          ),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          CampusRootPage(
            controller: _controller,
            locationService: widget.locationService,
            tileProvider: widget.tileProvider,
            runController: _runController,
            roomRepository: _roomRepository,
            nearbyRoomFinder: widget.nearbyRoomFinder,
            bleRoomFinder: widget.bleRoomFinder,
          ),
          if (_visitedTabs.contains(1))
            RunListPage(
              controller: _runController,
              locationService: widget.locationService,
              tileProvider: widget.tileProvider,
            )
          else
            const SizedBox.shrink(),
          if (_visitedTabs.contains(2))
            SettingsPage(
              controller: _controller,
              locationService: widget.locationService,
              runController: _runController,
              roomRepository: _roomRepository,
              appearanceController: widget.appearanceController,
            )
          else
            const SizedBox.shrink(),
        ],
      ),
    );
  }
}
