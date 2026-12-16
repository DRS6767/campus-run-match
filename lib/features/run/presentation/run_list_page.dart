import 'package:flutter/cupertino.dart';

import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/next_stage_dialog.dart';
import '../../../core/widgets/tab_page_scaffold.dart';

/// 记录 tab · 跑步记录列表（M1 只有空状态，记录在 M6 接入）。
class RunListPage extends StatelessWidget {
  const RunListPage({super.key});

  @override
  Widget build(BuildContext context) {
    return TabPageScaffold(
      title: '记录',
      child: EmptyState(
        icon: CupertinoIcons.chart_bar,
        title: '还没有跑步记录',
        primaryLabel: '开始一次跑步',
        onPrimary: () => showNextStageDialog(context, '跑步记录'),
      ),
    );
  }
}