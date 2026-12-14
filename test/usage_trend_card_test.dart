import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:magpie_monitor/app_theme.dart';
import 'package:magpie_monitor/usage/usage_bucket_readout.dart';
import 'package:magpie_monitor/usage/usage_models.dart';
import 'package:magpie_monitor/usage/usage_repository.dart';
import 'package:magpie_monitor/usage/token_format.dart';
import 'package:magpie_monitor/usage/usage_trend.dart';
import 'package:magpie_monitor/usage/usage_trend_card.dart';
import 'package:magpie_monitor/usage/usage_trend_plot.dart';

import 'support/usage_trend_fixture.dart';

void main() {
  final readout = find.byType(UsageBucketReadout);

  void viewport(WidgetTester tester, [Size size = const Size(410, 1800)]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Offset pointAt(WidgetTester tester, int index) {
    final plot = find.byType(UsageTrendPlot);
    final rect = tester.getRect(plot);
    final trend = tester.widget<UsageTrendPlot>(plot).trend;
    return rect.centerLeft +
        Offset(UsagePlotGeometry(trend, rect.width).x(index), 0);
  }

  Future<void> openTimes(WidgetTester tester) async {
    await tester.tap(find.byTooltip('更多趋势选项'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('时间明细'));
    await tester.pumpAndSettle();
  }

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
                    trend: shanghaiTrend(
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
      expect(find.textContaining('手机时间'), findsOneWidget);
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
      expect(find.textContaining('整体读数'), findsWidgets);
      expect(find.text('占比'), findsNothing);
      await openTimes(tester);
      expect(find.textContaining('时间明细 · 吞吐'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'selected hour aligns exact readings and uses only legend colors',
    (tester) async {
      viewport(tester);
      final trend = shanghaiTrend(usageTrendFixture(UsageTrendPeriod.today));
      await _pump(tester, trend: trend);
      final plot = find.byType(UsageTrendPlot);
      Finder cell(String label) =>
          find.descendant(of: readout, matching: find.text(label));
      final before = tester.getRect(readout);
      expect(cell('今天 · 模型用量'), findsOneWidget);
      expect(find.text('1.61M'), findsOneWidget);
      expect(find.byType(SelectableText), findsNWidgets(3));
      await tester.tapAt(pointAt(tester, 10));
      await tester.pumpAndSettle();
      expect(tester.widget<UsageTrendPlot>(plot).selected, 10);
      expect(cell('14:00–15:00 · 模型用量'), findsOneWidget);
      expect(find.text('1.61M'), findsOneWidget);
      expect(cell('113,714 Token · 占今日 7.1%'), findsOneWidget);
      expect(cell('22.7%'), findsOneWidget);
      expect(tester.getRect(readout), before);
      expect(find.bySemanticsLabel('Qwen Coder，19,308 Token'), findsOneWidget);
      expect(find.textContaining('1. Qwen Coder'), findsNothing);
      final colors = tester.widget<UsageTrendPlot>(plot).series;
      for (final item in colors.take(3)) {
        final row = find.byKey(ValueKey('model:${item.id}'));
        if (row.evaluate().isNotEmpty) {
          expect(
            tester
                .widget<Icon>(
                  find.descendant(of: row, matching: find.byIcon(Icons.circle)),
                )
                .color,
            item.color,
          );
        }
      }
      expect(cell('Token'), findsOneWidget);
      final first = cell('GPT-6 Codex');
      expect(
        tester.getTopLeft(first).dx,
        tester.getTopLeft(cell('Qwen Coder')).dx,
      );
      expect(
        tester.getTopLeft(first).dy,
        lessThan(tester.getTopLeft(cell('Qwen Coder')).dy),
      );
      expect(
        tester.getTopRight(cell('Token')).dx,
        tester.getTopRight(cell('19,308')).dx,
      );
      expect(
        tester.getTopRight(cell('25,828')).dx,
        tester.getTopRight(cell('19,308')).dx,
      );
      final number = tester.widget<SelectableText>(
        find.ancestor(
          of: cell('19,308'),
          matching: find.byType(SelectableText),
        ),
      );
      expect(
        number.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
      expect(number.textAlign, TextAlign.end);
      expect(tester.takeException(), isNull);

      await tester.dragFrom(pointAt(tester, 10), const Offset(90, 0));
      await tester.pumpAndSettle();
      expect(tester.widget<UsageTrendPlot>(plot).selected, 12);
      expect(cell('16:00–16:30 · 模型用量'), findsOneWidget);
      expect(cell('0 Token'), findsNothing);
      expect(cell('19,308'), findsNothing);
    },
  );

  for (final style in UsageTrendChartStyle.values) {
    testWidgets(
      '${style.name} taps toggle, dragging tracks, return resets the scope',
      (tester) async {
        viewport(tester);
        final trend = shanghaiTrend(usageTrendFixture(UsageTrendPeriod.today));
        await _pump(tester, trend: trend, style: style);
        final plot = find.byType(UsageTrendPlot);
        int? selection() => tester.widget<UsageTrendPlot>(plot).selected;
        final start = tester.getRect(plot);
        final tap = pointAt(tester, 10);
        await tester.tapAt(tap);
        await tester.pump();
        expect(selection(), 10);
        await tester.tapAt(tap);
        await tester.pump();
        expect(selection(), isNull);
        expect(find.text('今天 · 模型用量'), findsOneWidget);
        final drag = await tester.startGesture(pointAt(tester, 2));
        await drag.moveTo(pointAt(tester, 7));
        await tester.pump();
        expect(selection(), 7);
        await drag.moveTo(pointAt(tester, 10));
        await tester.pump();
        await drag.moveBy(const Offset(1, 0));
        await tester.pump();
        expect(selection(), 10);
        await drag.up();
        await tester.pumpAndSettle();
        expect(find.text('113,714 Token · 占今日 7.1%'), findsOneWidget);
        await tester.tap(find.text('返回今天'));
        await tester.pumpAndSettle();
        expect(selection(), isNull);
        expect(tester.getRect(plot), start);
        expect(find.textContaining('占今日'), findsNothing);
        expect(readout, findsOneWidget);
      },
    );
  }

  testWidgets(
    'rolling refresh tracks the selected instant and drops expired points',
    (tester) async {
      viewport(tester);
      const period = UsageTrendPeriod.last24Hours;
      final data = usageTrendFixture(period);
      final plot = find.byType(UsageTrendPlot);
      Future<void> refresh() => _pump(
        tester,
        trend: shanghaiTrend(data),
        period: period,
        filters: Map.of({'agent': 'a0'}),
      );
      await refresh();
      await tester.tapAt(pointAt(tester, 4));
      await tester.pump();
      final original = tester.widget<UsageBucketReadout>(readout).point!.time;
      final series = data['series'] as List;
      series.removeAt(0);
      await refresh();
      expect(tester.widget<UsageTrendPlot>(plot).selected, 3);
      expect(tester.widget<UsageBucketReadout>(readout).point!.time, original);
      series.removeRange(0, 4);
      await refresh();
      expect(tester.widget<UsageTrendPlot>(plot).selected, isNull);
      expect(find.text('24 小时 · 模型用量'), findsOneWidget);
      expect(find.text('返回本周期'), findsNothing);
    },
  );

  testWidgets(
    'daily drilldown uses one table, preserves the period KPI and clears only day',
    (tester) async {
      viewport(tester, const Size(430, 2400));
      const period = UsageTrendPeriod.sevenDays;
      var filters = {'agent': 'a0'};
      Future<void> refresh() => _pump(
        tester,
        trend: shanghaiTrend(usageTrendFixture(period, filters: filters)),
        period: period,
        filters: filters,
        onFiltersChanged: (next) => filters = next,
      );
      final kpi = find.byKey(const ValueKey('usage-period-value'));
      await refresh();
      final periodReading = tester.widget<Text>(kpi).data;
      await tester.tapAt(pointAt(tester, 2));
      await tester.pump();
      expect(find.textContaining('2026-12-09 04:00'), findsOneWidget);
      expect(find.textContaining('占本周期'), findsOneWidget);
      await tester.tap(find.text('查看当天完整统计'));
      await tester.pumpAndSettle();
      expect(filters, {'agent': 'a0', 'day': '2026-12-09'});
      await refresh();
      expect(readout, findsOneWidget);
      expect(tester.widget<Text>(kpi).data, periodReading);
      expect(find.textContaining('2026-12-09 04:00'), findsOneWidget);
      expect(find.text('查看当天完整统计'), findsNothing);
      await tester.tap(
        find
            .descendant(of: readout, matching: find.byIcon(Icons.expand_more))
            .first,
      );
      await tester.pump();
      expect(find.text('输入：'), findsOneWidget);
      await tester.tapAt(pointAt(tester, 3));
      await tester.pump();
      expect(find.textContaining('2026-12-10 04:00'), findsOneWidget);
      expect(find.text('输入：'), findsNothing);
      await tester.tap(find.text('返回本周期'));
      await tester.pump();
      expect(filters, {'agent': 'a0'});
      await refresh();
      expect(find.text('近 7 天 · 模型用量'), findsOneWidget);
      expect(tester.widget<Text>(kpi).data, periodReading);
    },
  );

  testWidgets('tapping the drilled day again returns to cycle ranking', (
    tester,
  ) async {
    viewport(tester, const Size(430, 2000));
    const period = UsageTrendPeriod.sevenDays;
    var filters = <String, String>{'agent': 'a0'};
    Future<void> refresh() => _pump(
      tester,
      trend: shanghaiTrend(usageTrendFixture(period, filters: filters)),
      period: period,
      filters: filters,
      onFiltersChanged: (next) => filters = next,
    );
    await refresh();
    await tester.tapAt(pointAt(tester, 3));
    await tester.pumpAndSettle();
    expect(find.textContaining('2026-12-10 04:00'), findsOneWidget);
    await tester.tap(find.text('查看当天完整统计'));
    await tester.pumpAndSettle();
    await refresh();
    expect(filters, {'agent': 'a0', 'day': '2026-12-10'});
    expect(
      tester.widget<UsageTrendPlot>(find.byType(UsageTrendPlot)).selected,
      3,
    );
    await tester.tapAt(pointAt(tester, 3));
    await tester.pump();
    expect(filters, {'agent': 'a0'});
    await refresh();
    expect(find.text('近 7 天 · 模型用量'), findsOneWidget);
    expect(tester.widget<UsageBucketReadout>(readout).point, isNull);
    expect(find.byType(UsageBucketReadout), findsOneWidget);
  });

  testWidgets(
    'all metrics and dimensions keep one scope and use gateway totals for shares',
    (tester) async {
      viewport(tester);
      final data = usageTrendFixture(UsageTrendPeriod.today);
      data['unpriced'] = 4;
      final trend = shanghaiTrend(data);
      final kpi = find.byKey(const ValueKey('usage-period-value'));
      final plot = find.byType(UsageTrendPlot);
      await _pump(tester, trend: trend);
      await tester.tapAt(pointAt(tester, 10));
      await tester.pump();
      for (final metric in UsageTrendMetric.values) {
        await _pump(tester, trend: trend, metric: metric);
        final expected = metric == UsageTrendMetric.tokens
            ? '1.61M'
            : formatUsageMetric(metric, trend.total.valueFor(metric));
        expect(tester.widget<Text>(kpi).data, expected);
        expect(tester.widget<UsageTrendPlot>(plot).metric, metric);
        expect(find.textContaining('4 次请求未计价'), findsOneWidget);
        expect(
          find.descendant(of: readout, matching: find.textContaining('%')),
          metric.isMean ? findsNothing : findsWidgets,
        );
        expect(find.text('占比'), metric.isMean ? findsNothing : findsOneWidget);
        expect(find.textContaining('14:00–15:00'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      for (final split in UsageTrendSplit.values) {
        await _pump(tester, trend: trend, split: split);
        expect(find.text('14:00–15:00 · ${split.label}用量'), findsOneWidget);
        expect(
          tester.widget<UsageBucketReadout>(readout).point,
          trend.series[10],
        );
        expect(
          find.descendant(of: readout, matching: find.text(split.label)),
          findsOneWidget,
        );
        expect(find.text('113,714 Token · 占今日 7.1%'), findsOneWidget);
      }
    },
  );

  testWidgets(
    'rankings sort, expand and filter model plus provider without leaking period details',
    (tester) async {
      viewport(tester, const Size(420, 2600));
      final data = usageTrendFixture(UsageTrendPeriod.today);
      var filters = {'agent': 'a0'};
      Future<void> refresh() => _pump(
        tester,
        trend: shanghaiTrend(data),
        filters: filters,
        split: UsageTrendSplit.modelAt,
        onFiltersChanged: (next) => filters = next,
      );
      await refresh();
      await tester.tap(find.text('展开其余 5 项'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsNWidgets(8));
      await tester.tap(find.byIcon(Icons.arrow_downward));
      await tester.pumpAndSettle();
      final amounts = tester
          .widgetList<SelectableText>(find.byType(SelectableText))
          .map((w) => int.parse(w.data!.replaceAll(',', '')))
          .toList();
      expect(amounts, orderedEquals(amounts.toList()..sort()));
      await tester.tap(find.text('收起明细'));
      await tester.pumpAndSettle();
      await tester.tapAt(pointAt(tester, 10));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_upward));
      await tester.pumpAndSettle();
      final first = find.descendant(
        of: readout,
        matching: find.text('GPT-6 Codex · OpenAI'),
      );
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(find.text('平均首字延迟：'), findsNothing);
      await tester.tap(find.text('只看此系列'));
      await tester.pump();
      expect(filters, {'agent': 'a0', 'provider': 'p1', 'model': 'model-4'});
      await refresh();
      expect(tester.widget<UsageBucketReadout>(readout).point, isNull);
      expect(find.text('筛选 (3)'), findsOneWidget);
      await tester.tap(find.text('清除筛选'));
      await tester.pump();
      expect(filters, isEmpty);
    },
  );

  testWidgets(
    'truncated shares use period and hour totals, missing parts never fall back',
    (tester) async {
      viewport(tester);
      final data = usageTrendFixture(UsageTrendPeriod.today);
      data['tokens'] = 2000000;
      data['series'][10]['tokens'] = 200000;
      data['series'][9]['by'].remove('model');
      await _pump(tester, trend: shanghaiTrend(data));
      await tester.tapAt(pointAt(tester, 10));
      await tester.pump();
      expect(find.text('200,000 Token · 占今日 10.0%'), findsOneWidget);
      expect(find.text('12.9%'), findsOneWidget);
      await tester.tapAt(pointAt(tester, 9));
      await tester.pump();
      expect(find.text('该时段没有模型明细'), findsOneWidget);
      expect(
        find.descendant(of: readout, matching: find.text('Qwen Coder')),
        findsNothing,
      );
      expect(find.text('占比'), findsNothing);
    },
  );

  testWidgets(
    'large period rankings load ten more rows at a time and retain pages on refresh',
    (tester) async {
      viewport(tester, const Size(410, 3000));
      final data = usageTrendFixture(UsageTrendPeriod.today, modelCount: 26);
      await _pump(tester, trend: shanghaiTrend(data));
      expect(find.byType(SelectableText), findsNWidgets(3));
      for (final count in [13, 23]) {
        await tester.tap(find.text('再显示 10 项'));
        await tester.pumpAndSettle();
        expect(find.byType(SelectableText), findsNWidgets(count));
      }
      await _pump(tester, trend: shanghaiTrend(data));
      expect(find.byType(SelectableText), findsNWidgets(23));
      await tester.tap(find.text('展开其余 3 项'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsNWidgets(26));
      await tester.tap(find.text('收起明细'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsNWidgets(3));
    },
  );

  testWidgets(
    '2x on a narrow screen keeps additive headers, navigation and values readable',
    (tester) async {
      viewport(tester, const Size(320, 1500));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final trend = shanghaiTrend(usageTrendFixture(UsageTrendPeriod.today));
      for (final metric in [
        UsageTrendMetric.cost,
        UsageTrendMetric.calls,
        UsageTrendMetric.traffic,
      ]) {
        await _pump(
          tester,
          trend: trend,
          metric: metric,
          split: UsageTrendSplit.modelAt,
        );
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.byType(UsageTrendPlot));
        await tester.pumpAndSettle();
        await tester.tapAt(pointAt(tester, 10));
        await tester.pumpAndSettle();
        expect(find.text('占比'), findsOneWidget);
        expect(
          find.descendant(of: readout, matching: find.text('模型 · 供应商')),
          findsOneWidget,
        );
        expect(find.textContaining('14:00–15:00'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.text('返回今天'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('返回今天'));
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets('time details and methodology do not change the selected hour', (
    tester,
  ) async {
    viewport(tester);
    final trend = shanghaiTrend(usageTrendFixture(UsageTrendPeriod.today));
    await _pump(tester, trend: trend);
    await tester.tapAt(pointAt(tester, 10));
    await tester.pumpAndSettle();
    await openTimes(tester);
    await tester.tap(find.text(trend.pointLabel(trend.series.first)));
    await tester.pumpAndSettle();
    expect(find.textContaining('04:00–05:00'), findsOneWidget);
    Navigator.of(tester.element(find.byType(BottomSheet))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多趋势选项'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('统计口径'));
    await tester.pumpAndSettle();
    expect(find.textContaining('每个时段最多列出 24 项'), findsOneWidget);
    Navigator.of(tester.element(find.byType(BottomSheet))).pop();
    await tester.pumpAndSettle();
    expect(tester.widget<UsageBucketReadout>(readout).point, trend.series[10]);
  });

  testWidgets(
    'gateway floor readings are labelled and never replace missing timing samples',
    (tester) async {
      viewport(tester);
      final data = usageTrendFixture(UsageTrendPeriod.today);
      data['by']['model'][0].addAll(<String, dynamic>{
        'floor_n': 200,
        'floor_ms': 1000,
        'floor_out': 99999,
      });
      final trend = shanghaiTrend(data);
      await _pump(tester, trend: trend, metric: UsageTrendMetric.speed);
      expect(find.text('≥99999.0'), findsOneWidget);
      expect(find.text('占比'), findsNothing);
      await tester.tapAt(pointAt(tester, 10));
      await tester.pump();
      expect(find.textContaining('≥'), findsNothing);
      expect(find.text('占比'), findsNothing);
    },
  );

  testWidgets(
    'the cost legend has no phantom fourth provider or numeric prefixes',
    (tester) async {
      viewport(tester);
      const period = UsageTrendPeriod.sevenDays;
      await _pump(
        tester,
        trend: shanghaiTrend(usageTrendFixture(period)),
        period: period,
        split: UsageTrendSplit.provider,
        metric: UsageTrendMetric.cost,
      );
      final series = tester
          .widget<UsageTrendPlot>(find.byType(UsageTrendPlot))
          .series;
      expect(series, hasLength(3));
      expect(find.bySemanticsLabel('图例 其他'), findsNothing);
      for (final provider in ['OpenAI', 'Google', 'Anthropic']) {
        expect(find.bySemanticsLabel('图例 $provider'), findsOneWidget);
      }
      expect(find.text('近 7 天费用（USD）'), findsOneWidget);
      expect(find.text('费用（USD）'), findsOneWidget);
    },
  );

  testWidgets(
    'a selected reading can be copied and updates in place after refresh',
    (tester) async {
      viewport(tester);
      final data = usageTrendFixture(UsageTrendPeriod.today);
      await _pump(tester, trend: shanghaiTrend(data));
      await tester.tapAt(pointAt(tester, 10));
      await tester.pumpAndSettle();
      final reading = find.text('25,828');
      final before = tester.getRect(reading);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = call.arguments['text'];
          }
          return null;
        },
      );
      final editor = tester.state<EditableTextState>(reading);
      editor.selectAll(SelectionChangedCause.keyboard);
      editor.copySelection(SelectionChangedCause.keyboard);
      await tester.pump();
      expect(copied, '25,828');
      await _pump(tester, trend: shanghaiTrend(data), loading: true);
      expect(tester.getRect(reading), before);
      data['series'][10]['by']['model']['model-4']['tokens'] = 25829;
      data['series'][10]['tokens'] = 113715;
      await _pump(tester, trend: shanghaiTrend(data));
      expect(tester.getRect(find.text('25,829')), before);
      expect(find.textContaining('113,715 Token'), findsOneWidget);
      expect(find.textContaining('14:00–15:00'), findsOneWidget);
    },
  );

  testWidgets(
    'rolling traffic keeps the timestamp and separates the total and row units',
    (tester) async {
      viewport(tester);
      const period = UsageTrendPeriod.last24Hours;
      final trend = shanghaiTrend(usageTrendFixture(period));
      await _pump(
        tester,
        trend: trend,
        period: period,
        metric: UsageTrendMetric.traffic,
      );
      final plot = find.byType(UsageTrendPlot);
      final x = UsagePlotGeometry(trend, tester.getSize(plot).width).x(12);
      await tester.tapAt(tester.getRect(plot).centerLeft + Offset(x, 0));
      await tester.pumpAndSettle();
      expect(find.textContaining('04:30:45–05:30:45'), findsOneWidget);
      expect(find.textContaining('3.3 MB'), findsOneWidget);
      expect(find.text('流量（KB）'), findsOneWidget);
      expect(find.text('720.0'), findsOneWidget);
      expect(find.bySemanticsLabel('Qwen Coder，720.0 KB'), findsOneWidget);
    },
  );

  testWidgets(
    'mixed latency units and missing samples survive the bucket sheet',
    (tester) async {
      viewport(tester);
      final data = usageTrendFixture(UsageTrendPeriod.today);
      data['series'][0]['by']['model']['model-1'].remove('timed');
      final trend = shanghaiTrend(data);
      await _pump(tester, trend: trend, metric: UsageTrendMetric.ttft);
      await openTimes(tester);
      await tester.tap(find.text(trend.pointLabel(trend.series.first)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('展开其余 5 项').last);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: readout, matching: find.textContaining(' ms')),
        findsWidgets,
      );
      expect(
        find.descendant(of: readout, matching: find.textContaining(' 秒')),
        findsWidgets,
      );
      expect(find.bySemanticsLabel('GPT-6，未提供'), findsOneWidget);
      expect(find.textContaining('整体读数'), findsWidgets);
      expect(find.text('占比'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'at 2x text a daily reading gives its zone and aggregate note full lines',
    (tester) async {
      viewport(tester, const Size(320, 800));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const period = UsageTrendPeriod.sevenDays;
      final trend = shanghaiTrend(usageTrendFixture(period));
      await _pump(
        tester,
        trend: trend,
        period: period,
        metric: UsageTrendMetric.speed,
      );
      final plot = find.byType(UsageTrendPlot);
      await tester.ensureVisible(plot);
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(plot));
      await tester.pumpAndSettle();
      expect(find.textContaining('手机时间'), findsOneWidget);
      expect(find.textContaining('整体读数'), findsOneWidget);
      expect(find.textContaining('Token/s'), findsWidgets);
      expect(find.text('占比'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'narrow dark large text preserves all 24 series, long names and large totals',
    (tester) async {
      viewport(tester, const Size(320, 800));
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const name = 'Claude-Sonnet-Extended-Context-2026-12-13 · 长名称测试';
      final data = usageTrendFixture(UsageTrendPeriod.today, modelCount: 26);
      data['by']['model'].first['name'] = name;
      data['series'][0]['tokens'] = 1234567890123;
      data['series'][0]['by']['model']['model-0']['tokens'] = 1234567000000;
      final trend = shanghaiTrend(data);
      await _pump(tester, trend: trend, brightness: Brightness.dark);
      final plot = find.byType(UsageTrendPlot);
      await tester.ensureVisible(plot);
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getRect(plot).centerLeft + const Offset(54, 0));
      await tester.pumpAndSettle();
      final values = find.descendant(
        of: readout,
        matching: find.byType(SelectableText),
      );
      expect(
        find.descendant(of: readout, matching: find.text(name)),
        findsOneWidget,
      );
      expect(find.textContaining('1,234,567,890,123 Token'), findsOneWidget);
      expect(find.text('1,234,567,000,000'), findsOneWidget);
      expect(values, findsNWidgets(4));
      final expand = find.text('展开其余 21 项');
      await tester.ensureVisible(expand);
      await tester.pumpAndSettle();
      await tester.tap(expand);
      await tester.pumpAndSettle();
      expect(values, findsNWidgets(25));
      await _pump(
        tester,
        trend: shanghaiTrend(data),
        brightness: Brightness.dark,
        loading: true,
      );
      expect(values, findsNWidgets(25));
      expect(find.textContaining('最多细分 24 项'), findsOneWidget);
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
          trend: shanghaiTrend(usageTrendFixture(UsageTrendPeriod.today)),
        );
        expect(find.byKey(const ValueKey('usage-trend-plot')), findsOneWidget);
        expect(find.text('今天 · 模型用量'), findsOneWidget);
        expect(find.byType(SelectableText), findsNWidgets(3));
        expect(tester.takeException(), isNull);
        final name = find.descendant(
          of: readout,
          matching: find.text('Qwen Coder'),
        );
        await tester.ensureVisible(name);
        await tester.pumpAndSettle();
        await tester.tap(name);
        await tester.pumpAndSettle();
        expect(find.text('平均首字延迟：'), findsOneWidget);
        expect(find.text('费用（USD）：'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('legend names wrap, expose no action and keep all series', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const name = 'Qwen Coder Extended Context Model 2026-12-13 Long Name';
    final data = usageTrendFixture(UsageTrendPeriod.today);
    ((data['by']['model'] as List).last as Map)['name'] = name;
    await _pump(tester, trend: shanghaiTrend(data));
    expect(find.byType(FilterChip), findsNothing);
    expect(find.byType(ChoiceChip), findsNWidgets(4));
    expect(find.textContaining('隐藏系列'), findsNothing);
    final plot = find.byType(UsageTrendPlot);
    final labels = tester.widget<UsageTrendPlot>(plot).series;
    expect(labels.first.label, name);
    expect(labels.last.label, '其他');
    for (final item in labels) {
      final label = find.bySemanticsLabel('图例 ${item.label}');
      expect(label, findsOneWidget);
      final semantics = tester.getSemantics(label).getSemanticsData();
      expect(semantics.hasAction(SemanticsAction.tap), isFalse);
      expect(semantics.flagsCollection.isButton, isFalse);
      final swatch = find.descendant(of: label, matching: find.byType(Icon));
      expect(tester.widget<Icon>(swatch).color, item.color);
      if (item.label == name) {
        expect(tester.getSize(label).height, greaterThan(30));
      }
      await tester.tapAt(tester.getCenter(label));
      await tester.pump();
      expect(
        tester.widget<UsageTrendPlot>(plot).series,
        hasLength(labels.length),
      );
    }
    expect(find.text('今天 · 模型用量'), findsOneWidget);
    expect(tester.takeException(), isNull);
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
      trend: shanghaiTrend(
        usageTrendFixture(UsageTrendPeriod.today, empty: true),
      ),
    );
    expect(find.text('当前周期没有已记录请求'), findsOneWidget);
    await _pump(
      tester,
      trend: shanghaiTrend(
        usageTrendFixture(UsageTrendPeriod.today, timed: false),
      ),
      metric: UsageTrendMetric.speed,
    );
    expect(find.text('当前周期没有已测吞吐样本'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('summary fallback uses device local date and time', (
    tester,
  ) async {
    final summary = UsageSummary.fromJson({
      'period': 'today',
      'since': '2026-12-13T16:00:00Z',
      'input': 17,
    });
    await _pump(tester, trend: null, summary: summary, loading: true);
    final local = formatLocalTimestamp(summary.since!);
    expect(find.textContaining('网关摘要起点（手机时间）$local；截止时间未提供'), findsOneWidget);
    expect(find.textContaining('T16:00:00'), findsNothing);
  });

  testWidgets(
    'keeps old frame dimmed and explicitly names its range during loading',
    (tester) async {
      final old = shanghaiTrend(usageTrendFixture(UsageTrendPeriod.today));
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
      final stock =
          Map<String, dynamic>.from(usageTrendFixture(UsageTrendPeriod.today))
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

      await _pump(tester, trend: shanghaiTrend(stock));
      await tester.pumpAndSettle();

      expect(find.textContaining('网关时区未知'), findsNothing);
      expect(find.textContaining('旧网关未提供时区和边界'), findsNothing);
      expect(find.textContaining('网关时区未提供'), findsNothing);
      expect(find.textContaining('截止时间未提供'), findsOneWidget);

      final plot = find.byKey(const ValueKey('usage-trend-plot'));
      await tester.tapAt(tester.getCenter(plot));
      await tester.pumpAndSettle();
      expect(find.textContaining('网关时区未提供'), findsNothing);
      expect(find.textContaining('UTC+8'), findsWidgets);

      await openTimes(tester);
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
  UsageSummary? summary,
  Brightness brightness = Brightness.light,
  UsageTrendPeriod period = UsageTrendPeriod.today,
  UsageTrendMetric metric = UsageTrendMetric.tokens,
  UsageTrendSplit split = UsageTrendSplit.model,
  UsageTrendChartStyle style = UsageTrendChartStyle.bars,
  Map<String, String> filters = const {},
  ValueChanged<Map<String, String>>? onFiltersChanged,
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
              summaryFallback: summary,
              trend: trend,
              period: period,
              split: split,
              filters: filters,
              onFiltersChanged: onFiltersChanged,
              metric: metric,
              chartStyle: style,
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
