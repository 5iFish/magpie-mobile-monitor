import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:magpie_monitor/app_theme.dart';
import 'package:magpie_monitor/connections/remote_instance.dart';
import 'package:magpie_monitor/monitor/dashboard_preferences.dart';
import 'package:magpie_monitor/monitor/monitor_page.dart';
import 'package:magpie_monitor/routes/route_monitor_state.dart';
import 'package:magpie_monitor/usage/usage_trend.dart';

import 'support/usage_trend_fixture.dart';

// 独立测试入口；生产 lib/main.dart 不引用此文件，release 也不允许运行它。
void main() {
  if (!kDebugMode) throw StateError('模拟数据入口仅供 debug 验证');
  runApp(const _FixtureApp());
}

class _FixtureApp extends StatefulWidget {
  const _FixtureApp();
  @override
  State<_FixtureApp> createState() => _FixtureAppState();
}

class _FixtureAppState extends State<_FixtureApp> {
  UsageTrendPeriod _period = UsageTrendPeriod.today;
  UsageTrendSplit _split = UsageTrendSplit.model;
  UsageTrendMetric _metric = UsageTrendMetric.tokens;
  UsageTrendChartStyle _style = UsageTrendChartStyle.bars;
  ThemeMode _theme = ThemeMode.light;
  Map<String, String> _filters = {};
  int _refresh = 5;
  UsageTrend get _trend =>
      UsageTrend.fromJson(usageTrendFixture(_period, filters: _filters));

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildMagpieTheme(Brightness.light),
    darkTheme: buildMagpieTheme(Brightness.dark),
    themeMode: _theme,
    home: Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Material(
              color: AppColors.amber.withValues(alpha: .14),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    const Icon(Icons.science_outlined, size: 16),
                    const SizedBox(width: 5),
                    const Expanded(
                      child: Text(
                        '模拟数据 · 非真实网关联调',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(
                        () => _theme = _theme == ThemeMode.dark
                            ? ThemeMode.light
                            : ThemeMode.dark,
                      ),
                      child: Text(_theme == ThemeMode.dark ? '浅色预览' : '深色预览'),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: MonitorPage(
                instance: const RemoteInstance(
                  id: 'fixture-gateway',
                  name: '演示网关',
                  address: 'http://fixture.invalid',
                  secretReference: '',
                  secretVersion: 1,
                ),
                routeState: RouteMonitorState.empty(),
                summary: null,
                trend: _trend,
                trendPeriod: _period,
                trendSplit: _split,
                trendMetric: _metric,
                trendChartStyle: _style,
                onTrendPeriodChanged: (period) => setState(() {
                  _period = period;
                  _filters.remove('day');
                }),
                onTrendSplitChanged: (split) => setState(() => _split = split),
                onTrendMetricChanged: (metric) =>
                    setState(() => _metric = metric),
                onTrendChartStyleChanged: (style) =>
                    setState(() => _style = style),
                trendFilters: _filters,
                onTrendFiltersChanged: (filters) =>
                    setState(() => _filters = filters),
                trendRefreshSeconds: _refresh,
                onTrendRefreshSecondsChanged: (seconds) =>
                    setState(() => _refresh = seconds),
                onTrendRefresh: () async {},
                quotas: const [],
                quotaObservedAt: null,
                isSynchronizing: false,
                isStale: false,
                lastUpdatedAt: DateTime.now(),
                onRefresh: () async {},
                onRouteSelected: (_) {},
                onAddGateway: () {},
                dashboard: const DashboardPreferences(
                  order: [
                    DashboardModule.tokenUsage,
                    DashboardModule.activeRoutes,
                    DashboardModule.quotas,
                  ],
                  hidden: {
                    DashboardModule.activeRoutes,
                    DashboardModule.quotas,
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
