import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/connections/instance_repository.dart';
import 'package:magpie_monitor/connections/remote_client.dart';
import 'package:magpie_monitor/connections/remote_instance.dart';
import 'package:magpie_monitor/monitor/monitor_controller.dart';
import 'package:magpie_monitor/routes/route_feed.dart';
import 'package:magpie_monitor/routes/route_feed_parser.dart';
import 'package:magpie_monitor/routes/route_monitor_controller.dart';
import 'package:magpie_monitor/usage/usage_models.dart';
import 'package:magpie_monitor/usage/usage_repository.dart';
import 'package:magpie_monitor/usage/usage_trend.dart';

import 'usage_trend_fixture.dart';

class DashboardFixture {
  final usage = FixtureUsage();
  final _feed = _Feed();
  late final routes = RouteMonitorController(feed: _feed);
  late final controller = MonitorController(
    instances: _Gateways(),
    usage: usage,
    routes: routes,
    remoteClient: _Client(),
  );
  int _seq = 0;
  final _live = <String>{};

  void send(
    String id, {
    int attempt = 1,
    String phase = 'attempt',
    String model = 'gemini-4-hydrogen',
  }) {
    final done = phase == 'done' || phase == 'dropped';
    done ? _live.remove(id) : _live.add(id);
    _feed.events.add(
      RouteChanged(
        cursor: 'evt:${++_seq}',
        kind: phase == 'done' ? 'request_finished' : 'attempt_started',
        active: _live.length,
        route: RouteActivity(
          id: id,
          agent: id == 'a' ? 'Codex' : 'Claude',
          provider: id == 'a' ? 'OpenAI' : 'Anthropic',
          model: model,
          phase: phase,
          attempt: attempt,
          fallback: attempt > 1,
        ),
      ),
    );
  }

  Future<void> close() async {
    controller.dispose();
    routes.dispose();
    usage.dispose();
    await _feed.events.close();
  }
}

class _Gateways extends Fake implements SqliteInstanceRepository {
  @override
  Future<List<RemoteInstance>> all() async => const [
    RemoteInstance(
      id: 'demo',
      name: '演示网关',
      address: 'https://demo.invalid',
      secretReference: '',
      secretVersion: 1,
    ),
  ];
  @override
  Future<String?> selectedId() async => 'demo';
}

class _Client extends Fake implements RemoteClient {
  @override
  void close({bool force = false}) {}
}

class _Feed extends Fake implements RouteFeedSource {
  final events = StreamController<RouteFeedMessage>.broadcast();
  @override
  Future<RouteSnapshot> readSnapshot(RemoteInstance instance) async =>
      const RouteSnapshot(cursor: 'init', active: 0, routes: []);
  @override
  Future<RouteFeedConnection> openEvents(
    RemoteInstance instance,
    String after,
  ) async => RouteFeedConnection(statusCode: 200, messages: events.stream);
}

class FixtureUsage extends Fake with ChangeNotifier implements UsageRepository {
  int trendReads = 0;
  final requestedZones = <String>[];
  int summaryReads = 0;
  Completer<void>? pending;
  @override
  Future<UsageTrend?> refreshTrend(
    RemoteInstance instance,
    UsageTrendPeriod period, {
    required String timeZone,
    Map<String, String> filters = const {},
  }) async {
    trendReads++;
    requestedZones.add(timeZone);
    await pending?.future;
    return UsageTrend.fromJson(usageTrendFixture(period, filters: filters));
  }

  @override
  Future<UsageSummary?> summary(String instanceId, UsagePeriod period) async =>
      null;
  @override
  Future<UsageSummary?> refreshSummary(
    RemoteInstance instance,
    UsagePeriod period,
  ) async {
    summaryReads++;
    return UsageSummary.fromJson(
      usageTrendFixture(
        period == UsagePeriod.today
            ? UsageTrendPeriod.today
            : UsageTrendPeriod.sevenDays,
      )..remove('since'),
    );
  }

  @override
  DateTime? observedAtFor(String instanceId, String key) => null;
  @override
  DateTime? quotaObservedAt(String instanceId) => null;
  @override
  Future<List<ProviderQuota>> restoreQuotas(RemoteInstance instance) async =>
      const [];
  @override
  Future<List<ProviderQuota>> refreshQuotas(RemoteInstance instance) async =>
      const [];
  @override
  Future<void> syncLedger(RemoteInstance instance) async {}
  @override
  Future<List<UsageLedgerRow>> rows(String instanceId) async => [
    UsageLedgerRow.fromJson({
      'id': 'x',
      'route_id': 10,
      't': DateTime.now().toUtc().toIso8601String(),
      'agent': 'Codex',
      'model': 'GPT-6',
      'provider': 'OpenAI',
      'input': 9650,
      'output': 245,
      'origin': 'gateway',
      'status': 200,
    }),
  ];
  @override
  Future<List<UsageLedgerRow>> rowsForRoute(String instanceId, int routeId) =>
      rows(instanceId);
}
