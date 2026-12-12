import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/app_theme.dart';
import 'package:magpie_monitor/routes/route_detail_page.dart';
import 'package:magpie_monitor/routes/route_feed_parser.dart';
import 'package:magpie_monitor/routes/route_monitor_state.dart';
import 'package:magpie_monitor/usage/usage_models.dart';

void main() {
  testWidgets(
    'shows a Web-style path from the agent through observed attempts',
    (tester) async {
      final route = _twoAttempts();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildMagpieTheme(Brightness.light),
          home: RouteDetailPage(
            routeId: route.id,
            state: _stateWith(route),
            ledgerRows: const [],
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Agent'), findsOneWidget);
      expect(find.text('Magpie'), findsOneWidget);
      expect(find.text('第 1 次尝试'), findsOneWidget);
      expect(find.text('第 2 次尝试'), findsOneWidget);
      expect(find.textContaining('已回退'), findsOneWidget);
      expect(find.textContaining('响应中'), findsOneWidget);
      expect(find.textContaining('HTTP 503'), findsOneWidget);
      expect(find.textContaining('OpenAI'), findsOneWidget);
      expect(find.textContaining('GPT-6'), findsOneWidget);

      expect(
        tester.getTopLeft(find.text('Agent')).dx,
        lessThan(tester.getTopLeft(find.text('Magpie')).dx),
      );
      expect(
        tester.getTopLeft(find.text('Magpie')).dx,
        lessThan(tester.getTopLeft(find.text('第 1 次尝试')).dx),
      );
      final first = tester.getTopLeft(find.text('第 1 次尝试'));
      final second = tester.getTopLeft(find.text('第 2 次尝试'));
      expect(first.dx, second.dx);
      expect(first.dy, lessThan(second.dy));
      expect(find.byKey(const ValueKey('route-bird')), findsOneWidget);
      expect(find.byType(AnimatedSize), findsWidgets);
      expect(find.byType(AnimatedSwitcher), findsWidgets);
      expect(find.text('候选模型'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('uses zero-duration route transitions when motion is disabled', (
    tester,
  ) async {
    final route = _twoAttempts();
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          theme: buildMagpieTheme(Brightness.light),
          home: RouteDetailPage(
            routeId: route.id,
            state: _stateWith(route),
            ledgerRows: const [],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('route-bird')), findsOneWidget);
    expect(find.byType(AnimatedSwitcher), findsWidgets);
    expect(find.byType(AnimatedSize), findsWidgets);
    expect(
      tester
          .widgetList<AnimatedSwitcher>(find.byType(AnimatedSwitcher))
          .every((widget) => widget.duration == Duration.zero),
      isTrue,
    );
    expect(
      tester
          .widgetList<AnimatedSize>(find.byType(AnimatedSize))
          .every((widget) => widget.duration == Duration.zero),
      isTrue,
    );
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('keeps a completed route static without a bird flight', (
    tester,
  ) async {
    final done = _twoAttempts();
    final route = RouteActivity(
      id: done.id,
      agent: done.agent,
      attempt: done.attempt,
      phase: 'done',
      provider: done.provider,
      model: done.model,
      fallback: done.fallback,
      status: 200,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: RouteDetailPage(
          routeId: route.id,
          state: _stateWith(route),
          ledgerRows: const [],
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('route-bird')), findsNothing);
    expect(find.text('完成'), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets(
    'fits the route path in a narrow viewport without horizontal scrolling',
    (tester) async {
      final route = _twoAttempts();
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 260,
            child: RouteDetailPage(
              routeId: route.id,
              state: _stateWith(route),
              ledgerRows: const [],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.right,
        ),
        findsNothing,
      );
    },
  );

  testWidgets('moves one bird on a phase change, not on a heartbeat', (
    tester,
  ) async {
    final responding = _twoAttempts();
    var state = _stateWith(responding);
    Future<void> show() => tester.pumpWidget(
      MaterialApp(
        home: RouteDetailPage(
          routeId: responding.id,
          state: state,
          ledgerRows: const [],
        ),
      ),
    );
    final bird = find.byKey(const ValueKey('route-bird'));
    await show();
    await tester.pump(const Duration(milliseconds: 60));
    expect(bird, findsOneWidget);
    state = state.applyMessage(
      RouteChanged(
        cursor: '3',
        kind: 'request_finished',
        active: 0,
        route: const RouteActivity(
          id: 'route1',
          agent: 'codex',
          attempt: 2,
          phase: 'done',
          provider: 'OpenAI',
          model: 'GPT-6',
          status: 200,
          fallback: true,
        ),
      ),
      observedAt: DateTime.utc(2026, 12, 11, 10, 0, 5),
    );
    await show();
    await tester.pump(const Duration(milliseconds: 60));
    expect(bird, findsOneWidget);
    await tester.pumpAndSettle();
    expect(bird, findsNothing);
    expect(find.text('完成'), findsOneWidget);
    state = state.applyMessage(
      const RouteHeartbeat(),
      observedAt: DateTime.utc(2026, 12, 11, 10, 0, 20),
    );
    await show();
    expect(bird, findsNothing);
  });

  testWidgets(
    'a dropped snapshot stays interrupted and does not invent missing attempts',
    (tester) async {
      const observed = RouteActivity(
        id: 'x',
        agent: 'codex',
        attempt: 3,
        phase: 'responding',
        provider: 'p',
        model: 'm',
      );
      final at = DateTime.utc(2026, 12, 11);
      final state = RouteMonitorState.empty()
          .applySnapshot(
            const RouteSnapshot(cursor: 's1', active: 1, routes: [observed]),
            observedAt: at,
          )
          .applyMessage(
            const RouteChanged(
              cursor: 's2',
              kind: 'request_dropped',
              active: 0,
              route: RouteActivity(
                id: 'x',
                agent: 'codex',
                attempt: 3,
                phase: 'dropped',
                provider: 'p',
                model: 'm',
              ),
            ),
            observedAt: at,
          );
      await tester.pumpWidget(
        MaterialApp(
          home: RouteDetailPage(
            routeId: 'x',
            state: state,
            ledgerRows: const [],
          ),
        ),
      );
      expect(find.text('从这次快照开始'), findsOneWidget);
      expect(find.text('跟踪中断'), findsOneWidget);
      expect(find.text('第 3 次尝试'), findsOneWidget);
      expect(find.text('第 1 次尝试'), findsNothing);
      expect(find.text('失败'), findsNothing);
    },
  );

  testWidgets('describes an idle route without inventing an upstream attempt', (
    tester,
  ) async {
    final route = RouteActivity(
      id: 'idle1',
      agent: 'codex',
      attempt: 0,
      phase: 'started',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMagpieTheme(Brightness.dark),
        home: RouteDetailPage(
          routeId: route.id,
          state: _stateWith(route),
          ledgerRows: const [],
        ),
      ),
    );
    await tester.pump();

    expect(find.text('等待首次尝试'), findsOneWidget);
    expect(find.text('Magpie'), findsOneWidget);
    expect(find.text('第 1 次尝试'), findsNothing);
    expect(find.text('从这次快照开始'), findsNothing);
  });

  testWidgets('formats settled token breakdown on route detail page', (
    tester,
  ) async {
    final route = _twoAttempts();
    final routeNumber = int.parse(route.id, radix: 36);
    final row = UsageLedgerRow(
      id: 'l1',
      seq: 1,
      routeId: routeNumber,
      time: DateTime.utc(2026, 12, 11, 10, 0, 5),
      agent: 'codex',
      provider: 'openai',
      model: 'GPT-6',
      input: 1200,
      output: 345,
      cacheRead: 500,
      cacheWrite: 0,
      status: 200,
      failed: false,
      origin: 'gateway',
      providerName: 'OpenAI',
      agentName: 'Codex',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMagpieTheme(Brightness.dark),
        home: RouteDetailPage(
          routeId: route.id,
          state: _stateWith(route),
          ledgerRows: [row],
        ),
      ),
    );
    await tester.pump();

    expect(find.text('2,045 Token'), findsNWidgets(2));
    expect(find.textContaining('1,200'), findsOneWidget);
    expect(find.textContaining('345'), findsOneWidget);
    expect(find.textContaining('500'), findsOneWidget);
  });
}

RouteActivity _twoAttempts() {
  return const RouteActivity(
    id: 'route1',
    agent: 'codex',
    attempt: 2,
    phase: 'responding',
    provider: 'OpenAI',
    model: 'GPT-6',
    fallback: true,
    status: 200,
    ttftMilliseconds: 1200,
  );
}

RouteMonitorState _stateWith(RouteActivity route) {
  if (route.attempt == 0) {
    return RouteMonitorState.empty().applyMessage(
      RouteChanged(
        cursor: 'idle',
        kind: 'route_changed',
        active: 1,
        route: route,
      ),
      observedAt: DateTime.utc(2026, 12, 11, 10),
    );
  }
  final first = RouteActivity(
    id: route.id,
    agent: route.agent,
    attempt: 1,
    phase: 'attempt_done',
    provider: 'anthropic',
    model: 'claude-sonnet',
    status: 503,
    failed: true,
  );
  final last = RouteActivity(
    id: route.id,
    agent: route.agent,
    attempt: 2,
    phase: route.phase,
    provider: route.provider,
    model: route.model,
    fallback: true,
    status: route.status,
    ttftMilliseconds: route.ttftMilliseconds,
  );
  return RouteMonitorState.empty()
      .applyMessage(
        RouteChanged(
          cursor: '1',
          kind: 'route_changed',
          active: 1,
          route: first,
        ),
        observedAt: DateTime.utc(2026, 12, 11, 10),
      )
      .applyMessage(
        RouteChanged(
          cursor: '2',
          kind: 'route_changed',
          active: route.phase == 'done' || route.phase == 'dropped' ? 0 : 1,
          route: last,
        ),
        observedAt: DateTime.utc(2026, 12, 11, 10, 0, 3),
      );
}
