import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:magpie_monitor/usage/usage_trend.dart';
import 'package:magpie_monitor/usage/usage_trend_card.dart';
import 'package:magpie_monitor/usage/usage_trend_plot.dart';

import 'support/usage_trend_fixture.dart';

void main() {
  test(
    'four ranges preserve server boundaries, day start and rolling minutes',
    () {
      for (final period in UsageTrendPeriod.values) {
        final trend = UsageTrend.fromJson(usageTrendFixture(period));
        expect(trend.period, period.query);
        expect(trend.zone, 'Asia/Shanghai');
        expect(trend.dayStart, 4);
        expect(trend.until, DateTime.utc(2026, 12, 13, 8, 30, 45));
        expect(trend.series.length, switch (period) {
          UsageTrendPeriod.today => 24,
          UsageTrendPeriod.last24Hours => 25,
          UsageTrendPeriod.sevenDays => 7,
          UsageTrendPeriod.thirtyDays => 30,
        });
        if (period == UsageTrendPeriod.today) {
          expect(trend.since, DateTime.utc(2026, 12, 12, 20));
          expect(trend.tick(trend.series.first), '04:00');
          expect(trend.pointRange(trend.series[10]), '14:00–15:00');
          expect(trend.pointRange(trend.series[12]), '16:00–16:30');
          final geometry = UsagePlotGeometry(trend, 400);
          expect(geometry.count, 13);
          expect(geometry.nearest(400), 12);
          expect(trend.hasStarted(trend.series[13]), isFalse);
        } else if (period == UsageTrendPeriod.last24Hours) {
          expect(
            trend.until!.difference(trend.since!),
            const Duration(hours: 24),
          );
          expect(trend.tick(trend.series.first), '16:30');
          expect(trend.rangeLabel, contains('16:30:45'));
          expect(
            trend.pointRange(trend.series.first),
            '2026-12-12 16:30:45–17:30:45',
          );
          expect(trend.pointRange(trend.series.last), '2026-12-13 16:30:45');
        } else {
          expect(trend.series.first.instant!.clock(4).hour, 4);
        }
      }
    },
  );

  test(
    'offset metadata preserves DST repeated hours without changing instants',
    () {
      final trend = UsageTrend.fromJson({
        'period': 'today',
        'zone': 'America/New_York',
        'dayStart': 0,
        'bucket': 'hour',
        'since': '2026-11-01T00:00:00-04:00',
        'until': '2026-11-01T03:00:00-05:00',
        'series': [
          {'time': '2026-11-01T01:00:00-05:00', 'label': '01', 'by': {}},
          {'time': '2026-11-01T01:00:00-04:00', 'label': '01', 'by': {}},
        ],
        'by': {},
      });
      expect(
        trend.series.last.time!.difference(trend.series.first.time!),
        const Duration(hours: 1),
      );
      expect(trend.until!.difference(trend.since!), const Duration(hours: 4));
      expect(trend.tick(trend.series.first), '01:00');
      expect(trend.tick(trend.series.last), '01:00');
      expect(trend.pointRange(trend.series.first), '01:00 UTC-4–01:00 UTC-5');
    },
  );

  test('unordered points sort; missing buckets are neither fabricated nor compressed', () {
    final trend = UsageTrend.fromJson({
      'period': 'today',
      'bucket': 'hour',
      'series': [
        {'time': '2026-12-13T10:00:00Z', 'by': {}},
        {'time': '2026-12-13T07:00:00Z', 'by': {}},
        {'time': '2026-12-13T08:00:00Z', 'by': {}},
      ],
      'by': {},
    });
    final geo = UsagePlotGeometry(trend, 400);
    expect(trend.series.length, 3);
    expect(geo.follows(1), isTrue);
    expect(geo.follows(2), isFalse);
    expect(trend.pointRange(trend.series[1]), '08:00');
    expect(trend.pointRange(trend.series[2]), '10:00');
    expect(geo.x(2) - geo.x(1), closeTo(2 * (geo.x(1) - geo.x(0)), .0001));
    expect(geo.nearest(geo.x(2)), 2);
  });

  test('invalid and duplicated timestamp responses fail explicitly', () {
    for (final series in [
      [
        {'time': 'invalid', 'by': {}},
      ],
      [
        {'time': '2026-12-13T08:00:00Z'},
        {'time': '2026-12-13T08:00:00Z'},
      ],
    ]) {
      expect(
        () => UsageTrend.fromJson({
          'period': 'today',
          'bucket': 'hour',
          'series': series,
          'by': {},
        }),
        throwsFormatException,
      );
    }
  });

  test(
    'cache prompt includes writes and removes unknown vendor prompt tokens',
    () {
      final total = UsageTrendTotals.fromJson({
        'calls': 5,
        'input': 100,
        'output': 50,
        'cache_read': 40,
        'cache_write': 10,
        'cache_unknown': 20,
        'timed': 2,
        'ttft_ms': 1500,
      });
      expect(total.tokens, 200);
      expect(total.cachePrompt, 130);
      expect(total.cacheHitRate, closeTo(40 / 130, 1e-9));
      expect(total.averageTtftMs, 750);
    },
  );

  test('unknown metrics are not zeros; explicit additive zero is retained', () {
    final missing = UsageTrendTotals.fromJson({'calls': 3});
    expect(missing.valueFor(UsageTrendMetric.tokens), isNull);
    expect(missing.valueFor(UsageTrendMetric.cost), isNull);
    expect(missing.valueFor(UsageTrendMetric.traffic), isNull);
    expect(missing.medianSpeed, isNull);
    expect(missing.averageTtftMs, isNull);
    expect(UsageTrendPart.zero.valueFor(UsageTrendMetric.tokens), 0);
    expect(UsageTrendPart.zero.valueFor(UsageTrendMetric.ttft), isNull);
  });

  test(
    'histogram median, single sample, old-server fallback and floors match Web',
    () {
      final median = UsageTrendTotals.fromJson({
        'decode_n': 2,
        'decode_out': 999999,
        'decode_ms': 5000,
        'rates': {
          's': {'399': 1, '400': 1},
        },
      });
      expect(
        median.medianSpeed,
        closeTo((math.pow(1.02, -.5) + math.pow(1.02, .5)) / 2, 1e-9),
      );
      final single = UsageTrendTotals.fromJson({
        'decode_n': 1,
        'decode_out': 100,
        'decode_ms': 2000,
        'rates': {
          's': {'400': 1},
        },
      });
      expect(single.medianSpeed, 50);
      final old = UsageTrendTotals.fromJson({
        'decode_out': 100,
        'decode_ms': 2000,
        'floor_n': 10,
        'floor_out': 8000,
        'floor_ms': 100000,
      });
      expect(old.medianSpeed, 50);
      expect(old.medianFloor, 80);
      expect(old.valueFor(UsageTrendMetric.speed, ranking: true), 80);
    },
  );

  test('cost ignores roundoff but retains a real tiny fourth provider', () {
    final data = usageTrendFixture(UsageTrendPeriod.sevenDays);
    List<UsagePlotSeries> plot() {
      final trend = UsageTrend.fromJson(data);
      const split = UsageTrendSplit.provider;
      final groups = trend.by[split.query]!;
      return usagePlotSeries(
        trend,
        split,
        UsageTrendMetric.cost,
        groups,
        UsageSeriesRegistry().register(split, groups),
        usageLightSeries,
        Colors.grey,
      );
    }

    expect(plot(), hasLength(3));
    const tiny = 1e-10;
    data['by']['provider'].add({'id': 'extra', 'cost': tiny});
    final point = data['series'].first;
    point['cost'] += tiny;
    point['by']['provider']['extra'] = <String, num>{'cost': tiny};
    final extra = plot().last;
    expect(extra.id, '::other');
    expect(extra.values.first, closeTo(tiny, 1e-15));
    expect(extra.values.skip(1), everyElement(0));
    expect(formatUsageMetric(UsageTrendMetric.cost, tiny), isNot(r'$0.0000'));
    // Even when the total no longer has precision to include this part,
    // an explicit nonzero fourth value must not be discarded as noise.
    point['cost'] -= tiny;
    point['by']['provider']['extra']['cost'] = 1e-20;
    expect(plot().last.values.first, 1e-20);
  });

  test('line additive zeros continue; timing gaps remain null; Other preserves totals', () {
    final trend = UsageTrend.fromJson(
      usageTrendFixture(UsageTrendPeriod.today),
    );
    final groups = trend.by['model']!;
    final registry = UsageSeriesRegistry();
    final slots = registry.register(UsageTrendSplit.model, groups);
    final tokenSeries = usagePlotSeries(
      trend,
      UsageTrendSplit.model,
      UsageTrendMetric.tokens,
      groups,
      slots,
      usageLightSeries,
      Colors.grey,
    );
    expect(tokenSeries.length, 4);
    for (var i = 0; i < trend.series.length; i++) {
      expect(
        tokenSeries.fold<double>(0, (sum, s) => sum + (s.values[i] ?? 0)),
        trend.series[i].tokens,
      );
    }
    expect(tokenSeries.first.values.last, isNull);
    expect(tokenSeries.first.values[12], isNotNull);
    final timings = usagePlotSeries(
      trend,
      UsageTrendSplit.model,
      UsageTrendMetric.ttft,
      groups,
      slots,
      usageLightSeries,
      Colors.grey,
    );
    expect(timings.first.values.last, isNull);
    expect(timings.last.id, '::overall');
  });

  test(
    'series identity survives sorting, filtering and adding many more entities',
    () {
      final groups = UsageTrend.fromJson(
        usageTrendFixture(UsageTrendPeriod.today),
      ).by['model']!;
      final registry = UsageSeriesRegistry();
      final before = registry.register(UsageTrendSplit.model, groups);
      expect(before.values.where((s) => s >= 0).length, 3);
      final after = registry.register(
        UsageTrendSplit.model,
        groups.reversed.skip(2).toList(),
      );
      for (final group in groups) {
        expect(after[group.id], before[group.id]);
      }
      final more = UsageTrend.fromJson(
        usageTrendFixture(UsageTrendPeriod.today, modelCount: 30),
      ).by['model']!;
      final latest = registry.register(UsageTrendSplit.model, more);
      for (final group in groups) {
        expect(latest[group.id], before[group.id]);
      }
    },
  );

  test('API truncated tail is not fabricated as a zero time series', () {
    final group = UsageTrendGroup.fromJson({
      'id': 'tail',
      'name': 'Tail',
      'input': 100,
      'output': 0,
      'cache_read': 0,
      'cache_write': 0,
      'calls': 1,
    });
    final trend = UsageTrend.fromJson({
      'period': 'today',
      'bucket': 'hour',
      'series': [
        {
          'time': '2026-12-13T00:00:00Z',
          'input': 100,
          'output': 0,
          'cache_read': 0,
          'cache_write': 0,
          'by': {'model': {}},
        },
      ],
      'by': {},
    });
    final series = usagePlotSeries(
      trend,
      UsageTrendSplit.model,
      UsageTrendMetric.tokens,
      [group],
      {'tail': 0},
      usageLightSeries,
      Colors.grey,
    );
    expect(series.single.id, '::other');
    expect(series.single.values, [100]);
  });

  test(
    'daily drill-down keeps chartBy and entire timeline separate from totals',
    () {
      final trend = UsageTrend.fromJson(
        usageTrendFixture(
          UsageTrendPeriod.sevenDays,
          filters: {'day': '2026-12-10'},
        ),
      );
      expect(trend.day, '2026-12-10');
      expect(trend.series.length, 7);
      expect(trend.chartBy['model'], isNotEmpty);
      final all = trend.chartBy['model']!.fold<int>(
        0,
        (sum, g) => sum + g.tokens,
      );
      final selected = trend.by['model']!.fold<int>(
        0,
        (sum, g) => sum + g.tokens,
      );
      expect(selected, trend.total.tokens);
      expect(all, greaterThan(selected));
    },
  );

  test(
    'fresh response bounds never regenerate or reposition cached series',
    () {
      final payload = usageTrendFixture(UsageTrendPeriod.last24Hours);
      final old = UsageTrend.fromJson(payload);
      final newer = UsageTrend.fromJson({
        ...payload,
        'since': '2026-12-12T15:30:45+04:00',
        'until': '2026-12-13T15:30:45+04:00',
      });
      expect(newer.since, isNot(old.since));
      expect(newer.series.map((p) => p.time), old.series.map((p) => p.time));
      final a = UsagePlotGeometry(old, 400), b = UsagePlotGeometry(newer, 400);
      for (var i = 0; i < old.series.length; i++) {
        expect(b.x(i), a.x(i));
      }
    },
  );

  test('monotone interpolation stays between the original extrema', () {
    const points = [Offset(0, 0), Offset(10, 80), Offset(20, 0), Offset(30, 0)];
    final path = usageMonotonePath(points);
    for (final metric in path.computeMetrics()) {
      for (double i = 0; i < metric.length; i += .1) {
        final position = metric.getTangentForOffset(i)!.position;
        expect(position.dy, inInclusiveRange(-.001, 80.001));
      }
    }
  });

  test('stock magpie response without zone/since/until renders clean offset range and bucket labels', () {
    final today = UsageTrend.fromJson({
      'period': 'today',
      'bucket': 'hour',
      'calls': 12,
      'input': 100,
      'output': 50,
      'cache_read': 0,
      'cache_write': 0,
      'series': [
        {'time': '2026-12-13T00:00:00+08:00', 'label': '00', 'by': {}},
        {'time': '2026-12-13T01:00:00+08:00', 'label': '01', 'by': {}},
        {'time': '2026-12-13T23:00:00+08:00', 'label': '23', 'by': {}},
      ],
      'by': {},
    });
    expect(today.hasBounds, isFalse);
    expect(today.zoneLabel, isEmpty);
    expect(today.rangeLabel, '统计范围 2026-12-13 00:00 — 23:00（UTC+8）');
    expect(today.rangeLabel, isNot(contains('旧网关')));
    expect(today.pointLabel(today.series[1]), '2026-12-13 01:00 UTC+8');
    expect(today.pointLabel(today.series[1]), isNot(contains('未提供')));
    expect(today.tick(today.series[1]), '01:00');

    final shifted = UsageTrend.fromJson({
      'period': 'today',
      'bucket': 'hour',
      'calls': 4,
      'input': 40,
      'output': 20,
      'cache_read': 0,
      'cache_write': 0,
      'series': [
        {'time': '2026-12-13T00:00:00+04:00', 'label': '04', 'by': {}},
        {'time': '2026-12-13T23:00:00+04:00', 'label': '03', 'by': {}},
      ],
      'by': {},
    });
    expect(shifted.zoneLabel, 'UTC+8 · 日界线 04:00');
    expect(
      shifted.rangeLabel,
      '统计范围 2026-12-13 04:00 — 2026-12-14 03:00（UTC+8）',
    );
    expect(shifted.pointLabel(shifted.series.first), '2026-12-13 04:00 UTC+8');

    final rolling = UsageTrend.fromJson({
      'period': 'last:24h',
      'bucket': 'hour',
      'calls': 5,
      'input': 50,
      'output': 25,
      'cache_read': 0,
      'cache_write': 0,
      'series': [
        {'time': '2026-12-12T06:15:30Z', 'label': '06', 'by': {}},
        {'time': '2026-12-13T06:15:30Z', 'label': '06', 'by': {}},
      ],
      'by': {},
    });
    expect(rolling.zoneLabel, isEmpty);
    expect(
      rolling.rangeLabel,
      '滚动 24 小时 2026-12-12 06:15 — 2026-12-13 06:15（UTC）',
    );
    expect(rolling.pointLabel(rolling.series.first), '2026-12-12 06:15:30 UTC');

    final week = UsageTrend.fromJson({
      'period': '7d',
      'bucket': 'day',
      'calls': 9,
      'input': 90,
      'output': 45,
      'cache_read': 0,
      'cache_write': 0,
      'series': [
        {'time': '2026-12-07T00:00:00+08:00', 'label': 'Dec 7', 'by': {}},
        {'time': '2026-12-13T00:00:00+08:00', 'label': 'Dec 13', 'by': {}},
      ],
      'by': {},
    });
    expect(week.zoneLabel, isEmpty);
    expect(week.rangeLabel, '统计范围 2026-12-07 — 2026-12-13（UTC+8）');
    expect(week.tick(week.series.first), '12/7');
    expect(week.pointLabel(week.series.first), '2026-12-07 UTC+8');
  });
}
