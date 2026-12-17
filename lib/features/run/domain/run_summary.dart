import 'run_session.dart';

/// 生成可发到聊天里的跑步摘要文字：只含汇总与分段，不含轨迹坐标与内部 ID。
String buildRunSummaryText(RunSession session) {
  final local = session.startedAt.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  final dateText =
      '${local.year}年${local.month}月${local.day}日 '
      '${two(local.hour)}:${two(local.minute)}';
  final lines = <String>[
    '【校园跑记录】',
    '日期：$dateText',
    '距离：${session.formattedDistance}',
    '时长：${session.formattedDuration}',
    '平均配速：${session.formattedPace}',
    if (session.splits.isNotEmpty) ...[
      '公里分段：',
      for (final split in session.splits)
        '第 ${split.index} 公里：${formatRunPace(split.durationS.toDouble())}',
    ],
    '来自「校园跑组团匹配」',
  ];
  return lines.join('\n');
}
