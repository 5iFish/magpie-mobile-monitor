import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:magpie_monitor/main.dart';
import 'package:magpie_monitor/monitor/dashboard_preferences.dart';
import 'package:magpie_monitor/routes/route_attempt_path.dart';
import 'package:magpie_monitor/usage/usage_bucket_readout.dart';
import 'package:magpie_monitor/usage/usage_trend.dart';
import 'package:magpie_monitor/usage/usage_trend_card.dart';
import 'package:magpie_monitor/usage/usage_trend_plot.dart';
import 'package:magpie_monitor/usage/usage_trend_preferences.dart';

import 'support/usage_dashboard_fixture.dart';

void main() {
  final card = find.byType(UsageTrendCard);
  final plot = find.byType(UsageTrendPlot);
  late DashboardFixture f;

  Future<void> mount(
    WidgetTester tester, {
    Size size = const Size(410, 900),
    bool hidden = false,
    bool dark = false,
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    f = DashboardFixture();
    addTearDown(f.close);
    await f.controller.initialize();
    await tester.pumpWidget(
      MagpieApp(
        controller: f.controller,
        widgetSnapshotsReady: false,
        initialTheme: dark ? ThemeMode.dark : ThemeMode.light,
        initialUsageChart: UsageTrendPreferences(
          period: hidden ? UsageTrendPeriod.thirtyDays : UsageTrendPeriod.today,
        ),
        initialDashboard: DashboardPreferences.defaults.setVisible(
          DashboardModule.tokenUsage,
          !hidden,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tab(WidgetTester tester, String name) async {
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
  }

  testWidgets('resume reads the new zone before refreshing both tabs', (
    tester,
  ) async {
    const platform = MethodChannel('magpie.mobile/platform');
    final messenger = tester.binding.defaultBinaryMessenger;
    var zone = 'Asia/Shanghai';
    messenger.setMockMethodCallHandler(platform, (call) async => zone);
    addTearDown(() => messenger.setMockMethodCallHandler(platform, null));
    await mount(tester, size: const Size(410, 2000));
    await f.controller.updateTimeZone(zone);
    await f.controller.setTrendFilters({'agent': 'a0'});
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(plot));
    await tester.pump();
    final selected = tester.widget<UsageTrendPlot>(plot).selected;
    expect(selected, isNotNull);
    final previous = tester.widget<UsageTrendCard>(card).trend;
    f.usage.requestedZones.clear();
    f.usage.pending = Completer<void>();
    final lifecycle = tester.binding.handleAppLifecycleStateChanged;
    lifecycle(AppLifecycleState.inactive);
    lifecycle(AppLifecycleState.hidden);
    lifecycle(AppLifecycleState.paused);
    zone = 'America/New_York';
    lifecycle(AppLifecycleState.hidden);
    lifecycle(AppLifecycleState.inactive);
    lifecycle(AppLifecycleState.resumed);
    await tester.pump();
    expect(f.usage.requestedZones, [zone]);
    expect(f.controller.trendFor(UsageTrendPeriod.today), isNull);
    expect(plot, findsOneWidget);
    expect(tester.widget<UsageTrendPlot>(plot).selected, selected);
    expect(find.textContaining('以下暂为'), findsOneWidget);
    f.usage.pending!.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<UsageTrendCard>(card).trend, isNot(same(previous)));
    expect(tester.widget<UsageTrendPlot>(plot).selected, selected);
    await tab(tester, '用量');
    expect(tester.widget<UsageTrendPlot>(plot).selected, selected);
    expect(find.textContaining('统计口径 · 按网关周期'), findsOneWidget);
    expect(f.controller.trendFilters, {'agent': 'a0'});
    expect(f.usage.requestedZones, [zone]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'one live chart keeps the same selections and reads across tabs',
    (tester) async {
      await mount(tester);
      f.controller.setTrendRefreshSeconds(30);
      await tester.tap(find.text('近 7 天'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('折线图'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<UsageTrendMetric>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('费用').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<UsageTrendSplit>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('供应商').last);
      await tester.pumpAndSettle();
      await f.controller.setTrendFilters({'agent': 'a0'});
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('更多趋势选项'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('更多趋势选项'));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(find.text('纹理辅助')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(plot);
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(plot));
      await tester.pump();
      final before = tester.widget<UsageTrendCard>(card);
      final selected = tester.widget<UsageTrendPlot>(plot).selected;
      expect(selected, isNotNull);
      final point = before.trend!.series[selected!];
      final reads = f.usage.trendReads;
      for (final name in ['用量', '监控']) {
        await tab(tester, name);
        expect(card, findsOneWidget);
        expect(
          find.byType(UsageTrendPlot, skipOffstage: false),
          findsOneWidget,
        );
        final shown = tester.widget<UsageTrendCard>(card);
        expect(shown.trend, same(before.trend));
        expect(shown.split, UsageTrendSplit.provider);
        expect(shown.period, UsageTrendPeriod.sevenDays);
        expect(shown.metric, UsageTrendMetric.cost);
        expect(shown.chartStyle, UsageTrendChartStyle.line);
        expect(shown.filters, {'agent': 'a0'});
        expect(
          find.textContaining(before.trend!.pointRange(point)),
          findsOneWidget,
        );
        expect(find.text('费用（USD）'), findsOneWidget);
        expect(find.text('返回本周期'), findsOneWidget);
        expect(tester.widget<UsageTrendPlot>(plot).texture, isTrue);
        expect(tester.widget<UsageTrendPlot>(plot).selected, selected);
        expect(f.usage.trendReads, reads);
      }
      await tester.ensureVisible(find.byTooltip('打开请求账本'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('打开请求账本'));
      await tester.pumpAndSettle();
      expect(find.text('请求账本').hitTestable(), findsOneWidget);
      expect(find.text('Token 组成'), findsOneWidget);
      expect(find.textContaining('OpenAI · GPT-6'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'scrolled pages keep series expansion separate from scroll offset',
    (tester) async {
      await mount(tester);
      for (final name in ['用量', '监控']) {
        await tab(tester, name);
        await tester.ensureVisible(find.text('今天 · 模型用量'));
        await tester.pumpAndSettle();
        final more = find.textContaining('展开其余');
        await tester.ensureVisible(more);
        await tester.pumpAndSettle();
        await tester.tap(more);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final tile = find
            .descendant(
              of: find.byType(UsageBucketReadout),
              matching: find.byIcon(Icons.expand_more),
            )
            .last;
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(find.text('只看此系列'), findsOneWidget);
        await f.controller.setTrendFilters({'agent': 'a0'});
        await tester.pumpAndSettle();
        await f.controller.setTrendFilters({});
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('startup and direct tab changes share all reads', (tester) async {
    await mount(tester);
    await tab(tester, '用量');
    await tab(tester, '监控');
    expect(f.usage.trendReads, 1);
    expect(f.usage.summaryReads, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('returning to monitor restores the chart after a route resize', (
    tester,
  ) async {
    await mount(tester);
    final scroll = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    scroll.jumpTo(tester.getTopLeft(card).dy - 8);
    await tester.pump();
    final original = tester.getTopLeft(plot).dy;
    f.send('a');
    await tester.idle();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    expect(tester.getTopLeft(plot).dy, closeTo(original, 0.1));
    await tab(tester, '用量');
    await tester.tap(find.text('监控').last);
    await tester.pump();
    expect(tester.getTopLeft(plot).dy, closeTo(original, 0.1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('only visible trend polls, including when hidden on monitor', (
    tester,
  ) async {
    await mount(tester, hidden: true);
    expect(card, findsNothing);
    expect(f.usage.trendReads, 0);
    await tab(tester, '用量');
    expect(f.usage.trendReads, 1);
    expect(
      tester.widget<UsageTrendCard>(card).period,
      UsageTrendPeriod.thirtyDays,
    );
    await tester.pump(const Duration(seconds: 5));
    expect(f.usage.trendReads, 2);
    await tester.tap(find.byTooltip('刷新用量趋势'));
    await tester.pumpAndSettle();
    expect(f.usage.trendReads, 3);
    await tab(tester, '监控');
    await tester.pump(const Duration(seconds: 6));
    expect(f.usage.trendReads, 3);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'route additions and removals ease between real heights at the top',
    (tester) async {
      await mount(tester);
      final state = tester.state(card);
      double top() => tester.getTopLeft(card).dy;
      final idle = top();
      Future<void> transition(bool growing) async {
        final start = top();
        final paths = find.byType(RouteAttemptPath);
        final oldCount = paths.evaluate().length;
        await tester.idle();
        await tester.pump();
        expect(top(), closeTo(start, 0.1));
        await tester.pump(const Duration(milliseconds: 80));
        final middle = top();
        if (!growing) expect(paths, findsNWidgets(oldCount));
        await tester.pump(const Duration(milliseconds: 350));
        expect(middle, growing ? greaterThan(start) : lessThan(start));
        expect(top(), growing ? greaterThan(middle) : lessThan(middle));
        expect(tester.state(card), same(state));
        expect(tester.takeException(), isNull);
      }

      f.send('a');
      await transition(true);
      f.send('b');
      await transition(true);
      expect(find.byType(RouteAttemptPath), findsNWidgets(2));
      f.send('b', phase: 'dropped');
      await transition(false);
      f.send('a', phase: 'dropped');
      await transition(false);
      expect(top(), closeTo(idle, 0.1));
      expect(f.usage.trendReads, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'chart and selected bucket stay anchored throughout route changes and settlement',
    (tester) async {
      await mount(tester);
      await f.controller.setTrendFilters({'q': 'GPT'});
      await tester.pumpAndSettle();
      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      scroll.jumpTo(tester.getTopLeft(card).dy + 40);
      await tester.pump();
      final geometry = UsagePlotGeometry(
        tester.widget<UsageTrendPlot>(plot).trend,
        tester.getSize(plot).width,
      );
      await tester.tapAt(
        tester.getRect(plot).centerLeft + Offset(geometry.x(10), 0),
      );
      await tester.pump();
      final state = tester.state(card);
      final selected = tester.widget<UsageTrendPlot>(plot).selected;
      expect(selected, isNotNull);
      final original = tester.getTopLeft(plot);
      final readout = find.byType(UsageBucketReadout);
      final reading = find.descendant(
        of: readout,
        matching: find.text('25,828'),
      );
      final originalReading = tester.getRect(reading);
      Future<void> check([int ms = 0]) async {
        await tester.idle();
        await tester.pump(Duration(milliseconds: ms));
        expect(tester.takeException(), isNull);
        expect(tester.state(card), same(state));
        expect(tester.getTopLeft(plot).dy, closeTo(original.dy, 0.1));
        expect(tester.widget<UsageTrendPlot>(plot).selected, selected);
        expect(tester.getRect(reading), originalReading);
        expect(
          find.bySemanticsLabel('GPT-6 Codex，25,828 Token'),
          findsOneWidget,
        );
        expect(find.text('筛选 (1)'), findsOneWidget);
        expect(find.text('正在等待网关用量趋势'), findsNothing);
        expect(
          find.ancestor(
            of: plot,
            matching: find.byWidgetPredicate(
              (w) => w is Opacity && w.opacity < 1,
            ),
          ),
          findsNothing,
        );
      }

      f.send('a');
      await check();
      await check(80);
      await check(300);
      f.send('b');
      f.send('a', attempt: 2);
      await check();
      await check(70);
      await check(300);
      f.usage.pending = Completer<void>();
      f.send('b', phase: 'done');
      await check();
      expect(f.controller.trendIsLoading(UsageTrendPeriod.today), isTrue);
      await check(150);
      f.usage.pending!.complete();
      await check(16);
      await check(3300);
      await check(80);
      await check(300);
      for (final id in ['b', 'c', 'd', 'e', 'f', 'g', 'h']) {
        f.send(id);
      }
      await check();
      await check(100);
      await check(300);
      for (final id in ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']) {
        f.send(id, phase: 'dropped');
      }
      await check();
      await check(70);
      await check(300);
      for (var i = 0; i < 2; i++) {
        await check(5000);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('one pull refresh reads each summary and the shared trend once', (
    tester,
  ) async {
    await mount(tester);
    f.controller.setTrendRefreshSeconds(0);
    for (final name in ['用量', '监控']) {
      await tab(tester, name);
      final trends = f.usage.trendReads;
      final summaries = f.usage.summaryReads;
      await tester.dragFrom(const Offset(40, 140), const Offset(0, 460));
      await tester.pumpAndSettle();
      expect(f.usage.trendReads, trends + 1);
      expect(f.usage.summaryReads, summaries + 2);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'rapid route changes and returning from settings keep live slots',
    (tester) async {
      await mount(tester);
      final idle = tester.getTopLeft(card).dy;
      for (final phase in ['attempt', 'dropped', 'attempt']) {
        f.send('a', phase: phase);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 48));
      }
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(RouteAttemptPath), findsOneWidget);
      final one = tester.getTopLeft(card).dy;
      expect(one, greaterThan(idle));
      await tab(tester, '设置');
      await tester.tap(find.text('监控').last);
      await tester.pump();
      expect(tester.getTopLeft(card).dy, closeTo(one, 0.1));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.getTopLeft(card).dy, closeTo(one, 0.1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('reduced motion skips transitions and keeps the reading anchor', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await mount(tester);
    final scroll = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    scroll.jumpTo(tester.getTopLeft(card).dy + 40);
    await tester.pump();
    final original = tester.getTopLeft(plot).dy;
    final idleOffset = scroll.pixels;
    for (final phase in ['attempt', 'dropped']) {
      f.send('a', phase: phase);
      await tester.idle();
      await tester.pump();
      expect(
        scroll.pixels,
        phase == 'attempt' ? greaterThan(idleOffset) : closeTo(idleOffset, 0.1),
      );
      expect(tester.getTopLeft(plot).dy, closeTo(original, 0.1));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('narrow dark large text allows the two tabs to use the chart', (
    tester,
  ) async {
    await mount(tester, size: const Size(320, 800), dark: true, scale: 1.5);
    f.send('a');
    f.send('b');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);
    await tab(tester, '用量');
    await tester.ensureVisible(find.byTooltip('更多趋势选项'));
    await tester.pumpAndSettle();
    expect(plot, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
