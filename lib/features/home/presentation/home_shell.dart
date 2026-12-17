import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/appearance_controller.dart';
import '../../campus/application/campus_selection_controller.dart';
import '../../campus/data/campus_data_updater.dart';
import '../../campus/data/campus_remote_fetcher.dart';
import '../../campus/presentation/campus_root_page.dart';
import '../../location/data/location_service.dart';
import '../../room/data/default_room_repository.dart';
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
    this.appearanceController,
  });

  /// 测试 / 假数据注入；默认自建并负责释放。
  final CampusSelectionController? campusController;
  final LocationService? locationService;
  final TileProvider? tileProvider;
  final RunListController? runController;
  final RoomRepository? roomRepository;
  final AppearanceController? appearanceController;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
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
    return CupertinoTabScaffold(
      tabBar: CupertinoTabBar(
        backgroundColor: c.bg,
        activeColor: c.accent,
        inactiveColor: c.textSecondary,
        border: Border(top: BorderSide(color: c.separator, width: 0.5)),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.location),
            label: '约跑',
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.chart_bar),
            label: '记录',
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.settings),
            label: '设置',
          ),
        ],
      ),
      tabBuilder: (context, index) => CupertinoTabView(
        builder: (context) => switch (index) {
          0 => CampusRootPage(
            controller: _controller,
            locationService: widget.locationService,
            tileProvider: widget.tileProvider,
            runController: _runController,
            roomRepository: _roomRepository,
          ),
          1 => RunListPage(
            controller: _runController,
            locationService: widget.locationService,
            tileProvider: widget.tileProvider,
          ),
          _ => SettingsPage(
            controller: _controller,
            locationService: widget.locationService,
            runController: _runController,
            roomRepository: _roomRepository,
            appearanceController: widget.appearanceController,
          ),
        },
      ),
    );
  }
}
