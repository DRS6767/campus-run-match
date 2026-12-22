import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'core/theme/app_theme.dart';
import 'core/theme/appearance_controller.dart';
import 'core/widgets/app_wallpaper.dart';
import 'features/campus/application/campus_selection_controller.dart';
import 'features/home/presentation/home_shell.dart';
import 'features/location/data/location_service.dart';
import 'features/profile/application/profile_controller.dart';
import 'features/profile/presentation/profile_setup_page.dart';
import 'features/room/data/lan_room_finder.dart';
import 'features/room/data/room_repository.dart';
import 'features/room/data/world_channel_service.dart';
import 'features/room/presentation/world_channel_scope.dart';
import 'features/run/application/run_list_controller.dart';

class CampusRunApp extends StatefulWidget {
  const CampusRunApp({
    super.key,
    this.campusController,
    this.locationService,
    this.tileProvider,
    this.runController,
    this.roomRepository,
    this.nearbyRoomFinder,
    this.bleRoomFinder,
    this.appearanceController,
    this.profileController,
    this.worldChannel,
  });

  /// 测试 / 假数据注入；正常启动为 null。
  final CampusSelectionController? campusController;
  final LocationService? locationService;
  final TileProvider? tileProvider;
  final RunListController? runController;
  final RoomRepository? roomRepository;
  final NearbyRoomFinder? nearbyRoomFinder;
  final NearbyRoomFinder? bleRoomFinder;
  final AppearanceController? appearanceController;

  /// 本机资料控制器；为 null 时读取本机 SharedPreferences（首次启动会进入引导）。
  final ProfileController? profileController;

  /// 测试 / 假传输注入；为 null 时使用真实 UDP 世界频道（启动 App 即自动加入）。
  final WorldChannelService? worldChannel;

  @override
  State<CampusRunApp> createState() => _CampusRunAppState();
}

class _CampusRunAppState extends State<CampusRunApp> {
  late final AppearanceController _appearance =
      widget.appearanceController ?? AppearanceController();
  late final bool _ownsAppearance = widget.appearanceController == null;
  late final ProfileController _profile =
      widget.profileController ?? ProfileController();
  late final bool _ownsProfile = widget.profileController == null;
  late final WorldChannelService _worldChannel =
      widget.worldChannel ?? WorldChannelService();
  late final bool _ownsWorldChannel = widget.worldChannel == null;

  @override
  void initState() {
    super.initState();
    _appearance.ensureLoaded();
    _profile.ensureLoaded();
    final injected = widget.worldChannel != null;
    final isFlutterTest = Platform.environment.containsKey('FLUTTER_TEST');
    if (injected || !isFlutterTest) {
      unawaited(_worldChannel.start());
    }
  }

  @override
  void dispose() {
    if (_ownsAppearance) _appearance.dispose();
    if (_ownsProfile) _profile.dispose();
    if (_ownsWorldChannel) _worldChannel.dispose();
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
                child: WorldChannelScope(
                  controller: _worldChannel,
                  child: LiquidGlassWidgets.wrap(
                    adaptiveQuality: true,
                    respectSystemAccessibility: true,
                    theme: const GlassThemeData.ios27(),
                    child: child ?? const SizedBox.shrink(),
                  ),
                ),
              ),
            );
          },
        );
      },
      home: ListenableBuilder(
        listenable: _profile,
        builder: (context, _) {
          if (!_profile.isLoaded) {
            return const GlassScaffold(
              background: AppWallpaper(),
              body: Center(
                child: GlassContainer(
                  shape: LiquidRoundedSuperellipse(borderRadius: 24),
                  padding: EdgeInsets.all(20),
                  child: CupertinoActivityIndicator(),
                ),
              ),
            );
          }
          if (!_profile.hasProfile) {
            return ProfileSetupPage(
              key: const ValueKey('profile-first-run'),
              controller: _profile,
              firstRun: true,
            );
          }
          return HomeShell(
            campusController: widget.campusController,
            locationService: widget.locationService,
            tileProvider: widget.tileProvider,
            runController: widget.runController,
            roomRepository: widget.roomRepository,
            nearbyRoomFinder: widget.nearbyRoomFinder,
            bleRoomFinder: widget.bleRoomFinder,
            appearanceController: _appearance,
            worldChannel: _worldChannel,
          );
        },
      ),
    );
  }
}
