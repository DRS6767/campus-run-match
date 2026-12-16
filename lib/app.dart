import 'package:flutter/cupertino.dart';

import 'core/theme/app_theme.dart';
import 'features/home/presentation/home_shell.dart';

class CampusRunApp extends StatelessWidget {
  const CampusRunApp({super.key});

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
      home: const HomeShell(),
    );
  }
}