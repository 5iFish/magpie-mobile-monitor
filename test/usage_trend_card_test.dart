import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:magpie_monitor/app_theme.dart';
import 'package:magpie_monitor/usage/usage_repository.dart';
import 'package:magpie_monitor/usage/usage_trend.dart';
import 'package:magpie_monitor/usage/usage_trend_card.dart';

import 'support/usage_trend_fixture.dart';

void main() {
  testWidgets(
    'range, chart, metrics, dimensions and touch readouts use real state',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var period = UsageTrendPeriod.today;
      var split = UsageTrendSplit.model;
      var metric = UsageTrendMetric.tokens;
      var style = UsageTrendChartStyle.bars;
      var filters = <String, String>{};
      await tester.pumpWidget(
        MaterialApp(
          theme: buildMagpieTheme(Brightness.light),
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                StatefulBuilder(
                  builder: (context, update) => UsageTrendCard(
                    trend: UsageTrend.fromJson(
                      usageTrendFixture(period, filters: filters),
                    ),
                    period: period,
                    split: split,
                    metric: metric,
                    chartStyle: style,
                    isLoading: false,
                    error: null,
                    filters: filters,
                    onPeriodChanged: (value) => update(() => period = value),
                    onSplitChanged: (value) => update(() => split = value),
                    onMetricChanged: (value) => update(() => metric = value),
                    onChartStyleChanged: (value) => update(() => style = value),
                    onFiltersChanged: (value) => update(() => filters = value),
                    onRefresh: () async {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('日界线 04:00'), findsOneWidget);
      expect(find.textContaining('2026-12-13 04:00:00'), findsOneWidget);
      expect(find.textContaining('2026-12-13 16:30:45'), findsOneWidget);

      await tester.tap(find.text('24 小时'));
      await tester.pumpAndSettle();
      expect(period, UsageTrendPeriod.last24Hours);
      expect(
        find.textContaining('滚动 24 小时 2026-12-12 16:30:45'),
        findsOneWidget,
      );
      await tester.tap(find.text('近 7 天'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2026-12-07 04:00:00'), findsOneWidget);
      await tester.tap(find.text('近 30 天'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2026-11-14 04:00:00'), findsOneWidget);
      await tester.tap(find.byTooltip('折线图'));
      await tester.pumpAndSettle();
      expect(style, UsageTrendChartStyle.line);

      await tester.tap(find.byType(DropdownButtonFormField<UsageTrendMetric>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('吞吐').last);
      await tester.pumpAndSettle();
      expect(metric, UsageTrendMetric.speed);
      await tester.tap(find.byType(DropdownButtonFormField<UsageTrendSplit>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('供应商').last);
      await tester.pumpAndSettle();
      expect(split, UsageTrendSplit.provider);
      final plot = find.byKey(const ValueKey('usage-trend-plot'));
      await tester.tapAt(tester.getCenter(plot));
      await tester.pumpAndSettle();
      expect(find.text('整体（不相加）：'), findsOneWidget);
      await tester.tap(find.text('时间桶明细'));
      await tester.pumpAndSettle();
      expect(find.textContaining('时间桶明细 · 吞吐'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets(
      '320dp ${brightness.name} keeps controls and named statistics readable',
      (tester) async {
        tester.view.physicalSize = const Size(320, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await _pump(
          tester,
          brightness: brightness,
          trend: UsageTrend.fromJson(usageTrendFixture(UsageTrendPeriod.today)),
        );
        expect(find.byKey(const ValueKey('usage-trend-plot')), findsOneWidget);
        expect(find.text('系列统计'), findsOneWidget);
        expect(find.byType(ExpansionTile), findsNWidgets(5));
        for (final tile in tester.widgetList<ExpansionTile>(
          find.byType(ExpansionTile),
        )) {
          expect((tile.title as Text).data, isNotEmpty);
        }
        expect(tester.takeException(), isNull);
        final row = find.byType(ExpansionTile).first;
        final title = (tester.widget<ExpansionTile>(row).title as Text).data!;
        await tester.scrollUntilVisible(
          find.text(title),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
        expect(find.text('平均首字延迟：'), findsOneWidget);
        expect(find.text('费用（USD）：'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('legend toggles keep statistics and can restore all series', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pump(
      tester,
      trend: UsageTrend.fromJson(usageTrendFixture(UsageTrendPeriod.today)),
    );
    final chips = find.byType(FilterChip);
    final count = chips.evaluate().length;
    for (var i = 0; i < count; i++) {
      await tester.ensureVisible(chips.at(i));
      await tester.tap(chips.at(i));
      await tester.pumpAndSettle();
    }
    expect(find.text('图表系列已隐藏，可在图例中恢复'), findsOneWidget);
    expect(find.text('系列统计'), findsOneWidget);
    await tester.tap(chips.first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('usage-trend-plot')), findsOneWidget);
  });

  testWidgets('missing metric, loading, error and empty states stay distinct', (
    tester,
  ) async {
    await _pump(tester, trend: null, loading: true);
    expect(find.text('正在等待网关用量趋势'), findsOneWidget);
    await _pump(
      tester,
      trend: null,
      error: const UsageSourceException(404, ''),
    );
    expect(find.textContaining('网关不支持用量趋势'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    await _pump(
      tester,
      trend: UsageTrend.fromJson(
        usageTrendFixture(UsageTrendPeriod.today, empty: true),
      ),
    );
    expect(find.text('当前周期没有已记录请求'), findsOneWidget);
    await _pump(
      tester,
      trend: UsageTrend.fromJson(
        usageTrendFixture(UsageTrendPeriod.today, timed: false),
      ),
      metric: UsageTrendMetric.speed,
    );
    expect(find.text('当前周期没有已测吞吐样本'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'keeps old frame dimmed and explicitly names its range during loading',
    (tester) async {
      final old = UsageTrend.fromJson(
        usageTrendFixture(UsageTrendPeriod.today),
      );
      await _pump(tester, trend: old);
      await _pump(
        tester,
        trend: null,
        period: UsageTrendPeriod.thirtyDays,
        loading: true,
      );
      expect(find.textContaining('以下暂为 今天 上次读数'), findsOneWidget);
      expect(find.byKey(const ValueKey('usage-trend-plot')), findsOneWidget);
    },
  );

  testWidgets(
    'stock magpie response without custom zone metadata shows no legacy warning',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final stock = Map<String, dynamic>.from(
        usageTrendFixture(UsageTrendPeriod.today),
      )
        ..remove('zone')
        ..remove('dayStart')
        ..remove('since')
        ..remove('until');
      final series = (stock['series'] as List)
          .cast<Map<String, dynamic>>()
          .asMap()
          .entries
          .map(
            (entry) => {
              ...entry.value,
              'label': entry.key.toString().padLeft(2, '0'),
              'time':
                  '2026-12-13T${entry.key.toString().padLeft(2, '0')}:00:00+08:00',
            },
          )
          .toList();
      stock['series'] = series;

      await _pump(tester, trend: UsageTrend.fromJson(stock));
      await tester.pumpAndSettle();

      expect(find.textContaining('网关时区未知'), findsNothing);
      expect(find.textContaining('旧网关未提供时区和边界'), findsNothing);
      expect(find.textContaining('网关时区未提供'), findsNothing);
      expect(
        find.text('统计范围 2026-12-13 00:00 — 23:00（UTC+8）'),
        findsOneWidget,
      );

      final plot = find.byKey(const ValueKey('usage-trend-plot'));
      await tester.tapAt(tester.getCenter(plot));
      await tester.pumpAndSettle();
      expect(find.textContaining('网关时区未提供'), findsNothing);
      expect(find.textContaining('UTC+8'), findsWidgets);

      await tester.tap(find.text('时间桶明细'));
      await tester.pumpAndSettle();
      expect(find.textContaining('网关时区未知'), findsNothing);
      expect(find.textContaining('旧网关未提供时区和边界'), findsNothing);
      expect(find.textContaining('网关时区未提供'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required UsageTrend? trend,
  Brightness brightness = Brightness.light,
  UsageTrendPeriod period = UsageTrendPeriod.today,
  UsageTrendMetric metric = UsageTrendMetric.tokens,
  bool loading = false,
  Object? error,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildMagpieTheme(brightness),
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            UsageTrendCard(
              trend: trend,
              period: period,
              split: UsageTrendSplit.model,
              metric: metric,
              chartStyle: UsageTrendChartStyle.bars,
              isLoading: loading,
              error: error,
              onPeriodChanged: (_) {},
              onSplitChanged: (_) {},
              onMetricChanged: (_) {},
              onChartStyleChanged: (_) {},
              onRefresh: () async {},
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
}
