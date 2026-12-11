import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:magpie_monitor/connections/instance_repository.dart';
import 'package:magpie_monitor/connections/remote_client.dart';
import 'package:magpie_monitor/connections/remote_instance.dart';
import 'package:magpie_monitor/connections/secret_store.dart';
import 'package:magpie_monitor/monitor/monitor_controller.dart';
import 'package:magpie_monitor/routes/route_feed.dart';
import 'package:magpie_monitor/routes/route_feed_parser.dart';
import 'package:magpie_monitor/routes/route_monitor_controller.dart';
import 'package:magpie_monitor/storage/mobile_database.dart';
import 'package:magpie_monitor/usage/usage_models.dart';
import 'package:magpie_monitor/usage/usage_repository.dart';

void main() {
  late Database database;
  late _MemorySecretStore secrets;
  late SqliteInstanceRepository instances;
  late _FakeRouteFeed feed;
  late _FakeUsageSource source;
  late RouteMonitorController routes;
  late UsageRepository usage;
  late MonitorController controller;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await MobileDatabase.createSchema(database);
    secrets = _MemorySecretStore();
    instances = SqliteInstanceRepository(database: database, secrets: secrets);
    feed = _FakeRouteFeed();
    routes = RouteMonitorController(feed: feed);
    source = _FakeUsageSource();
    usage = UsageRepository(
      database: database,
      source: source,
      isCurrent: (id, version) =>
          controller.selectedInstance?.id == id &&
          controller.selectedInstance?.secretVersion == version,
    );
    controller = MonitorController(
      instances: instances,
      usage: usage,
      routes: routes,
      remoteClient: RemoteClient(secrets: secrets),
    );
  });

  tearDown(() async {
    routes.setForeground(false);
    routes.dispose();
    usage.dispose();
    controller.dispose();
    await feed.close();
    await database.close();
  });

  test(
    'adds a gateway, selects it by stable ID, and clears data when removed',
    () async {
      await controller.initialize();
      final gateway = await controller.addGateway(
        name: 'Home',
        address: 'http://localhost:8317',
        secret: 'local-test-key',
      );

      expect(controller.selectedInstance?.id, gateway.id);
      expect(controller.instances.single.id, gateway.id);
      expect(await instances.selectedId(), gateway.id);

      await controller.removeGateway(gateway.id);

      expect(controller.selectedInstance, isNull);
      expect(controller.instances, isEmpty);
      expect(await secrets.read(gateway.secretReference), isNull);
    },
  );

  test(
    'does not show stale data when two gateway switches happen quickly',
    () async {
      await controller.initialize();
      final first = await controller.addGateway(
        name: 'A',
        address: 'http://a.magpie.local',
        secret: 'local-test-a',
      );
      final second = await controller.addGateway(
        name: 'B',
        address: 'http://localhost:8317',
        secret: 'local-test-b',
      );

      await controller.selectGateway(first.id);
      await controller.selectGateway(second.id);
      await controller.refreshSelected();

      expect(controller.selectedInstance?.id, second.id);
      expect(routes.selectedInstance?.id, second.id);
      expect(usage.quotasFor(first.id), isEmpty);
    },
  );

  test('restores the cached seven-day summary when the gateway is offline', () async {
    final gateway = await instances.add(
      name: 'Home',
      address: 'http://localhost:8317',
      secret: 'local-test-key',
    );
    await instances.select(gateway.id);
    await database.insert('remote_cache', {
      'instance_id': gateway.id,
      'data_key': 'summary:7d',
      'payload': '{"period":"7d","input":780,"output":220,"series":[]}',
      'observed_at': DateTime.utc(2026, 12, 10).toIso8601String(),
      'secret_version': gateway.secretVersion,
    });
    source.failSummaryReads = true;

    final cachedSummaryRestored = Completer<void>();
    void observeRestoredSummary() {
      if (controller.summaryFor(UsagePeriod.sevenDays) != null &&
          !cachedSummaryRestored.isCompleted) {
        cachedSummaryRestored.complete();
      }
    }

    controller.addListener(observeRestoredSummary);
    await controller.initialize();
    await cachedSummaryRestored.future;
    controller.removeListener(observeRestoredSummary);

    expect(controller.summaryFor(UsagePeriod.sevenDays)?.allTokens, 1000);
  });
}

class _MemorySecretStore implements MutableSecretStore {
  final Map<String, String> values = {};
  @override
  Future<String?> read(String reference) async => values[reference];
  @override
  Future<void> write(String reference, String value) async =>
      values[reference] = value;
  @override
  Future<void> delete(String reference) async => values.remove(reference);
}

class _FakeRouteFeed implements RouteFeedSource {
  @override
  Future<RouteSnapshot> readSnapshot(RemoteInstance instance) async =>
      const RouteSnapshot(cursor: 'boot:0', active: 0, routes: []);

  @override
  Future<RouteFeedConnection> openEvents(
    RemoteInstance instance,
    String after,
  ) async {
    final messages = StreamController<RouteFeedMessage>();
    return RouteFeedConnection(
      statusCode: 200,
      messages: messages.stream,
      disconnect: messages.close,
    );
  }

  @override
  Future<void> close() async {}
}

class _FakeUsageSource implements UsageSource {
  bool failSummaryReads = false;

  @override
  Future<UsageSummary> readSummary(
    RemoteInstance instance,
    UsagePeriod period,
  ) async {
    if (failSummaryReads) throw const UsageSourceException(503, 'offline');
    return UsageSummary.fromJson({
      'period': period.query,
      'input': 1,
      'series': [],
    });
  }

  @override
  Future<UsageFeedPage> readLedger(
    RemoteInstance instance,
    String cursor,
  ) async => UsageFeedPage(
    rows: const [],
    deleted: const [],
    nextCursor: 'cursor:1',
    hasMore: false,
  );

  @override
  Future<List<ProviderQuota>> readQuotas(RemoteInstance instance) async =>
      const [];
}
