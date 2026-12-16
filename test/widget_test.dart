import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/connections/instance_repository.dart';
import 'package:magpie_monitor/connections/remote_client.dart';
import 'package:magpie_monitor/connections/remote_instance.dart';
import 'package:magpie_monitor/connections/secret_store.dart';
import 'package:magpie_monitor/main.dart';
import 'package:magpie_monitor/monitor/monitor_controller.dart';
import 'package:magpie_monitor/monitor/dashboard_preferences.dart';
import 'package:magpie_monitor/routes/route_feed.dart';
import 'package:magpie_monitor/routes/route_feed_parser.dart';
import 'package:magpie_monitor/routes/route_monitor_controller.dart';
import 'package:magpie_monitor/storage/mobile_database.dart';
import 'package:magpie_monitor/usage/usage_models.dart';
import 'package:magpie_monitor/usage/usage_repository.dart';
import 'package:magpie_monitor/usage/usage_trend.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database database;
  late _MemorySecretStore secrets;
  late RouteMonitorController routes;
  late UsageRepository usage;
  late MonitorController controller;
  late _FakeRouteFeed feed;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await MobileDatabase.createSchema(database);
    secrets = _MemorySecretStore();
    feed = _FakeRouteFeed();
    routes = RouteMonitorController(feed: feed);
    usage = UsageRepository(
      database: database,
      source: _FakeUsageSource(),
      isCurrent: (id, version) =>
          controller.selectedInstance?.id == id &&
          controller.selectedInstance?.secretVersion == version,
    );
    controller = MonitorController(
      instances: SqliteInstanceRepository(database: database, secrets: secrets),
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

  testWidgets('opens monitoring, usage, and settings destinations', (
    tester,
  ) async {
    await tester.pumpWidget(MagpieApp(controller: controller));
    await tester.pumpAndSettle();
    expect(find.text('把远端 Magpie 带到手边'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('路由'),
      ),
      findsNothing,
    );

    await tester.tap(find.text('用量').last);
    await tester.pumpAndSettle();
    expect(find.text('用量趋势'), findsOneWidget);

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    expect(find.text('网关与连接'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();
    await tester.tap(find.text('浅色'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.light,
    );
  });

  testWidgets('saves dashboard module order and visibility from settings', (
    tester,
  ) async {
    var saved = DashboardPreferences.defaults;
    await tester.pumpWidget(
      MagpieApp(
        controller: controller,
        onDashboardSaved: (value) => saved = value,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('上移 额度窗口'));
    await tester.pumpAndSettle();
    expect(saved.order.first, DashboardModule.activeRoutes);
    expect(saved.order[1], DashboardModule.quotas);

    final activeRow = find.ancestor(
      of: find.text('活动路由'),
      matching: find.byType(ListTile),
    );
    await tester.drag(find.byType(ListView), const Offset(0, 700));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: activeRow, matching: find.byType(Switch)),
    );
    await tester.pumpAndSettle();
    expect(saved.isVisible(DashboardModule.activeRoutes), isFalse);
  });

  testWidgets('lets users hide provider account aliases in settings', (
    tester,
  ) async {
    var persistedValue = false;
    await tester.pumpWidget(
      MagpieApp(
        controller: controller,
        onHideProviderAliasesSaved: (value) => persistedValue = value,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -1800));
    await tester.pumpAndSettle();

    final setting = find.text('隐藏 Provider 账号别名');
    expect(setting, findsOneWidget);
    final tile = find.ancestor(
      of: setting,
      matching: find.byType(SwitchListTile),
    );
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);

    await tester.tap(tile);
    await tester.pumpAndSettle();

    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    expect(persistedValue, isTrue);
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
  final StreamController<RouteFeedMessage> _messages =
      StreamController<RouteFeedMessage>.broadcast();

  @override
  Future<RouteSnapshot> readSnapshot(RemoteInstance instance) async =>
      const RouteSnapshot(cursor: 'boot:0', active: 0, routes: []);

  @override
  Future<RouteFeedConnection> openEvents(
    RemoteInstance instance,
    String after,
  ) async => RouteFeedConnection(statusCode: 200, messages: _messages.stream);

  @override
  Future<void> close() => _messages.close();
}

class _FakeUsageSource implements UsageSource {
  @override
  Future<UsageSummary> readSummary(
    RemoteInstance instance,
    UsagePeriod period,
  ) async => UsageSummary.fromJson({'period': period.query, 'series': []});

  @override
  Future<UsageTrend> readTrend(
    RemoteInstance instance,
    UsageTrendPeriod period, {
    required String timeZone,
    Map<String, String> filters = const {},
  }) async => UsageTrend.fromJson({
    'period': period.query,
    'bucket': 'hour',
    'series': [],
    'by': {},
  });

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
