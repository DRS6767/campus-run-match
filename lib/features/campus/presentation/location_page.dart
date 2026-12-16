import 'package:flutter/cupertino.dart';

import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/next_stage_dialog.dart';
import '../../../core/widgets/tab_page_scaffold.dart';

/// 约跑 tab · 定位页（M1 只有未定位空状态，定位在 M3 接入）。
class LocationPage extends StatelessWidget {
  const LocationPage({super.key});

  @override
  Widget build(BuildContext context) {
    return TabPageScaffold(
      title: '约跑',
      child: EmptyState(
        icon: CupertinoIcons.location,
        title: '还没有定位',
        primaryLabel: '获取定位',
        onPrimary: () => showNextStageDialog(context, '定位与校区候选'),
      ),
    );
  }
}