import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/routes/route_attempt_path.dart';
import 'package:magpie_monitor/routes/route_feed_parser.dart';
import 'package:magpie_monitor/routes/route_monitor_state.dart';

void main() {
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
            widget is Scrollable && widget.axisDirection == AxisDirection.right,
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
    },
  );
}
