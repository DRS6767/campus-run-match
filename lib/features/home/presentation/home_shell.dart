import 'package:flutter/cupertino.dart';

import '../../../core/theme/app_tokens.dart';
import '../../campus/presentation/location_page.dart';
import '../../run/presentation/run_list_page.dart';
import '../../settings/presentation/settings_page.dart';

/// 底部三 tab 外壳：约跑 / 记录 / 设置。
class HomeShell extends StatelessWidget {
  const HomeShell({super.key});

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
          0 => const LocationPage(),
          1 => const RunListPage(),
          _ => const SettingsPage(),
        },
      ),
    );
  }
}