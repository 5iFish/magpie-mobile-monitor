import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/routes/route_feed_parser.dart';
import 'package:magpie_monitor/routes/route_monitor_state.dart';

void main() {
  final firstTime = DateTime.utc(2026, 12, 10, 10);
  final secondTime = firstTime.add(const Duration(seconds: 15));

  test('a request awaiting its first provider has zero attempts', () {
    var state = RouteMonitorState.empty();
    for (final n in [0, 1]) {
      state = state.applyMessage(
        RouteChanged(
          cursor: 'e:$n',
          kind: 'route_changed',
          active: 1,
          route: RouteActivity(
            id: 'r',
            agent: 'Codex',
            attempt: n,
            phase: n == 0 ? 'started' : 'attempt',
          ),
        ),
        observedAt: firstTime,
      );
      expect(state.activeRoutes['r']!.attempts.length, n);
    }
  });

  test(
    'marks routes restored from a snapshot as a mid-request observation',
    () {
      final state = RouteMonitorState.empty().applySnapshot(
        RouteSnapshot(
          cursor: 'boot:12',
          active: 1,
          routes: [
            const RouteActivity(
              id: 'r1',
              agent: 'Claude Code',
              provider: 'anthropic',
              model: 'sonnet',
              attempt: 2,
              phase: 'responding',
              ttftMilliseconds: 510,
            ),
          ],
        ),
        observedAt: firstTime,
      );

      final route = state.activeRoutes['r1']!;
      expect(route.startedFromSnapshot, isTrue);
      expect(route.attempts, hasLength(1));
      expect(route.current.attempt, 2);
      expect(state.cursor, 'boot:12');
    },
  );

  test(
    'keeps same-provider retries separate and ignores duplicate cursors',
    () {
      var state = RouteMonitorState.empty();
      state = state.applyMessage(
        const RouteChanged(
          cursor: 'boot:1',
          kind: 'attempt_started',
          active: 1,
          route: RouteActivity(
            id: 'r2',
            agent: 'Codex',
            provider: 'openai',
            model: 'gpt-6',
            attempt: 1,
            phase: 'attempt',
            status: 429,
            fallback: true,
            failed: true,
          ),
        ),
        observedAt: firstTime,
      );
      state = state.applyMessage(
        const RouteChanged(
          cursor: 'boot:2',
          kind: 'first_content',
          active: 1,
          route: RouteActivity(
            id: 'r2',
            agent: 'Codex',
            provider: 'openai',
            model: 'gpt-6',
            attempt: 2,
            phase: 'responding',
            ttftMilliseconds: 300,
          ),
        ),
        observedAt: secondTime,
      );
      final duplicate = state.applyMessage(
        const RouteChanged(
          cursor: 'boot:2',
          kind: 'request_finished',
          active: 0,
          route: RouteActivity(
            id: 'r2',
            agent: 'Codex',
            attempt: 2,
            phase: 'done',
          ),
        ),
        observedAt: secondTime.add(const Duration(seconds: 1)),
      );

      final route = duplicate.activeRoutes['r2']!;
      expect(route.attempts, hasLength(2));
      expect(route.attempts.first.status, 429);
      expect(route.attempts.last.ttftMilliseconds, 300);
      expect(duplicate.activeCount, 1);
      expect(duplicate.recentRoutes, isEmpty);
      expect(duplicate.lastHealthyAt, secondTime);
    },
  );

  test('keeps the first phone observation time for each attempt', () {
    final started = RouteMonitorState.empty().applyMessage(
      const RouteChanged(
        cursor: 'boot:1',
        kind: 'attempt_started',
        active: 1,
        route: RouteActivity(
          id: 'r4',
          agent: 'Codex',
          attempt: 1,
          phase: 'attempt',
        ),
      ),
      observedAt: firstTime,
    );
    final responding = started.applyMessage(
      const RouteChanged(
        cursor: 'boot:2',
        kind: 'first_content',
        active: 1,
        route: RouteActivity(
          id: 'r4',
          agent: 'Codex',
          attempt: 1,
          phase: 'responding',
        ),
      ),
      observedAt: secondTime,
    );

    expect(responding.activeRoutes['r4']!.observations[1], firstTime);
  });

  test(
    'round-trips active and recent routes through the local snapshot format',
    () {
      var state = RouteMonitorState.empty().applyMessage(
        const RouteChanged(
          cursor: 'boot:1',
          kind: 'attempt_started',
          active: 1,
          route: RouteActivity(
            id: 'active-route',
            agent: 'Codex',
            provider: 'openai',
            model: 'gpt-6',
            attempt: 1,
            phase: 'attempt',
            status: 429,
            failed: true,
          ),
        ),
        observedAt: firstTime,
      );
      state = state.applyMessage(
        const RouteChanged(
          cursor: 'boot:2',
          kind: 'request_finished',
          active: 0,
          route: RouteActivity(
            id: 'finished-route',
            agent: 'Claude Code',
            attempt: 2,
            phase: 'done',
            ttftMilliseconds: 420,
          ),
        ),
        observedAt: secondTime,
      );

      final restored = RouteMonitorState.decode(state.encode());

      expect(restored.cursor, 'boot:2');
      expect(
        restored.activeRoutes['active-route']!.attempts.single.status,
        429,
      );
      expect(restored.activeRoutes['active-route']!.observations[1], firstTime);
      expect(restored.recentRoutes.single.current.id, 'finished-route');
      expect(restored.recentRoutes.single.current.ttftMilliseconds, 420);
      expect(restored.lastHealthyAt, secondTime);
    },
  );

  test('rejects a cached health timestamp with the wrong type', () {
    const cache = '''
      {
        "schemaVersion": 1,
        "activeRoutes": [],
        "recentRoutes": [],
        "activeCount": 0,
        "cursor": "",
        "lastHealthyAt": 42,
        "seenCursors": []
      }
    ''';

    expect(() => RouteMonitorState.decode(cache), throwsFormatException);
  });

  test('heartbeats update health without creating route steps', () {
    final state = RouteMonitorState.empty().applyMessage(
      const RouteHeartbeat(),
      observedAt: firstTime,
    );

    expect(state.activeRoutes, isEmpty);
    expect(state.recentRoutes, isEmpty);
    expect(state.activeCount, 0);
    expect(state.lastHealthyAt, firstTime);
  });

  test('moves completed and dropped routes to recent without calling a drop a failure', () {
    var state = RouteMonitorState.empty().applyMessage(
      const RouteChanged(
        cursor: 'boot:1',
        kind: 'attempt_started',
        active: 2,
        route: RouteActivity(
          id: 'r3',
          agent: 'Claude Code',
          attempt: 1,
          phase: 'attempt',
        ),
      ),
      observedAt: firstTime,
    );
    state = state.applyMessage(
      const RouteChanged(
        cursor: 'boot:2',
        kind: 'request_dropped',
        active: 1,
        route: RouteActivity(
          id: 'r3',
          agent: 'Claude Code',
          attempt: 1,
          phase: 'dropped',
          failed: true,
        ),
      ),
      observedAt: secondTime,
    );

    expect(state.activeRoutes, isEmpty);
    expect(state.activeCount, 1);
    expect(state.recentRoutes.single.interrupted, isTrue);
    expect(state.recentRoutes.single.failed, isFalse);
  });
}
