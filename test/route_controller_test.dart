import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/connections/remote_instance.dart';
import 'package:magpie_monitor/routes/route_feed.dart';
import 'package:magpie_monitor/routes/route_feed_parser.dart';
import 'package:magpie_monitor/routes/route_monitor_controller.dart';

void main() {
  test(
    'keeps controller status stale and synchronizing after stream failure',
    () async {
      final feed = _FakeRouteFeed();
      final now = DateTime.utc(2026, 12, 16, 10, 20);
      feed.snapshots['a'] = [
        const RouteSnapshot(cursor: 'boot:1', active: 0, routes: []),
      ];
      feed.connections['a'] = [
        RouteFeedConnection(
          statusCode: 200,
          messages: Stream<RouteFeedMessage>.error(
            StateError('fixture disconnect'),
          ),
        ),
      ];
      final backoffStarted = Completer<void>();
      final releaseBackoff = Completer<void>();
      final controller = RouteMonitorController(
        feed: feed,
        clock: () => now,
        delay: (_) {
          if (!backoffStarted.isCompleted) backoffStarted.complete();
          return releaseBackoff.future;
        },
      );
      addTearDown(() async {
        controller.setForeground(false);
        if (!releaseBackoff.isCompleted) releaseBackoff.complete();
        controller.dispose();
        await feed.close();
      });

      controller.select(_instance('a'));
      await backoffStarted.future.timeout(const Duration(seconds: 2));

      expect(controller.isStale, isTrue);
      expect(controller.isSynchronizing, isTrue);
      expect(controller.lastSuccessfulReadAt, now);
      expect(controller.connectionIssue, isA<StateError>());
    },
  );

  test('discards a slow response after the selected gateway changes', () async {
    final feed = _FakeRouteFeed();
    final slowA = Completer<RouteSnapshot>();
    feed.slowSnapshots['a'] = slowA;
    feed.snapshots['b'] = [
      const RouteSnapshot(
        cursor: 'b:1',
        active: 1,
        routes: [
          RouteActivity(
            id: 'route-b',
            agent: 'Codex',
            attempt: 1,
            phase: 'responding',
          ),
        ],
      ),
    ];
    feed.connections['b'] = [_openConnection()];
    final controller = RouteMonitorController(feed: feed);
    final aStarted = Completer<void>();
    final bApplied = Completer<void>();
    controller.addListener(() {
      if (controller.selectedInstance?.id == 'a' && !aStarted.isCompleted) {
        aStarted.complete();
      }
      if (controller.selectedInstance?.id == 'b' &&
          controller.state.activeRoutes.containsKey('route-b') &&
          !bApplied.isCompleted) {
        bApplied.complete();
      }
    });
    addTearDown(() async {
      controller.setForeground(false);
      controller.dispose();
      await feed.close();
    });

    controller.select(_instance('a'));
    await aStarted.future;
    controller.select(_instance('b'));
    await bApplied.future.timeout(const Duration(seconds: 2));
    slowA.complete(
      const RouteSnapshot(
        cursor: 'a:1',
        active: 1,
        routes: [
          RouteActivity(
            id: 'route-a',
            agent: 'Claude Code',
            attempt: 1,
            phase: 'responding',
          ),
        ],
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(controller.selectedInstance?.id, 'b');
    expect(controller.state.activeRoutes.keys, ['route-b']);
  });

  test('reloads a snapshot after HTTP 409 and resumes from its cursor', () async {
    final feed = _FakeRouteFeed();
    feed.snapshots['a'] = [
      const RouteSnapshot(cursor: 'boot:1', active: 0, routes: []),
      const RouteSnapshot(
        cursor: 'boot:20',
        active: 1,
        routes: [
          RouteActivity(
            id: 'route-live',
            agent: 'Claude Code',
            attempt: 2,
            phase: 'responding',
          ),
        ],
      ),
    ];
    feed.connections['a'] = [
      const RouteFeedConnection(statusCode: 409, messages: Stream.empty()),
      _openConnection(),
    ];
    final controller = RouteMonitorController(feed: feed);
    final recovered = Completer<void>();
    controller.addListener(() {
      if (controller.state.activeRoutes.containsKey('route-live') &&
          !recovered.isCompleted) {
        recovered.complete();
      }
    });
    addTearDown(() async {
      controller.setForeground(false);
      controller.dispose();
      await feed.close();
    });

    controller.select(_instance('a'));
    await recovered.future.timeout(const Duration(seconds: 2));

    expect(feed.openedCursors, ['boot:1', 'boot:20']);
    expect(controller.state.cursor, 'boot:20');
    expect(controller.state.activeRoutes['route-live']!.startedFromSnapshot, isTrue);
  });

  test('reloads the active routes when an SSE reset event arrives', () async {
    final feed = _FakeRouteFeed();
    final updates = StreamController<RouteFeedMessage>();
    feed.snapshots['a'] = [
      const RouteSnapshot(cursor: 'boot:1', active: 0, routes: []),
      const RouteSnapshot(
        cursor: 'boot:2',
        active: 1,
        routes: [
          RouteActivity(
            id: 'route-after-reset',
            agent: 'Codex',
            attempt: 1,
            phase: 'attempt',
          ),
        ],
      ),
    ];
    feed.connections['a'] = [
      RouteFeedConnection(statusCode: 200, messages: updates.stream),
      _openConnection(),
    ];
    final controller = RouteMonitorController(feed: feed);
    final recovered = Completer<void>();
    controller.addListener(() {
      if (controller.state.activeRoutes.containsKey('route-after-reset') &&
          !recovered.isCompleted) {
        recovered.complete();
      }
    });
    addTearDown(() async {
      controller.setForeground(false);
      controller.dispose();
      await feed.close();
    });

    controller.select(_instance('a'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    updates.add(const RouteReset(snapshotPath: '/v1/magpie/route-events/snapshot'));
    await recovered.future.timeout(const Duration(seconds: 2));

    expect(feed.openedCursors, ['boot:1', 'boot:2']);
    expect(controller.state.cursor, 'boot:2');
  });
}

RemoteInstance _instance(String id) => RemoteInstance(
      id: id,
      name: id,
      address: 'http://$id.magpie.local:8317',
      secretReference: '',
      secretVersion: 1,
    );

RouteFeedConnection _openConnection() => RouteFeedConnection(
      statusCode: 200,
      messages: const Stream<RouteFeedMessage>.empty(),
    );

class _FakeRouteFeed implements RouteFeedSource {
  final Map<String, Completer<RouteSnapshot>> slowSnapshots = {};
  final Map<String, List<RouteSnapshot>> snapshots = {};
  final Map<String, List<RouteFeedConnection>> connections = {};
  final List<String> openedCursors = [];

  @override
  Future<RouteSnapshot> readSnapshot(RemoteInstance instance) async {
    final slow = slowSnapshots[instance.id];
    if (slow != null) {
      return slow.future;
    }
    return snapshots[instance.id]!.removeAt(0);
  }

  @override
  Future<RouteFeedConnection> openEvents(
    RemoteInstance instance,
    String after,
  ) async {
    openedCursors.add(after);
    return connections[instance.id]!.removeAt(0);
  }

  @override
  Future<void> close() async {}
}
