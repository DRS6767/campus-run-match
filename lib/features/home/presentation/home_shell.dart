import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../../core/theme/appearance_controller.dart';
import '../../../core/widgets/app_glass_dock.dart';
import '../../../core/widgets/app_wallpaper.dart';
import '../../campus/application/campus_selection_controller.dart';
import '../../campus/data/campus_data_updater.dart';
import '../../campus/data/campus_remote_fetcher.dart';
import '../../campus/presentation/campus_root_page.dart';
import '../../location/data/location_service.dart';
import '../../room/data/default_room_repository.dart';
import '../../room/data/lan_room_finder.dart';
import '../../room/data/room_repository.dart';
import '../../room/data/world_channel_service.dart';
import '../../room/presentation/world_channel_scope.dart';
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
    this.worldChannel,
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
  final WorldChannelService? worldChannel;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  final Set<int> _visitedTabs = <int>{0};
  final Map<int, Widget> _cachedTabs = <int, Widget>{};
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
    final world = widget.worldChannel;
    if (world != null && !world.isRunning) {
      unawaited(world.start());
    }
  }

  @override
  void dispose() {
    if (_ownsController) _controller.dispose();
    if (_ownsRunController) _runController.dispose();
    super.dispose();
  }

  /// 已访问过的 tab 页面缓存同一个 widget 实例，切 tab 时跳过整棵子树重建；
  /// 未访问过的 tab 仍保持惰性创建，首次进入才构建。
  Widget _tabPage(int index) {
    if (index != 0 && !_visitedTabs.contains(index)) {
      return const SizedBox.shrink();
    }
    return _cachedTabs.putIfAbsent(index, () {
      return switch (index) {
        1 => RunListPage(
          controller: _runController,
          locationService: widget.locationService,
          tileProvider: widget.tileProvider,
        ),
        2 => SettingsPage(
          controller: _controller,
          locationService: widget.locationService,
          runController: _runController,
          roomRepository: _roomRepository,
          appearanceController: widget.appearanceController,
        ),
        _ => CampusRootPage(
          controller: _controller,
          locationService: widget.locationService,
          tileProvider: widget.tileProvider,
          runController: _runController,
          roomRepository: _roomRepository,
          nearbyRoomFinder: widget.nearbyRoomFinder,
          bleRoomFinder: widget.bleRoomFinder,
          worldChannel: widget.worldChannel,
        ),
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final scaffold = GlassScaffold(
      background: const AppWallpaper(),
      extendBody: true,
      bottomBarHeight: AppGlassDock.barHeight + AppGlassDock.bottomGap,
      bottomBar: AppGlassDock(
        selectedIndex: _tab,
        onSelected: (index) {
          if (index == _tab) return;
          setState(() {
            _tab = index;
            _visitedTabs.add(index);
          });
        },
        items: const <AppDockItem>[
          AppDockItem(
            icon: CupertinoIcons.location,
            iconKey: ValueKey('tab-run'),
            label: '约跑',
          ),
          AppDockItem(
            icon: CupertinoIcons.chart_bar,
            iconKey: ValueKey('tab-records'),
            label: '记录',
          ),
          AppDockItem(
            icon: CupertinoIcons.settings,
            iconKey: ValueKey('tab-settings'),
            label: '设置',
          ),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          for (var i = 0; i < 3; i++)
            TickerMode(
              key: ValueKey('home-tab-ticker-$i'),
              enabled: i == _tab,
              child: RepaintBoundary(
                key: ValueKey('home-tab-page-$i'),
                child: _tabPage(i),
              ),
            ),
        ],
      ),
    );
    final world = widget.worldChannel;
    if (world == null) return scaffold;
    return WorldChannelScope(controller: world, child: scaffold);
  }
}
