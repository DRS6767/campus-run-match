import 'dart:async';

import 'package:campus_run_match/core/theme/app_theme.dart';
import 'package:campus_run_match/core/widgets/secondary_button.dart';
import 'package:campus_run_match/features/run/data/run_summary_sharer.dart';
import 'package:campus_run_match/features/run/domain/run_session.dart';
import 'package:campus_run_match/features/run/domain/run_summary.dart';
import 'package:campus_run_match/features/run/presentation/run_detail_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';

RunSession _session({List<RunSplit> splits = const []}) {
  final start = DateTime(2026, 12, 17, 8, 30);
  return RunSession(
    id: 'run_secret_id',
    startedAt: start,
    endedAt: start.add(const Duration(seconds: 900)),
    distanceM: 2500,
    durationS: 900,
    avgPaceSPerKm: 360,
    points: const [],
    splits: splits,
  );
}

class _FakeSummarySharer implements RunSummarySharer {
  _FakeSummarySharer({this.throws = false});

  final bool throws;
  final List<({String text, String subject, Rect? origin})> calls = [];

  @override
  Future<void> share({
    required String text,
    required String subject,
    Rect? sharePositionOrigin,
  }) async {
    calls.add((text: text, subject: subject, origin: sharePositionOrigin));
    if (throws) throw StateError('share failed');
  }
}

class _PendingSummarySharer implements RunSummarySharer {
  _PendingSummarySharer(this.completer);

  final Completer<void> completer;

  @override
  Future<void> share({
    required String text,
    required String subject,
    Rect? sharePositionOrigin,
  }) => completer.future;
}

Future<void> _pumpDetail(
  WidgetTester tester,
  RunSession session,
  RunSummarySharer sharer,
) async {
  await tester.pumpWidget(
    CupertinoApp(
      theme: AppTheme.light(),
      home: RunDetailPage(session: session, summarySharer: sharer),
    ),
  );
  await tester.pumpAndSettle();
  await tester.drag(find.byType(ListView), const Offset(0, -500));
  await tester.pumpAndSettle();
}

void main() {
  test('跑步摘要文字包含汇总与分段，不含轨迹坐标和内部 ID', () {
    final text = buildRunSummaryText(
      _session(
        splits: const [
          RunSplit(index: 1, durationS: 300),
          RunSplit(index: 2, durationS: 330),
        ],
      ),
    );
    expect(text, contains('日期：2026年12月17日 08:30'));
    expect(text, contains('距离：2.50 km'));
    expect(text, contains('时长：15:00'));
    expect(text, contains('平均配速：6\'00"'));
    expect(text, contains('公里分段：'));
    expect(text, contains('第 1 公里：5\'00"'));
    expect(text, contains('第 2 公里：5\'30"'));
    expect(text, contains('来自「校园跑组团匹配」'));
    expect(text, isNot(contains('run_secret_id')));
    expect(text, isNot(contains('轨迹点')));
    expect(text, isNot(contains('23.')));
    expect(text, isNot(contains('113.')));

    final noSplits = buildRunSummaryText(_session());
    expect(noSplits, isNot(contains('公里分段')));
  });

  test('ShareRunSummarySharer 传递文字、主题与分享锚点', () async {
    ShareParams? captured;
    final sharer = ShareRunSummarySharer(
      shareInvoker: (params) async => captured = params,
    );
    await sharer.share(
      text: '跑步摘要',
      subject: '校园跑记录',
      sharePositionOrigin: const Rect.fromLTWH(0, 0, 120, 44),
    );
    expect(captured?.text, '跑步摘要');
    expect(captured?.subject, '校园跑记录');
    expect(captured?.sharePositionOrigin, const Rect.fromLTWH(0, 0, 120, 44));
    expect(captured?.files, isNull);
  });

  testWidgets('详情页可分享文字摘要，成功后显示提示', (tester) async {
    final sharer = _FakeSummarySharer();
    await _pumpDetail(
      tester,
      _session(splits: const [RunSplit(index: 1, durationS: 300)]),
      sharer,
    );
    final button = find.byKey(const ValueKey('share-run-summary'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(sharer.calls, hasLength(1));
    expect(sharer.calls.single.text, contains('距离：2.50 km'));
    expect(sharer.calls.single.text, contains('第 1 公里：5\'00"'));
    expect(sharer.calls.single.subject, contains('2026年12月17日 08:30'));
    expect(sharer.calls.single.origin, isNotNull);
    expect(find.byKey(const ValueKey('run-summary-hint')), findsOneWidget);
    expect(find.text('已生成跑步摘要文字，可通过系统分享发送。'), findsOneWidget);
  });

  testWidgets('无轨迹也可分享摘要；失败提示可重试', (tester) async {
    final sharer = _FakeSummarySharer(throws: true);
    await _pumpDetail(tester, _session(), sharer);
    final button = find.byKey(const ValueKey('share-run-summary'));
    await tester.ensureVisible(button);
    expect(tester.widget<SecondaryButton>(button).onPressed, isNotNull);
    expect(
      find.text('只分享文字摘要（日期 / 距离 / 时长 / 配速 / 分段），不含轨迹坐标。'),
      findsOneWidget,
    );

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('run-summary-error')), findsOneWidget);
    expect(find.text('分享失败，请重试。'), findsOneWidget);

    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(sharer.calls, hasLength(2));
    expect(find.byKey(const ValueKey('run-summary-hint')), findsNothing);
  });

  testWidgets('分享中局部重建不重建上方汇总与公里分段', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final completer = Completer<void>();
    final session = _session(
      splits: const [RunSplit(index: 1, durationS: 300)],
    );
    await tester.pumpWidget(
      CupertinoApp(
        theme: AppTheme.light(),
        home: RunDetailPage(
          session: session,
          summarySharer: _PendingSummarySharer(completer),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final distanceBefore = tester.widget<Text>(
      find.byKey(const ValueKey('run-detail-distance')),
    );
    final splitBefore = tester.widget(
      find.byKey(const ValueKey('run-split-1')),
    );
    final button = find.byKey(const ValueKey('share-run-summary'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();

    expect(find.text('处理中…'), findsOneWidget);
    expect(
      identical(
        distanceBefore,
        tester.widget<Text>(find.byKey(const ValueKey('run-detail-distance'))),
      ),
      isTrue,
    );
    expect(
      identical(
        splitBefore,
        tester.widget(find.byKey(const ValueKey('run-split-1'))),
      ),
      isTrue,
    );

    completer.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('run-summary-hint')), findsOneWidget);
  });
}
