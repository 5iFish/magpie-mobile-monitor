import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/connections/remote_client.dart';
import 'package:magpie_monitor/connections/remote_instance.dart';
import 'package:magpie_monitor/usage/usage_models.dart';
import 'package:magpie_monitor/usage/usage_repository.dart';
import 'package:magpie_monitor/usage/usage_time_zone.dart';
import 'package:magpie_monitor/usage/usage_trend.dart';

import 'support/usage_trend_fixture.dart';

const _gateway = RemoteInstance(
  id: 'demo',
  name: 'demo',
  address: 'http://demo.invalid',
  secretReference: '',
  secretVersion: 1,
);

// Device Dec 15, UTC+8. The stock gateway's day changes at 08:00 here.
final _midnight = DateTime.utc(2026, 12, 14, 16);
final _rows = [
  (DateTime.utc(2026, 12, 14, 15, 59), 'old', 900),
  (_midnight, 'A', 11),
  (DateTime.utc(2026, 12, 14, 23, 59), 'B', 22),
  (DateTime.utc(2026, 12, 15), 'A', 44),
  (DateTime.utc(2026, 12, 15, 0, 31), 'later', 88),
];

// Stock /usage/requests: tz is ignored, totals cover all matching rows,
// `by` keeps alternatives for the selected dimension and rows are newest first.
// No zone, since, until or dayStart in this response.
class _Stock extends Fake implements RemoteClient {
  _Stock(this.now, {this.adjust, this.gatewayOffset = Duration.zero});
  final void Function(Map<String, dynamic>)? adjust;
  final Duration gatewayOffset;
  final records = [..._rows];
  RemoteUsageSource source([
    UsageLocalTime Function(DateTime) local = shanghaiTime,
  ]) => RemoteUsageSource(this, clock: () => now, local: local);

  DateTime now;
  final queries = <Map<String, String>>[];

  @override
  Future<RemoteResponse> get(RemoteInstance instance, String endpoint) async {
    final uri = Uri.parse(endpoint);
    expect(uri.path, '/v1/magpie/usage/requests');
    final q = uri.queryParameters;
    queries.add(q);
    final period = q['period']!;
    final clock = now.add(gatewayOffset);
    final day = DateTime.utc(clock.year, clock.month, clock.day);
    final start =
        (period == 'today'
                ? day
                : DateTime.parse('${period.split('..').first}Z'))
            .subtract(gatewayOffset);
    final end =
        (period == 'today'
                ? day.add(const Duration(days: 1))
                : DateTime.parse('${period.split('..').last}Z'))
            .subtract(gatewayOffset);
    final all = records.where(
      (r) => !r.$1.isAfter(now) && !r.$1.isBefore(start) && r.$1.isBefore(end),
    );
    final rows = all.where((r) => q['model'] == null || q['model'] == r.$2);
    Map<String, num> sums(Iterable<(DateTime, String, int)> items) {
      final tokens = items.fold(0, (sum, r) => sum + r.$3);
      return {
        'input': tokens - 3 * items.length,
        'output': items.length,
        'cache_read': items.length,
        'cache_write': items.length,
        'calls': items.length,
        'cost': tokens * .01,
        'timed': items.length,
        'decode_n': items.length,
        'decode_ms': 1000 * items.length,
        'decode_out': tokens,
        'ttft_ms': 10 * tokens,
        'up_bytes': tokens * 2,
        'down_bytes': tokens,
      };
    }

    Map<String, dynamic> groups(Iterable<(DateTime, String, int)> items) => {
      for (final key in items.map((r) => r.$2).toSet())
        key: sums(items.where((r) => r.$2 == key)),
    };
    // The original gateway uses the first clock hour for the labels,
    // and the exact requested start for the elapsed-hour cells.
    final shift = Duration(minutes: start.add(gatewayOffset).minute);
    Map<String, dynamic> hour(DateTime t) {
      final cell = t.add(shift);
      final batch = rows.where(
        (r) =>
            !r.$1.isBefore(cell) &&
            r.$1.isBefore(cell.add(const Duration(hours: 1))),
      );
      final stamp = t
          .add(gatewayOffset)
          .toIso8601String()
          .replaceFirst('Z', gatewayOffset == Duration.zero ? 'Z' : '+05:30');
      return {
        'time': stamp,
        ...sums(batch),
        'by': {'model': groups(batch)},
      };
    }

    final payload = <String, dynamic>{
      'period': period,
      'bucket': 'hour',
      ...sums(rows),
      'total': rows.length,
      'rows': [
        if (rows.isNotEmpty) {'t': rows.last.$1.toIso8601String()},
      ],
      'by': {
        'model': [
          for (final g in groups(all).entries) {'id': g.key, ...g.value as Map},
        ],
      },
      'series': [
        for (
          var t = start.subtract(shift);
          t.isBefore(end);
          t = t.add(const Duration(hours: 1))
        )
          hour(t),
      ],
    };
    if (period != 'today') adjust?.call(payload);
    return RemoteResponse(
      statusCode: 200,
      headers: const {},
      body: jsonEncode(payload),
    );
  }
}

void main() {
  for (final (now, tokens) in [
    (DateTime.utc(2026, 12, 14, 23, 59, 30), 33),
    (DateTime.utc(2026, 12, 15, 0, 30), 77),
  ]) {
    test('Shanghai today through $now starts at local midnight', () async {
      final client = _Stock(now);
      final trend = await client.source().readTrend(
        _gateway,
        UsageTrendPeriod.today,
        timeZone: 'Asia/Shanghai',
      );
      expect(trend.total.tokens, tokens, reason: client.queries.toString());
      expect(trend.series.first.time, _midnight);
      expect(trend.tick(trend.series.first), '00:00');
      expect(trend.series.first.tokens, 11);
      expect(trend.series[1].tokens, 0);
      expect(trend.series[7].tokens, 22);
      expect(trend.by['model']!.map((g) => g.id), ['A', 'B']);
      final calls = tokens == 33 ? 2 : 3;
      expect(trend.series, hasLength(calls == 3 ? 9 : 8));
      expect(trend.since, _midnight);
      expect(trend.until, now);
      expect(trend.total.calls, calls);
      expect(trend.total.cost, closeTo(tokens * .01, .0001));
      expect(trend.total.averageTtftMs, 10 * tokens / calls);
      expect(trend.total.medianSpeed, tokens / calls);
      expect(trend.total.trafficBytes, 3 * tokens);
      expect(trend.by['model']!.first.tokens, tokens - 22);
      expect(trend.series[7].by['model']!['B']!.tokens, 22);
      if (calls == 3) expect(trend.series[8].by['model']!['A']!.tokens, 44);
      expect(client.queries.map((q) => q['period']), [
        'today',
        '2026-12-14T16:00..2026-12-15T00:${calls == 3 ? '31' : '00'}',
      ]);
      final summary = UsageSummary.localToday(trend);
      expect(summary.allTokens, tokens);
      expect(summary.input, tokens - calls * 3);
      expect(summary.until, now);
      final ledger = ledgerRowsForPeriod(
        [
          for (final (t, model, input) in _rows)
            UsageLedgerRow.fromJson({
              't': t.toIso8601String(),
              'model': model,
              'input': input,
            }),
        ],
        UsagePeriod.today,
        now: now,
        local: shanghaiTime,
        periodStart: DateTime.utc(now.year, now.month, now.day),
      );
      expect(ledger.map((row) => row.input), [11, 22, if (calls == 3) 44]);
    });
  }
  test(
    'filters retain menu choices but narrow totals, ranking and hourly parts',
    () async {
      final client = _Stock(DateTime.utc(2026, 12, 15, 0, 30));
      final source = client.source();
      final trend = await source.readTrend(
        _gateway,
        UsageTrendPeriod.today,
        timeZone: '',
        filters: {'model': 'A', 'day': '2026-12-15'},
      );
      expect(
        client.queries,
        everyElement(
          allOf(
            containsPair('model', 'A'),
            isNot(contains('day')),
            containsPair('limit', '1'),
          ),
        ),
      );
      expect(trend.total.tokens, 55);
      expect(trend.total.calls, 2);
      expect(trend.by['model']!.single.tokens, 55);
      expect(trend.options['model']!.map((e) => e.id), ['A', 'B']);
      expect(trend.series[7].tokens, 0);
      expect(trend.series[8].by['model']!['A']!.tokens, 44);
      final all = await source.readTrend(
        _gateway,
        UsageTrendPeriod.today,
        timeZone: '',
      );
      expect(all.total.tokens, 77);
      expect(client.queries, hasLength(3));
    },
  );

  test(
    'first hour can be explicitly empty even when first activity is after 8',
    () async {
      final client = _Stock(DateTime.utc(2026, 12, 15, 0, 30))
        ..records.removeWhere((r) => r.$2 != 'A' || r.$3 == 11);
      final trend = await client.source().readTrend(
        _gateway,
        UsageTrendPeriod.today,
        timeZone: '',
      );
      expect(trend.tick(trend.series.first), '00:00');
      expect(trend.series.first.tokens, 0);
      expect(trend.series.last.tokens, 44);
      expect(trend.total.tokens, 44);
    },
  );

  test(
    'exact midnight, previous day, cutoff and zone changes never reuse totals',
    () async {
      final client = _Stock(_midnight.subtract(const Duration(seconds: 1)));
      var offset = const Duration(hours: 8);
      final source = client.source(
        (t) => UsageLocalTime(t.add(offset), offset),
      );
      Future<UsageTrend> read(String zone) =>
          source.readTrend(_gateway, UsageTrendPeriod.today, timeZone: zone);
      expect((await read('Asia/Shanghai')).total.tokens, 900);
      client.now = _midnight;
      final first = await read('Asia/Shanghai');
      expect(first.series.single.tokens, 11);
      expect(first.since, _midnight);
      expect(client.queries[2]['period'], 'today');
      client.now = DateTime.utc(2026, 12, 15);
      expect((await read('Asia/Shanghai')).total.tokens, 77);
      offset = const Duration(hours: -5);
      final west = await read('America/New_York');
      expect(west.since, DateTime.utc(2026, 12, 14, 5));
      expect(west.total.tokens, 977);
      expect(west.tick(west.series.first), '00:00');
      expect(client.queries[5]['period'], 'today');
    },
  );

  for (final (spring, change) in [
    (true, DateTime.utc(2026, 3, 8, 7)),
    (false, DateTime.utc(2026, 11, 1, 6)),
  ]) {
    test(
      'New York local midnight uses the pre-DST offset, spring=$spring',
      () async {
        UsageLocalTime local(DateTime t) {
          final offset = Duration(
            hours: t.isBefore(change) == spring ? -5 : -4,
          );
          return UsageLocalTime(t.add(offset), offset);
        }

        final client = _Stock(change.add(const Duration(minutes: 12)))
          ..records.clear();
        final midnight = change.subtract(const Duration(hours: 2));
        client.records.addAll([
          (midnight.subtract(const Duration(seconds: 1)), 'old', 900),
          (midnight, 'A', 11),
          (change.subtract(const Duration(minutes: 10)), 'A', 22),
          (change, 'B', 44),
        ]);
        final trend = await client
            .source(local)
            .readTrend(
              _gateway,
              UsageTrendPeriod.today,
              timeZone: 'America/New_York',
            );
        expect(trend.since, midnight);
        expect(trend.total.tokens, 77);
        expect(
          trend.series.map(trend.tick),
          spring
              ? ['00:00', '01:00', '03:00']
              : ['00:00', '01:00 UTC-4', '01:00 UTC-5'],
        );
      },
    );
  }

  test('half-hour gateway offset uses actual cell start and excludes previous minute', () async {
    final client = _Stock(
      DateTime.utc(2026, 12, 15, 0, 30),
      gatewayOffset: const Duration(hours: 5, minutes: 30),
    );
    final trend = await client.source().readTrend(
      _gateway,
      UsageTrendPeriod.today,
      timeZone: '',
    );
    expect(client.queries.last['period'], '2026-12-14T21:30..2026-12-15T06:01');
    expect(trend.since, _midnight);
    expect(trend.total.tokens, 77);
    expect(trend.series[7].tokens, 22);
    expect(trend.series[8].tokens, 44);
  });

  test(
    'includes a settlement made while the same-minute response was in flight',
    () async {
      final started = DateTime.utc(2026, 12, 15, 0, 30);
      final received = started.add(const Duration(seconds: 3));
      final client = _Stock(received);
      client.records.insert(4, (
        started.add(const Duration(seconds: 2)),
        'A',
        5,
      ));
      final source = RemoteUsageSource(
        client,
        clock: () => client.queries.length < 2 ? started : received,
        local: shanghaiTime,
      );
      final result = await source.readTrend(
        _gateway,
        UsageTrendPeriod.today,
        timeZone: '',
      );
      expect(result.total.tokens, 82);
      expect(result.series.last.tokens, 49);
      expect(result.until, received);
    },
  );

  test(
    'empty stock ledger has explicit zero hours with no fabricated records',
    () async {
      final client = _Stock(DateTime.utc(2026, 12, 15, 0, 30))..records.clear();
      final trend = await client.source().readTrend(
        _gateway,
        UsageTrendPeriod.today,
        timeZone: '',
      );
      expect(trend.total.calls, 0);
      expect(trend.total.tokens, 0);
      expect(trend.series, hasLength(9));
      expect(
        trend.series.every((e) => e.has('input') && e.tokens == 0),
        isTrue,
      );
    },
  );

  for (final fault in [
    'missing',
    'duplicate',
    'day',
    'period',
    'future',
    'incomplete',
    'mismatch',
    'short',
    'stale',
    'empty',
    'bad time',
    'tokens',
  ]) {
    test(
      'rejects HTTP 200 with $fault coverage instead of filling zero',
      () async {
        final client = _Stock(
          DateTime.utc(2026, 12, 15, 0, 30),
          adjust: (body) {
            final points = body['series'] as List;
            switch (fault) {
              case 'missing':
                points.removeAt(4);
              case 'duplicate':
                points[2] = points[1];
              case 'day':
                body['bucket'] = 'day';
              case 'period':
                body['period'] = '30d';
              case 'future':
                body['rows'] = [
                  {'t': '2026-12-15T00:30:05Z'},
                ];
              case 'incomplete':
                points[3].remove('input');
              case 'mismatch':
                body['input'] = 1000;
              case 'stale':
                body['until'] = '2026-12-15T00:01:00Z';
              case 'empty':
                body['total'] = 0;
                body['rows'] = [];
              case 'bad time':
                points[0]['time'] = '2026-12-14T16:00:00';
              case 'tokens':
                body['tokens'] = 900;
              case 'short':
                body['until'] = '2026-12-14T23:00:00Z';
            }
          },
        );
        await expectLater(
          client.source().readTrend(
            _gateway,
            UsageTrendPeriod.today,
            timeZone: '',
          ),
          throwsFormatException,
        );
        expect(client.queries, hasLength(2));
      },
    );
  }
}
