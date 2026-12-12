import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/routes/route_attempt_path.dart';
import 'package:magpie_monitor/routes/route_feed_parser.dart';
import 'package:magpie_monitor/routes/route_monitor_state.dart';

void main() {
  const bird = ValueKey('route-bird');
  const held = ValueKey('route-held');

  testWidgets('an active packet waits for completion, not the first token', (
    tester,
  ) async {
    await _show(tester, 'attempt');
    await tester.pump(const Duration(milliseconds: 500));
    await _show(tester, 'responding');
    await tester.pump(const Duration(milliseconds: 1400));
    expect(find.byKey(bird), findsNothing);
    expect(find.byKey(held), findsOneWidget);
    await _show(tester, 'responding');
    expect(find.byKey(bird), findsNothing);
    await _show(tester, 'done');
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.byKey(bird), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byKey(bird), findsNothing);
    expect(find.byKey(held), findsNothing);
  });

  testWidgets('rapid attempts travel back to the gateway before retrying', (
    tester,
  ) async {
    await _show(tester, 'attempt');
    await tester.pump(const Duration(milliseconds: 80));
    await _show(tester, 'attempt', attempt: 2);
    await tester.pump(const Duration(milliseconds: 2250));
    expect(find.byKey(bird), findsOneWidget);
    expect(find.byKey(held), findsNothing);
    await tester.pump(const Duration(milliseconds: 1100));
    expect(find.byKey(held), findsOneWidget);
    await _show(tester, 'dropped', attempt: 2);
    expect(find.byKey(bird), findsNothing);
    expect(find.byKey(held), findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets(
    'a snapshot starts at the current upstream with no historical flight',
    (tester) async {
      await _show(tester, 'responding', snapshot: true);
      expect(find.byKey(bird), findsNothing);
      expect(find.byKey(held), findsOneWidget);
      await _show(tester, 'done', snapshot: true);
      expect(find.byKey(bird), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(bird), findsNothing);
    },
  );

  testWidgets(
    'fits a long route in a narrow viewport without horizontal scrolling',
    (tester) async {
      final attempts = [
        for (var attempt = 1; attempt <= 5; attempt++)
          RouteActivity(
            id: 'route-1',
            agent: 'Agent',
            provider: 'provider-$attempt',
            model: 'model-$attempt',
            phase: 'started',
            attempt: attempt,
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 280,
                child: RouteAttemptPath(
                  route: ObservedRoute(
                    current: attempts.last,
                    attempts: attempts,
                    startedFromSnapshot: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      final diagram = find.byKey(const ValueKey('route-wires'));
      expect(tester.getSize(diagram).width, lessThanOrEqualTo(280));
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.right,
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _show(
  WidgetTester tester,
  String phase, {
  int attempt = 1,
  bool snapshot = false,
}) async {
  final attempts = [
    for (var n = 1; n <= attempt; n++)
      RouteActivity(
        id: 'request',
        agent: 'ZCode',
        attempt: n,
        phase: n == attempt ? phase : 'attempt_done',
        failed: n != attempt,
        provider: 'provider-$n',
        model: 'model-$n',
      ),
  ];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 280,
            child: RouteAttemptPath(
              route: ObservedRoute(
                current: attempts.last,
                attempts: attempts,
                startedFromSnapshot: snapshot,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
