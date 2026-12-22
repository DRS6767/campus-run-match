import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../../core/widgets/tab_page_scaffold.dart';
import '../../location/data/location_service.dart';
import '../../room/data/lan_room_finder.dart';
import '../../room/data/room_repository.dart';
import '../../room/data/world_channel_service.dart';
import '../../run/application/run_list_controller.dart';
import '../application/campus_selection_controller.dart';
import 'campus_home_page.dart';
import 'location_page.dart';

/// 约跑 tab 的根：已确认校区 → 校区主页；否则 → 定位页。
///
/// 已确认后不会自动重新定位 / 弹确认 sheet；要换校区必须用户点「切换校区」。
class CampusRootPage extends StatefulWidget {
  const CampusRootPage({
    super.key,
    required this.controller,
    this.locationService,
    this.tileProvider,
    this.runController,
    this.roomRepository,
    this.nearbyRoomFinder,
    this.bleRoomFinder,
    this.worldChannel,
  });

  final CampusSelectionController controller;
  final LocationService? locationService;
  final TileProvider? tileProvider;
  final RunListController? runController;
  final RoomRepository? roomRepository;
  final NearbyRoomFinder? nearbyRoomFinder;
  final NearbyRoomFinder? bleRoomFinder;
  final WorldChannelService? worldChannel;

  @override
  State<CampusRootPage> createState() => _CampusRootPageState();
}

class _CampusRootPageState extends State<CampusRootPage> {
  @override
  void initState() {
    super.initState();
    widget.controller.ensureLoaded();
  }

  @override
  void didUpdateWidget(covariant CampusRootPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      widget.controller.ensureLoaded();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        if (!controller.isLoaded) {
          return const TabPageScaffold(
            title: '约跑',
            child: Center(child: CupertinoActivityIndicator()),
          );
        }
        final campus = controller.selectedCampus;
        if (campus != null) {
          return CampusHomePage(
            campus: campus,
            controller: controller,
            locationService: widget.locationService,
            tileProvider: widget.tileProvider,
            runController: widget.runController,
            roomRepository: widget.roomRepository,
            nearbyRoomFinder: widget.nearbyRoomFinder,
            bleRoomFinder: widget.bleRoomFinder,
            worldChannel: widget.worldChannel,
          );
        }
        return LocationPage(
          controller: controller,
          locationService: widget.locationService,
        );
      },
    );
  }
}
