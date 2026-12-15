import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:sqflite/sqflite.dart';

import 'app_copy.dart';
import 'app_theme.dart';
import 'connections/instance_repository.dart';
import 'connections/remote_client.dart';
import 'connections/remote_instance.dart';
import 'connections/secret_store.dart';
import 'monitor/monitor_controller.dart';
import 'monitor/dashboard_preferences.dart';
import 'monitor/monitor_page.dart';
import 'routes/route_detail_page.dart';
import 'routes/route_feed.dart';
import 'routes/route_monitor_controller.dart';
import 'settings/settings_page.dart';
import 'settings/quota_follow_page.dart';
import 'widgets/widget_management_page.dart';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform, kIsWeb;

import 'storage/mobile_database.dart';
import 'usage/usage_page.dart';
import 'usage/usage_models.dart';
import 'usage/usage_time_zone.dart';
import 'usage/usage_trend.dart';
import 'usage/usage_trend_card.dart';
import 'usage/usage_trend_preferences.dart';
import 'usage/quota_follow_preferences.dart';
import 'usage/usage_repository.dart';
import 'widgets/widget_snapshot.dart';

import 'widgets/widget_bridge.dart';

Future<bool> _prepareWidgetSnapshots(Database database) async {
  try {
    await MobileDatabase.clearV1WidgetSnapshots(database, WidgetBridge.clear);
    return true;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

@pragma('vm:entry-point')
Future<void> widgetBackground() async {
  WidgetsFlutterBinding.ensureInitialized();
  var ready = false;
  try {
    ready = await _prepareWidgetSnapshots(await MobileDatabase.open());
  } finally {
    if (!ready) {
      await widgetChannel.invokeMethod<void>('backgroundFinished', false);
    }
  }
  if (ready) await runWidgetRefresh(); // Reuses the same sqflite connection.
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final timeZone = await readDeviceTimeZone();
  final database = await MobileDatabase.open();
  final widgetSnapshotsReady = await _prepareWidgetSnapshots(database);
  final secrets = PlatformSecretStore();
  final remoteClient = RemoteClient(secrets: secrets);
  late final MonitorController controller;
  final usage = UsageRepository(
    database: database,
    source: RemoteUsageSource(remoteClient),
    isCurrent: (id, version) =>
        controller.selectedInstance?.id == id &&
        controller.selectedInstance?.secretVersion == version,
  );
  final routes = RouteMonitorController(
    feed: RemoteRouteFeed(remoteClient),
    database: database,
  );
  controller = MonitorController(
    instances: SqliteInstanceRepository(
      database: database,
      secrets: secrets,
      invalidateCache: (id) async {
        await usage.clearInstanceData(id);
        await WidgetBridge.clear(id);
      },
    ),
    usage: usage,
    routes: routes,
    remoteClient: remoteClient,
    timeZone: timeZone,
  );
  await controller.initialize();
  final preference = await database.query(
    'app_settings',
    where: 'key = ?',
    whereArgs: ['theme'],
  );
  final theme = ThemeMode.values
      .where((m) => m.name == preference.firstOrNull?['value'])
      .firstOrNull;
  final dashboardPreference = await database.query(
    'app_settings',
    where: 'key = ?',
    whereArgs: ['dashboard'],
  );
  final dashboard = dashboardPreference.isEmpty
      ? DashboardPreferences.defaults
      : DashboardPreferences.decode(
          dashboardPreference.single['value']! as String,
        );
  final aliasPreference = await database.query(
    'app_settings',
    columns: ['value'],
    where: 'key = ?',
    whereArgs: ['hide_provider_aliases'],
    limit: 1,
  );
  final hideProviderAliases = aliasPreference.firstOrNull?['value'] == 'true';
  final quotaFollowRows = await database.query(
    'app_settings',
    columns: ['value'],
    where: 'key = ?',
    whereArgs: [QuotaFollowPreferences.storageKey],
    limit: 1,
  );
  final quotaFollows = quotaFollowRows.isEmpty
      ? const QuotaFollowPreferences()
      : QuotaFollowPreferences.decode(
          quotaFollowRows.single['value']! as String,
        );
  final chartRows = await database.query(
    'app_settings',
    columns: ['value'],
    where: 'key = ?',
    whereArgs: [UsageTrendPreferences.storageKey],
    limit: 1,
  );
  final chart = chartRows.isEmpty
      ? const UsageTrendPreferences()
      : UsageTrendPreferences.decode(chartRows.single['value']! as String);
  runApp(
    MagpieApp(
      controller: controller,
      initialUsageChart: chart,
      onUsageChartSaved: (value) => unawaited(
        database.insert('app_settings', {
          'key': UsageTrendPreferences.storageKey,
          'value': value.encode(),
        }, conflictAlgorithm: ConflictAlgorithm.replace),
      ),
      widgetSnapshotsReady: widgetSnapshotsReady,
      initialTheme: theme ?? ThemeMode.system,
      onThemeSaved: (mode) => database.insert('app_settings', {
        'key': 'theme',
        'value': mode.name,
      }, conflictAlgorithm: ConflictAlgorithm.replace),
      initialDashboard: dashboard,
      initialHideProviderAliases: hideProviderAliases,
      initialQuotaFollows: quotaFollows,
      onQuotaFollowsSaved: (value) async {
        await database.insert('app_settings', {
          'key': QuotaFollowPreferences.storageKey,
          'value': value.encode(),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      },
      onHideProviderAliasesSaved: (hidden) => database.insert('app_settings', {
        'key': 'hide_provider_aliases',
        'value': hidden ? 'true' : 'false',
      }, conflictAlgorithm: ConflictAlgorithm.replace),
      onDashboardSaved: (value) => unawaited(
        database.insert('app_settings', {
          'key': 'dashboard',
          'value': value.encode(),
        }, conflictAlgorithm: ConflictAlgorithm.replace),
      ),
    ),
  );
}

class MagpieApp extends StatefulWidget {
  const MagpieApp({
    super.key,
    required this.controller,
    this.widgetSnapshotsReady = true,
    this.initialTheme = ThemeMode.system,
    this.onThemeSaved,
    this.initialDashboard = DashboardPreferences.defaults,
    this.onDashboardSaved,
    this.initialHideProviderAliases = false,
    this.onHideProviderAliasesSaved,
    this.initialQuotaFollows = const QuotaFollowPreferences(),
    this.onQuotaFollowsSaved,
    this.initialUsageChart = const UsageTrendPreferences(),
    this.onUsageChartSaved,
  });
  final bool widgetSnapshotsReady;
  final ThemeMode initialTheme;
  final ValueChanged<ThemeMode>? onThemeSaved;
  final DashboardPreferences initialDashboard;
  final ValueChanged<DashboardPreferences>? onDashboardSaved;
  final bool initialHideProviderAliases;
  final ValueChanged<bool>? onHideProviderAliasesSaved;
  final QuotaFollowPreferences initialQuotaFollows;
  final Future<void> Function(QuotaFollowPreferences)? onQuotaFollowsSaved;
  final UsageTrendPreferences initialUsageChart;
  final ValueChanged<UsageTrendPreferences>? onUsageChartSaved;

  final MonitorController controller;

  @override
  State<MagpieApp> createState() => _MagpieAppState();
}

class _MagpieAppState extends State<MagpieApp> {
  late ThemeMode _themeMode = widget.initialTheme;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: AppCopy.productName,
    debugShowCheckedModeBanner: false,
    theme: buildMagpieTheme(Brightness.light),
    darkTheme: buildMagpieTheme(Brightness.dark),
    themeMode: _themeMode,
    supportedLocales: const [Locale('zh'), Locale('en')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
    ],
    home: MagpieHome(
      controller: widget.controller,
      widgetSnapshotsReady: widget.widgetSnapshotsReady,
      themeMode: _themeMode,
      onThemeModeChanged: (value) {
        setState(() => _themeMode = value);
        widget.onThemeSaved?.call(value);
      },
      dashboard: widget.initialDashboard,
      onDashboardChanged: widget.onDashboardSaved ?? (_) {},
      hideProviderAliases: widget.initialHideProviderAliases,
      onHideProviderAliasesChanged: widget.onHideProviderAliasesSaved ?? (_) {},
      quotaFollows: widget.initialQuotaFollows,
      onQuotaFollowsChanged: widget.onQuotaFollowsSaved ?? (_) async {},
      initialUsageChart: widget.initialUsageChart,
      onUsageChartSaved: widget.onUsageChartSaved,
    ),
  );
}

class MagpieHome extends StatefulWidget {
  const MagpieHome({
    super.key,
    required this.controller,
    this.widgetSnapshotsReady = true,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.dashboard,
    required this.onDashboardChanged,
    required this.hideProviderAliases,
    required this.onHideProviderAliasesChanged,
    required this.quotaFollows,
    required this.onQuotaFollowsChanged,
    this.initialUsageChart = const UsageTrendPreferences(),
    this.onUsageChartSaved,
  });

  final MonitorController controller;
  final bool widgetSnapshotsReady;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final DashboardPreferences dashboard;
  final ValueChanged<DashboardPreferences> onDashboardChanged;
  final bool hideProviderAliases;
  final ValueChanged<bool> onHideProviderAliasesChanged;
  final QuotaFollowPreferences quotaFollows;
  final Future<void> Function(QuotaFollowPreferences) onQuotaFollowsChanged;
  final UsageTrendPreferences initialUsageChart;
  final ValueChanged<UsageTrendPreferences>? onUsageChartSaved;

  @override
  State<MagpieHome> createState() => _MagpieHomeState();
}

class _MagpieHomeState extends State<MagpieHome> with WidgetsBindingObserver {
  int _destination = 0;
  UsagePeriod _period = UsagePeriod.today;
  late UsageTrendPeriod _trendPeriod = widget.initialUsageChart.period;
  UsageTrendSplit _trendSplit = UsageTrendSplit.model;
  late UsageTrendMetric _trendMetric = widget.initialUsageChart.metric;
  late UsageTrendChartStyle _trendChartStyle = widget.initialUsageChart.style;

  void _saveUsageChart() => widget.onUsageChartSaved?.call(
    UsageTrendPreferences(
      period: _trendPeriod,
      metric: _trendMetric,
      style: _trendChartStyle,
      refreshSeconds: widget.controller.trendRefreshSeconds,
    ),
  );
  List<UsageLedgerRow> get _rows => widget.controller.rows;
  final _bridge = WidgetBridge();
  bool _publishing = false;
  bool _dirty = false;
  bool _showLedger = false;
  int _lifecycleRevision = 0;
  final _ledgerKey = GlobalKey();
  bool get _trendVisible =>
      _destination == 2 ||
      (_destination == 0 && _dashboard.isVisible(DashboardModule.tokenUsage));
  late DashboardPreferences _dashboard = widget.dashboard;
  late bool _hideProviderAliases = widget.hideProviderAliases;
  late final _quotaFollows = ValueNotifier(widget.quotaFollows);

  void _saveDashboard(DashboardPreferences value) {
    setState(() => _dashboard = value);
    widget.controller.setTrendVisible(_trendVisible);
    widget.onDashboardChanged(value);
  }

  void _setHideProviderAliases(bool hidden) {
    setState(() => _hideProviderAliases = hidden);
    widget.onHideProviderAliasesChanged(hidden);
  }

  Future<void> _manageFollows(String gatewayId) async {
    final gateway = widget.controller.instances
        .where((g) => g.id == gatewayId)
        .firstOrNull;
    if (gateway == null) return;
    try {
      final quotas = await widget.controller.quotasForSettings(gateway);
      if (!mounted) return;
      if (!widget.controller.instances.any(
        (g) => g.id == gateway.id && g.secretVersion == gateway.secretVersion,
      )) {
        return;
      }
      // On first use, suggest only subscriptions explicitly pinned in an older
      // card. Nothing is changed until the user saves this screen.
      var draft = _quotaFollows.value;
      if (!draft.followedByGateway.containsKey(gateway.id) &&
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android) {
        try {
          final oldKeys = (await _bridge.widgetBindings())
              .where((b) => b.gatewayId == gateway.id && b.template == 'quota')
              .map((b) => b.window)
              .whereType<String>()
              .toSet();
          if (oldKeys.isNotEmpty) {
            final matches = <String, Set<String>>{};
            for (final quota in quotas) {
              for (final window in quota.windows) {
                final key = WidgetSnapshot.windowKey(gateway.id, quota, window);
                if (oldKeys.contains(key)) {
                  matches
                      .putIfAbsent(key, () => <String>{})
                      .add(QuotaFollowPreferences.identity(gateway.id, quota));
                }
              }
            }
            draft = draft.replaceGateway(gateway.id, {
              for (final match in matches.values)
                if (match.length == 1) match.single,
            });
          }
        } on MissingPluginException {
          /* No Android widgets on this platform. */
        }
      }
      if (!mounted) return;
      final result = await Navigator.of(context).push<QuotaFollowPreferences>(
        MaterialPageRoute(
          builder: (_) => QuotaFollowPage(
            gateway: gateway,
            quotas: quotas,
            preferences: draft,
            hideAliases: _hideProviderAliases,
          ),
        ),
      );
      if (result == null || !mounted) return;
      await widget.onQuotaFollowsChanged(result);
      if (!mounted) return;
      // The open editor requests its native preview when the notifier changes.
      // Give the renderer the committed policy before triggering that preview.
      try {
        await _bridge.publishPreferences(result);
      } finally {
        if (mounted) {
          _quotaFollows.value = result;
          setState(() {});
        }
      }
      if (mounted) await _writeWidgetSnapshot();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('未能读取或同步关注设置，请稍后重试。')));
      }
    }
  }

  Future<void> _manageWidgets({int? initialWidgetId}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => WidgetManagementPage(
          controller: widget.controller,
          follows: _quotaFollows,
          onOpenFollows: _manageFollows,
          initialWidgetId: initialWidgetId,
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.setTrendRefreshSeconds(
      widget.initialUsageChart.refreshSeconds,
    );
    widget.controller.addListener(_onControllerChanged);
    widget.controller.setTrendVisible(_trendVisible);
    widget.controller.setForeground(true);
    if (_trendVisible) unawaited(widget.controller.refreshTrend(_trendPeriod));
    unawaited(_bridge.setAppForeground(true));
    widgetChannel.setMethodCallHandler((call) async {
      if (call.method == 'linkAvailable') await _takeWidgetLink();
    });
    unawaited(_takeWidgetLink());
    _writeWidgetSnapshot();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground) {
      final revision = ++_lifecycleRevision;
      unawaited(_resumeWithDeviceTimeZone(revision));
      unawaited(_bridge.setAppForeground(true));
      unawaited(_takeWidgetLink());
      _writeWidgetSnapshot();
    } else {
      _lifecycleRevision++;
      widget.controller.setForeground(false);
      if (state == AppLifecycleState.paused) {
        unawaited(
          _writeWidgetSnapshot().whenComplete(
            () => _bridge.setAppForeground(false),
          ),
        );
      }
    }
  }

  Future<void> _resumeWithDeviceTimeZone(int revision) async {
    final zone = await readDeviceTimeZone();
    if (!mounted || revision != _lifecycleRevision) return;
    await widget.controller.updateTimeZone(zone);
    if (!mounted || revision != _lifecycleRevision) return;
    widget.controller.setForeground(true);
  }

  @override
  void dispose() {
    _quotaFollows.dispose();
    widgetChannel.setMethodCallHandler(null);
    widget.controller.setForeground(false);
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
    _writeWidgetSnapshot();
  }

  void _selectDestination(int index, {UsageTrendPeriod? period}) {
    final wasVisible = _trendVisible;
    final changedPeriod = period != null && period != _trendPeriod;
    setState(() {
      _destination = index;
      if (period != null) _trendPeriod = period;
    });
    widget.controller.setTrendVisible(_trendVisible);
    widget.controller.setTodayDetailsVisible(index == 2 && _period == UsagePeriod.today);
    if (_trendVisible && (!wasVisible || changedPeriod)) {
      unawaited(widget.controller.refreshTrend(_trendPeriod));
    }
  }

  void _openLedger() {
    _selectDestination(2);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _ledgerKey.currentContext;
      if (mounted && _destination == 2 && target != null) {
        Scrollable.ensureVisible(target);
      }
    });
  }

  Future<void> _takeWidgetLink() async {
    String? value;
    try {
      value = await widgetChannel.invokeMethod<String>('takeLink');
    } on MissingPluginException {
      return;
    }
    final link = Uri.tryParse(value ?? '');
    if (!mounted ||
        link == null ||
        link.scheme != 'magpie-monitor' ||
        link.host != 'widget') {
      return;
    }
    final editingId = int.tryParse(link.queryParameters['edit'] ?? '');
    if (editingId != null && editingId > 0) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      _selectDestination(3);
      unawaited(_manageWidgets(initialWidgetId: editingId));
      return;
    }
    final id = link.pathSegments.firstOrNull;
    final controller = widget.controller;
    if (!controller.instances.any((g) => g.id == id)) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      _selectDestination(3);
      if (controller.instances.isNotEmpty &&
          defaultTargetPlatform == TargetPlatform.android) {
        unawaited(_manageWidgets());
      }
      return;
    }
    if (controller.selectedInstance?.id != id) {
      await controller.selectGateway(id!);
    }
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    if (link.queryParameters['action'] == 'follows') {
      _selectDestination(0);
      if (id != null && id.isNotEmpty) {
        unawaited(_manageFollows(id));
      }
      return;
    }
    final type = link.queryParameters['template'];
    if (type == 'tokens') {
      _period = link.queryParameters['period'] == '7d'
          ? UsagePeriod.sevenDays
          : UsagePeriod.today;
    }
    _selectDestination(
      switch (type) {
        'routes' => 1,
        'tokens' => 2,
        'browser' => 3,
        _ => 0,
      },
      period: type == 'tokens'
          ? (_period == UsagePeriod.sevenDays
                ? UsageTrendPeriod.sevenDays
                : UsageTrendPeriod.today)
          : null,
    );
    if (type == 'quota') {
      _openQuotas();
    }
  }

  void _openQuotas() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: const Text('额度窗口'),
            actions: [
              if (widget.controller.selectedInstance != null)
                TextButton.icon(
                  onPressed: () {
                    final id = widget.controller.selectedInstance?.id;
                    if (id != null) unawaited(_manageFollows(id));
                  },
                  icon: const Icon(Icons.star_outline_rounded, size: 18),
                  label: const Text('管理关注'),
                ),
            ],
          ),
          body: ListenableBuilder(
            listenable: Listenable.merge([widget.controller, _quotaFollows]),
            builder: (_, _) => RefreshIndicator.adaptive(
              onRefresh: widget.controller.refreshQuotas,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: [
                  QuotaReadings(
                    quotas: widget.controller.quotas,
                    observedAt: widget.controller.usage.quotaObservedAt(
                      widget.controller.selectedInstance?.id ?? '',
                    ),
                    isStale: widget.controller.isStale,
                    expanded: true,
                    gatewayId: widget.controller.selectedInstance?.id,
                    follows: _quotaFollows.value,
                    hideProviderAliases: _hideProviderAliases,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _writeWidgetSnapshot() async {
    // If native storage failed during the upgrade, leave the marker for retry
    // rather than merging stale settlement data into a new snapshot.
    if (!widget.widgetSnapshotsReady) return;
    _dirty = true;
    if (_publishing) return;
    _publishing = true;
    try {
      while (_dirty && mounted) {
        _dirty = false;
        final c = widget.controller;
        await _bridge.publishCatalog(
          c.instances,
          selectedId: c.selectedInstance?.id,
        );
        await _bridge.publishPreferences(_quotaFollows.value);
        final g = c.selectedInstance;
        if (g == null) continue;
        final route = c.routes.state;
        final routeAt = c.routes.lastSuccessfulReadAt;
        final quotaAt = c.usage.quotaObservedAt(g.id);
        final quotas = c.usage.quotasFor(g.id);
        final latest = c.rows
            .where((r) => r.routeId != null && r.origin == 'gateway')
            .firstOrNull;
        final readings = [
          for (final p in UsagePeriod.values)
            (
              c.gatewaySummaryFor(p),
              c.usage.observedAtFor(g.id, 'summary:${p.query}'),
            ),
        ];
        await WidgetBridge.publish(g, (previous) {
          var old = previous;
          for (final (summary, at) in readings) {
            old = WidgetSnapshot.fromState(
              instance: g,
              routeState: route,
              summary: summary,
              quotas: quotas,
              routeObservedAt: routeAt,
              usageObservedAt: at,
              quotaObservedAt: quotaAt,
              previous: old,
              settledTokens: latest?.attributableTokens,
              settledAt: latest?.time,
            );
          }
          return old!;
        });
      }
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    } finally {
      _publishing = false;
    }
  }

  Future<void> _openRoute(String id) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ListenableBuilder(
          listenable: widget.controller,
          builder: (_, _) => RouteDetailPage(
            routeId: id,
            state: widget.controller.routes.state,
            ledgerRows: _rows,
          ),
        ),
      ),
    );
  }

  Future<void> _openGatewayForm([RemoteInstance? instance]) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            GatewayFormPage(controller: widget.controller, instance: instance),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final gateway = controller.selectedInstance;
    // Reparent one card across the two scroll views. Keep its series registry,
    // selected bucket and texture within one gateway, device zone and day.
    final trendCard = gateway == null
        ? null
        : UsageTrendCard(
            key: GlobalObjectKey(controller.trendIdentity),
            onOpenUsage: _openLedger,
            trend: controller.trendFor(_trendPeriod),
            period: _trendPeriod,
            split: _trendSplit,
            metric: _trendMetric,
            chartStyle: _trendChartStyle,
            isLoading: controller.trendIsLoading(_trendPeriod),
            error: controller.trendErrorFor(_trendPeriod),
            onPeriodChanged: (period) {
              if (period == _trendPeriod) return;
              setState(() => _trendPeriod = period);
              unawaited(controller.refreshTrend(period));
              _saveUsageChart();
            },
            onSplitChanged: (split) => setState(() => _trendSplit = split),
            onMetricChanged: (metric) {
              setState(() => _trendMetric = metric);
              _saveUsageChart();
            },
            onChartStyleChanged: (style) {
              setState(() => _trendChartStyle = style);
              _saveUsageChart();
            },
            onRefresh: () => controller.refreshTrend(_trendPeriod),
            filters: controller.trendFilters,
            onFiltersChanged: (filters) =>
                unawaited(controller.setTrendFilters(filters)),
            refreshSeconds: controller.trendRefreshSeconds,
            onRefreshSecondsChanged: (seconds) {
              controller.setTrendRefreshSeconds(seconds);
              _saveUsageChart();
            },
          );
    final activeRoutes = controller.routes.state.activeCount;
    final pages = <Widget>[
      if (_destination == 2)
        const SizedBox.shrink()
      else
        MonitorPage(
          instance: controller.selectedInstance,
          instances: controller.instances,
          routeState: controller.routes.state,
          summary: controller.summary,
          trendCard: trendCard,
          quotas: controller.quotas,
          quotaObservedAt: controller.usage.quotaObservedAt(
            controller.selectedInstance?.id ?? '',
          ),
          isSynchronizing: controller.isSynchronizing,
          isStale: controller.isStale,
          dashboard: _dashboard,
          follows: _quotaFollows.value,
          hideProviderAliases: _hideProviderAliases,
          lastUpdatedAt: controller.lastUpdatedAt,
          onRefresh: controller.refreshSelected,
          onRouteSelected: (id) => unawaited(_openRoute(id)),
          onAddGateway: () => unawaited(_openGatewayForm()),
          onSelectGateway: (id) => unawaited(controller.selectGateway(id)),
          onQuotas: _openQuotas,
          onManageGateways: () => _selectDestination(3),
        ),
      RouteListPage(
        instance: controller.selectedInstance,
        state: controller.routes.state,
        ledgerRows: _rows,
        onRouteSelected: (id) => unawaited(_openRoute(id)),
        onRefresh: controller.refreshSelected,
        onAddGateway: () => unawaited(_openGatewayForm()),
      ),
      if (_destination != 2)
        const SizedBox.shrink()
      else
        UsagePage(
          instance: gateway,
          trendCard: trendCard,
          ledgerKey: _ledgerKey,
          summary: controller.summaryFor(_period),
          period: _period,
          rows: _rows,
          isSynchronizing: controller.isSynchronizing || controller.settling,
          onPeriodChanged: (period) {
            setState(() => _period = period);
            controller.setTodayDetailsVisible(period == UsagePeriod.today);
            if (period == UsagePeriod.sevenDays) {
              unawaited(controller.refreshSummary(period));
            }
          },
          onRefresh: controller.refreshSelected,
          onRouteSelected: (id) => unawaited(_openRoute(id)),
          onShowLedgerChanged: (value) => setState(() => _showLedger = value),
          showLedger: _showLedger,
          onAddGateway: () => unawaited(_openGatewayForm()),
        ),
      SettingsPage(
        controller: controller,
        dashboard: _dashboard,
        onDashboardChanged: _saveDashboard,
        hideProviderAliases: _hideProviderAliases,
        onHideProviderAliasesChanged: _setHideProviderAliases,
        themeMode: widget.themeMode,
        onThemeModeChanged: widget.onThemeModeChanged,
        onManageWidgets:
            !kIsWeb && defaultTargetPlatform == TargetPlatform.android
            ? () => unawaited(_manageWidgets())
            : null,
        onManageFollows: controller.selectedInstance == null
            ? null
            : () => unawaited(_manageFollows(controller.selectedInstance!.id)),
        followCount: _quotaFollows.value
            .forGateway(controller.selectedInstance?.id ?? '')
            .length,
        onAddGateway: () => unawaited(_openGatewayForm()),
        onEditGateway: (instance) => unawaited(_openGatewayForm(instance)),
        onRefresh: () async {
          final g = controller.selectedInstance;
          if (g != null) await controller.testConnection(g);
        },
        onClearLocalData: () async {
          final id = controller.selectedInstance?.id;
          if (id == null) return;
          await controller.clearLocalReadings();
          await WidgetBridge.clear(id);
        },
      ),
    ];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _destination,
          children: [
            for (final (i, page) in pages.indexed)
              TickerMode(enabled: i == _destination, child: page),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _destination,
        onDestinationSelected: _selectDestination,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.monitor_heart_outlined),
            selectedIcon: Icon(Icons.monitor_heart_rounded),
            label: AppCopy.monitor,
          ),
          NavigationDestination(
            icon: Badge.count(
              count: activeRoutes,
              isLabelVisible: activeRoutes > 0,
              child: const Icon(Icons.alt_route_outlined),
            ),
            selectedIcon: Badge.count(
              count: activeRoutes,
              isLabelVisible: activeRoutes > 0,
              child: const Icon(Icons.alt_route_rounded),
            ),
            label: AppCopy.routes,
          ),
          const NavigationDestination(
            icon: Icon(Icons.data_usage_outlined),
            selectedIcon: Icon(Icons.data_usage_rounded),
            label: AppCopy.usage,
          ),
          const NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune_rounded),
            label: AppCopy.settings,
          ),
        ],
      ),
    );
  }
}

class GatewayFormPage extends StatefulWidget {
  const GatewayFormPage({super.key, required this.controller, this.instance});

  final MonitorController controller;
  final RemoteInstance? instance;

  @override
  State<GatewayFormPage> createState() => _GatewayFormPageState();
}

class _GatewayFormPageState extends State<GatewayFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _address;
  final _secret = TextEditingController();
  bool _obscureSecret = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.instance?.name ?? '');
    _address = TextEditingController(text: widget.instance?.address ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (widget.instance == null) {
        await widget.controller.addGateway(
          name: _name.text,
          address: _address.text,
          secret: _secret.text,
        );
      } else {
        await widget.controller.updateGateway(
          widget.instance!.id,
          name: _name.text,
          address: _address.text,
          secret: _secret.text.isEmpty ? null : _secret.text,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _remove() async {
    final instance = widget.instance;
    if (instance == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('移除网关'),
        content: Text('从此设备移除“${instance.name}”，并清除已保存的本地数据？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.controller.removeGateway(instance.id);
    if (mounted) Navigator.of(context).pop();
  }

  String? _required(String? value, String label) =>
      value == null || value.trim().isEmpty ? '请填写$label' : null;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.instance == null ? '添加网关' : '编辑网关'),
      actions: [
        if (widget.instance != null)
          IconButton(
            onPressed: _saving ? null : _remove,
            tooltip: '移除网关',
            icon: const Icon(Icons.delete_outline_rounded),
          ),
      ],
    ),
    body: Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          const Text('连接远端 Magpie', style: TextStyle(fontSize: 22)),
          const SizedBox(height: 8),
          const Text('使用远端 Magpie 的地址和只读监控密钥。密钥保存在设备安全存储中。'),
          const SizedBox(height: 24),
          TextFormField(
            controller: _name,
            enabled: !_saving,
            decoration: const InputDecoration(labelText: '名称'),
            validator: (value) => _required(value, '名称'),
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _address,
            enabled: !_saving,
            decoration: const InputDecoration(
              labelText: '网关地址',
              hintText: 'https://magpie.example:8317',
              helperText: '支持网关根地址或以 /v1 结尾的地址',
            ),
            validator: (value) {
              final required = _required(value, '网关地址');
              if (required != null) return required;
              try {
                gatewayBase(value!);
              } on FormatException catch (error) {
                return error.message;
              }
              return null;
            },
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _secret,
            enabled: !_saving,
            obscureText: _obscureSecret,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: '网关密钥',
              hintText: widget.instance == null ? null : '保持原密钥请留空',
              helperText: '用于读取路由、用量与额度',
              suffixIcon: IconButton(
                tooltip: _obscureSecret ? '显示密钥' : '隐藏密钥',
                onPressed: _saving
                    ? null
                    : () => setState(() => _obscureSecret = !_obscureSecret),
                icon: Icon(
                  _obscureSecret
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
            validator: (value) =>
                widget.instance == null ? _required(value, '网关密钥') : null,
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(
              _error!,
              style: TextStyle(color: MagpieColors.of(context).red),
            ),
          ],
          const SizedBox(height: 26),
          FilledButton(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            child: _saving
                ? const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 10),
                      Text('保存并检查连接…'),
                    ],
                  )
                : const Text('保存并检查连接'),
          ),
          const SizedBox(height: 16),
          Text(
            !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
                ? 'iPhone 局域网连接会使用“本地网络”权限。连接失败后，可在设置页查看各只读接口的状态码。'
                : '连接失败后，可在设置页查看各只读接口的状态码。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );
}
