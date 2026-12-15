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
import 'package:magpie_monitor/usage/usage_trend.dart';

void main() {
  late Database database;
  late _MemorySecretStore secrets;
  late SqliteInstanceRepository instances;
  late _FakeRouteFeed feed;
  late _FakeUsageSource source;
  late RouteMonitorController routes;
  late UsageRepository usage;
  late MonitorController controller;
  late DateTime now;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    now = DateTime.now();
    database = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await MobileDatabase.createSchema(database);
    secrets = _MemorySecretStore();
    instances = SqliteInstanceRepository(database: database, secrets: secrets);
    feed = _FakeRouteFeed();
    routes = RouteMonitorController(feed: feed);
    source = _FakeUsageSource();
    usage = UsageRepository(
      database: database,
      clock: () => now,
      source: source,
      isCurrent: (id, version) =>
          controller.selectedInstance?.id == id &&
          controller.selectedInstance?.secretVersion == version,
    );
    controller = MonitorController(
      instances: instances,
      usage: usage,
      clock: () => now,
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

  test('today ignores gateway day filters and reloads other picks after a zone change', () async {
    final gateway = await instances.add(
      name: 'Home',
      address: 'http://localhost:8317',
      secret: 'fixture',
    );
    await instances.select(gateway.id);
    await controller.initialize();
    controller.setTrendVisible(true);
    await controller.setTrendFilters({'agent': 'codex', 'day': '2026-12-13'});
    expect(source.trendRequests, hasLength(1));
    expect(source.trendRequests.single.$1, '');
    expect(source.trendRequests.single.$2, {'agent': 'codex'});

    await controller.updateTimeZone('America/New_York');

    expect(controller.trendFilters, {'agent': 'codex'});
    expect(source.trendRequests, hasLength(2));
    expect(source.trendRequests.last.$1, 'America/New_York');
    expect(source.trendRequests.last.$2, {'agent': 'codex'});
    expect(controller.trendFor(UsageTrendPeriod.today)?.period, 'today');
  });

  test(
    'midnight invalidates the chart, details and in-flight today task',
    () async {
      now = DateTime(2026, 12, 14, 23, 59);
      final gateway = await instances.add(
        name: 'Home',
        address: 'http://localhost:8317',
        secret: 'fixture',
      );
      await instances.select(gateway.id);
      await controller.initialize();
      await controller.refreshSelected();
      await controller.refreshTrend(UsageTrendPeriod.today);
      final identity = controller.trendIdentity;
      expect(controller.summary?.calls, 1);
      final pending = Completer<UsageTrend>();
      source.pendingTrend = pending;
      final old = controller.refreshTrend(UsageTrendPeriod.today);
      now = DateTime(2026, 12, 15);
      expect(controller.trendFor(UsageTrendPeriod.today), isNull);
      expect(controller.summary, isNull);
      final fresh = controller.refreshTrend(UsageTrendPeriod.today);
      expect(source.trendRequests, hasLength(3));
      await fresh;
      expect(controller.trendIdentity, isNot(same(identity)));
      pending.complete(
        UsageTrend.fromJson({
          'period': 'today',
          'calls': 999,
          'series': [],
          'by': {},
        }),
      );
      await old;
      expect(controller.trendFor(UsageTrendPeriod.today)?.total.calls, 1);
      expect(controller.summary?.calls, 1);
      expect(controller.gatewaySummaryFor(UsagePeriod.today)?.input, 1);
    },
  );

  test(
    'a gateway-day cache never replaces a missing local-day result',
    () async {
      final gateway = await instances.add(
        name: 'Home',
        address: 'http://localhost:8317',
        secret: 'fixture',
      );
      await instances.select(gateway.id);
      await database.insert('remote_cache', {
        'instance_id': gateway.id,
        'data_key': 'summary:today',
        'payload': '{"period":"today","input":900,"series":[]}',
        'observed_at': now.toUtc().toIso8601String(),
        'secret_version': gateway.secretVersion,
      });
      source.failSummaryReads = true;
      await controller.initialize();
      await controller.refreshSelected();
      expect(controller.gatewaySummaryFor(UsagePeriod.today)?.allTokens, 900);
      expect(controller.summary, isNull);
      final pending = Completer<UsageTrend>();
      source.pendingTrend = pending;
      final read = controller.refreshTrend(UsageTrendPeriod.today);
      pending.completeError(const FormatException('incomplete hours'));
      await read;
      expect(controller.summaryFor(UsagePeriod.today), isNull);
      expect(
        controller.trendErrorFor(UsageTrendPeriod.today),
        isFormatException,
      );
    },
  );

  test(
    'late range and filter reads cannot replace the selected trend',
    () async {
      final gateway = await instances.add(
        name: 'Home',
        address: 'http://localhost:8317',
        secret: 'fixture',
      );
      await instances.select(gateway.id);
      await controller.initialize();
      await controller.refreshSelected();
      final today = Completer<UsageTrend>();
      source.pendingTrend = today;
      final old = controller.refreshTrend(UsageTrendPeriod.today);
      await controller.refreshTrend(UsageTrendPeriod.last24Hours);
      expect(
        controller.trendFor(UsageTrendPeriod.last24Hours)!.period,
        'last:24h',
      );
      await controller.setTrendFilters({'agent': 'codex'});
      today.complete(
        UsageTrend.fromJson({
          'period': 'today',
          'calls': 999,
          'series': [],
          'by': {},
        }),
      );
      await old;
      expect(controller.trendFor(UsageTrendPeriod.today), isNull);
      expect(controller.trendFilters, {'agent': 'codex'});
      expect(controller.trendFor(UsageTrendPeriod.last24Hours)!.total.calls, 1);
    },
  );

  test(
    'switching gateway during a trend read drops both data and error',
    () async {
      final a = await instances.add(
        name: 'A',
        address: 'http://localhost:8317',
        secret: 'a',
      );
      final b = await instances.add(
        name: 'B',
        address: 'http://localhost:8317',
        secret: 'b',
      );
      await instances.select(a.id);
      await controller.initialize();
      await controller.refreshSelected();
      final pending = Completer<UsageTrend>();
      source.pendingTrend = pending;
      final old = controller.refreshTrend(UsageTrendPeriod.thirtyDays);
      await controller.selectGateway(b.id);
      await controller.refreshSelected();
      await controller.refreshTrend(UsageTrendPeriod.thirtyDays);
      pending.completeError(const UsageSourceException(403, 'old'));
      await old;
      expect(controller.trendErrorFor(UsageTrendPeriod.thirtyDays), isNull);
      expect(controller.trendFor(UsageTrendPeriod.thirtyDays)!.total.calls, 1);
      expect(controller.selectedInstance!.id, b.id);
    },
  );

  test(
    'restores the cached seven-day summary when the gateway is offline',
    () async {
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
    },
  );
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
  Completer<UsageTrend>? pendingTrend;
  final trendRequests = <(String, Map<String, String>)>[];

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
  Future<UsageTrend> readTrend(
    RemoteInstance instance,
    UsageTrendPeriod period, {
    required String timeZone,
    Map<String, String> filters = const {},
  }) async {
    trendRequests.add((timeZone, Map.unmodifiable(filters)));
    final pending = pendingTrend;
    pendingTrend = null;
    if (pending != null) return pending.future;
    return UsageTrend.fromJson({
      'period': period.query,
      'calls': 1,
      'bucket': 'hour',
      'series': [],
      'by': {},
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
