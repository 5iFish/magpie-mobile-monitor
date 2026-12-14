import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/connections/remote_instance.dart';
import 'package:magpie_monitor/routes/route_feed.dart';
import 'package:magpie_monitor/routes/route_feed_parser.dart';
import 'package:magpie_monitor/routes/route_monitor_controller.dart';
import 'package:magpie_monitor/routes/route_monitor_state.dart';
import 'package:magpie_monitor/storage/mobile_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database database;
  setUpAll(sqfliteFfiInit);
  setUp(() async {
    database = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await MobileDatabase.createSchema(database);
  });
  tearDown(() => database.close());

  test('restores legacy route data without treating an unzoned cache time as fresh', () async {
    const instance = RemoteInstance(
      id: 'home',
      name: 'Home',
      address: 'https://magpie.example',
      secretReference: 'home-key',
      secretVersion: 1,
    );
    final cached = RouteMonitorState.empty().applySnapshot(
      const RouteSnapshot(
        cursor: 'boot:legacy',
        active: 1,
        routes: [
          RouteActivity(
            id: 'cached-route',
            agent: 'Codex',
            attempt: 1,
            phase: 'responding',
          ),
        ],
      ),
      observedAt: DateTime.utc(2026, 12, 10, 10),
    );
    final payload = cached.encode().replaceAll(
      '2026-12-10T10:00:00.000Z',
      '2026-12-10T10:00:00.000',
    );
    await database.insert('remote_cache', {
      'instance_id': instance.id,
      'data_key': 'route_monitor',
      'payload': payload,
      'observed_at': '2026-12-10T10:00:00',
      'secret_version': instance.secretVersion,
    });

    final controller = RouteMonitorController(
      feed: _OfflineRouteFeed(),
      database: database,
    );
    final restored = Completer<void>();
    controller.addListener(() {
      if (controller.state.cursor == 'boot:legacy' &&
          controller.isStale &&
          !restored.isCompleted) {
        restored.complete();
      }
    });
    controller.select(instance);
    await restored.future.timeout(const Duration(seconds: 2));

    expect(controller.state.activeRoutes['cached-route'], isNotNull);
    expect(controller.lastSuccessfulReadAt, isNull);
    controller.setForeground(false);
    controller.dispose();
  });

  test(
    'shows the last route snapshot as stale while the gateway is offline',
    () async {
      const instance = RemoteInstance(
        id: 'home',
        name: 'Home',
        address: 'https://magpie.example',
        secretReference: 'home-key',
        secretVersion: 1,
      );
      final observedAt = DateTime.utc(2026, 12, 10, 10);
      final cached = RouteMonitorState.empty().applySnapshot(
        const RouteSnapshot(
          cursor: 'boot:12',
          active: 1,
          routes: [
            RouteActivity(
              id: 'cached-route',
              agent: 'Codex',
              attempt: 2,
              phase: 'responding',
            ),
          ],
        ),
        observedAt: observedAt,
      );
      await database.insert('remote_cache', {
        'instance_id': instance.id,
        'data_key': 'route_monitor',
        'payload': cached.encode(),
        'observed_at': observedAt.toIso8601String(),
        'secret_version': instance.secretVersion,
      });

      final controller = RouteMonitorController(
        feed: _OfflineRouteFeed(),
        database: database,
      );
      final restored = Completer<void>();
      controller.addListener(() {
        if (controller.state.cursor == 'boot:12' &&
            controller.isStale &&
            !restored.isCompleted) {
          restored.complete();
        }
      });
      controller.select(instance);
      await restored.future.timeout(const Duration(seconds: 2));

      expect(controller.state.activeRoutes['cached-route'], isNotNull);
      expect(controller.lastSuccessfulReadAt, observedAt);

      controller.setForeground(false);
      controller.dispose();
    },
  );
}

class _OfflineRouteFeed implements RouteFeedSource {
  @override
  Future<RouteSnapshot> readSnapshot(RemoteInstance instance) async {
    throw StateError('offline');
  }

  @override
  Future<RouteFeedConnection> openEvents(
    RemoteInstance instance,
    String after,
  ) async {
    throw StateError('offline');
  }

  @override
  Future<void> close() async {}
}
