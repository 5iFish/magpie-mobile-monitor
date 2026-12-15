import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/connections/remote_client.dart';
import 'package:magpie_monitor/connections/remote_instance.dart';
import 'package:magpie_monitor/connections/secret_store.dart';
import 'package:magpie_monitor/usage/usage_repository.dart';
import 'package:magpie_monitor/usage/usage_trend.dart';
import 'package:magpie_monitor/usage/usage_time_zone.dart';

void main() {
  test('requests the exact rolling preset and device IANA zone without paging rows', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requestSeen = Completer<HttpRequest>();
    server.listen((request) async {
      requestSeen.complete(request);
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode(
            _trendPayload(
              zone: 'Asia/Shanghai',
              dayStart: 2,
              since: '2026-12-12T17:00:00Z',
              until: '2026-12-13T17:00:00Z',
            ),
          ),
        );
      await request.response.close();
    });

    final client = RemoteClient(secrets: _MemorySecretStore());
    addTearDown(client.close);
    final source = RemoteUsageSource(client);
    final instance = RemoteInstance(
      id: 'home',
      name: 'Home',
      address: 'http://127.0.0.1:${server.port}',
      secretReference: '',
      secretVersion: 1,
    );

    final trend = await source.readTrend(
      instance,
      UsageTrendPeriod.last24Hours,
      timeZone: 'Asia/Shanghai',
    );
    final request = await requestSeen.future;

    expect(request.uri.path, '/v1/magpie/usage/requests');
    expect(request.uri.queryParameters, {
      'period': 'last:24h',
      'offset': '0',
      'limit': '1',
      'tz': 'Asia/Shanghai',
    });
    expect(trend.period, 'last:24h');
    expect(trend.zone, 'Asia/Shanghai');
    expect(trend.dayStart, 2);
    expect(trend.since, DateTime.parse('2026-12-12T17:00:00Z'));
    expect(trend.until, DateTime.parse('2026-12-13T17:00:00Z'));
    expect(trend.series.single.by['model']!['gpt-6']!.tokens, 17);
    expect(trend.by['model']!.single.name, 'GPT-6');
  });

  test(
    'sends calendar today and accepts the server effective zone metadata',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requestSeen = Completer<HttpRequest>();
      server.listen((request) async {
        requestSeen.complete(request);
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode(
              _trendPayload(
                period: 'today',
                zone: 'Local',
                dayStart: 0,
                since: '2026-12-13T00:00:00Z',
                until: '2026-12-13T01:00:00Z',
              )..addAll({
                'total': 1,
                'rows': [{'t': '2026-12-13T00:58:30Z'}],
              })..update('series', (series) => [
                {...(series as List).first as Map, 'time': '2026-12-13T00:00:00Z', 'cache_write': 0},
                {'time': '2026-12-13T01:00:00Z', 'calls': 0, 'input': 0, 'output': 0, 'cache_read': 0, 'cache_write': 0},
              ]),
            ),
          );
        await request.response.close();
      });
      final client = RemoteClient(secrets: _MemorySecretStore());
      addTearDown(client.close);
      final trend = await RemoteUsageSource(
        client, clock: () => DateTime.utc(2026, 12, 13, 1),
        local: (time) => UsageLocalTime(time, Duration.zero),
      ).readTrend(
        RemoteInstance(
          id: 'home',
          name: 'Home',
          address: 'http://127.0.0.1:${server.port}',
          secretReference: '',
          secretVersion: 1,
        ),
        UsageTrendPeriod.today,
        timeZone: '',
      );
      final query = (await requestSeen.future).uri.queryParameters;
      expect(query['period'], 'today');
      expect(query, isNot(contains('tz')));
      expect(query['limit'], '1');
      expect(trend.zone, 'Local');
      expect(trend.since, DateTime.parse('2026-12-13T00:00:00Z'));
      expect(trend.until, DateTime.parse('2026-12-13T01:00:00Z'));
    },
  );

  test(
    'encodes server-side filters without overriding the aggregate contract',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final seen = Completer<Map<String, String>>();
      server.listen((request) async {
        seen.complete(request.uri.queryParameters);
        request.response.write(jsonEncode(_trendPayload(period: '30d')));
        await request.response.close();
      });
      final client = RemoteClient(secrets: _MemorySecretStore());
      addTearDown(client.close);
      await RemoteUsageSource(client).readTrend(
        RemoteInstance(
          id: 'test',
          name: 'Test',
          address: 'http://127.0.0.1:${server.port}/proxy',
          secretReference: '',
          secretVersion: 1,
        ),
        UsageTrendPeriod.thirtyDays,
        timeZone: 'Asia/Shanghai',
        filters: {
          'model': 'auto/a+b',
          'callerKey': 'none',
          'provider': 'p&1',
          'day': '2026-12-01',
          'q': '模型 & test',
          'limit': '500',
          'cursor': 'start',
        },
      );
      expect(await seen.future, {
        'period': '30d',
        'tz': 'Asia/Shanghai',
        'offset': '0',
        'limit': '1',
        'model': 'auto/a+b',
        'callerKey': 'none',
        'provider': 'p&1',
        'day': '2026-12-01',
        'q': '模型 & test',
      });
    },
  );

  test(
    'does not silently accept a different period from an older gateway',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(_trendPayload(period: '7d')));
        await request.response.close();
      });
      final client = RemoteClient(secrets: _MemorySecretStore());
      addTearDown(client.close);

      await expectLater(
        RemoteUsageSource(client).readTrend(
          RemoteInstance(
            id: 'home',
            name: 'Home',
            address: 'http://127.0.0.1:${server.port}',
            secretReference: '',
            secretVersion: 1,
          ),
          UsageTrendPeriod.last24Hours,
          timeZone: 'Etc/UTC',
        ),
        throwsA(isA<FormatException>()),
      );
    },
  );
}

Map<String, Object?> _trendPayload({
  String period = 'last:24h',
  String zone = 'Local',
  int dayStart = 0,
  String? since,
  String? until,
}) => {
  'period': period,
  'bucket': 'hour',
  'zone': zone,
  'dayStart': dayStart,
  'since': ?since,
  'until': ?until,
  'calls': 1,
  'input': 10,
  'output': 5,
  'cache_read': 2,
  'cache_write': 0,
  'series': [
    {
      'label': '09',
      'time': '2026-12-13T01:00:00Z',
      'calls': 1,
      'input': 10,
      'output': 5,
      'cache_read': 2,
      'by': {
        'model': {
          'gpt-6': {
            'calls': 1,
            'tokens': 17,
            'cost': 0.002,
            'timed': 1,
            'ttft_ms': 500,
            'tps': 40,
          },
        },
      },
    },
  ],
  'by': {
    'model': [
      {
        'id': 'gpt-6',
        'name': 'GPT-6',
        'calls': 1,
        'input': 10,
        'output': 5,
        'cache_read': 2,
        'cost': 0.002,
      },
    ],
  },
};

class _MemorySecretStore implements SecretStore {
  @override
  Future<String?> read(String reference) async => null;
}
