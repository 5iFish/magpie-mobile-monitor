import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/connections/remote_instance.dart';
import 'package:magpie_monitor/routes/route_feed_parser.dart';
import 'package:magpie_monitor/routes/route_monitor_state.dart';
import 'package:magpie_monitor/usage/usage_models.dart';
import 'package:magpie_monitor/widgets/widget_snapshot.dart';

void main() {
  const instance = RemoteInstance(
    id: 'gateway-id',
    name: 'Home',
    address: 'https://magpie.example',
    secretReference: 'secret-ref',
    secretVersion: 1,
  );

  test(
    'separates settled and active routes and dates kept quota at the source',
    () {
      final now = DateTime.utc(2026, 12, 10);
      final old = now.subtract(const Duration(days: 7));
      final state = RouteMonitorState.empty().applyMessage(
        const RouteChanged(
          cursor: 'epoch:9',
          kind: 'request_finished',
          active: 0,
          route: RouteActivity(
            id: 'abc',
            agent: 'agent',
            attempt: 1,
            phase: 'done',
          ),
        ),
        observedAt: now,
      );
      final snapshot = WidgetSnapshot.fromState(
        instance: instance,
        routeState: state,
        summary: null,
        quotas: [
          ProviderQuota.fromJson({
            'provider': 'x',
            'readAt': old.toIso8601String(),
            'windows': [
              {'name': 'week', 'remaining': 18},
            ],
          }),
        ],
        routeObservedAt: now,
        usageObservedAt: null,
        quotaObservedAt: now,
      );
      final restored = WidgetSnapshot.decode(snapshot.encode());
      expect(restored.route, isNull);
      expect(restored.windows.values.single['sourceAt'], old.toIso8601String());
      expect(restored.quotaObservedAt, now);
    },
  );

  test('active supplier identity survives Dart snapshot serialization', () {
    final now = DateTime.utc(2026, 12, 13);
    final state = RouteMonitorState.empty().applyMessage(
      const RouteChanged(
        cursor: 'epoch:10',
        kind: 'attempt',
        active: 1,
        route: RouteActivity(
          id: 'demo-route',
          agent: 'demo-agent',
          provider: 'plugin:OPENAI/gpt-4o',
          model: 'demo-model',
          attempt: 1,
          phase: 'responding',
        ),
      ),
      observedAt: now,
    );
    final snapshot = WidgetSnapshot.fromState(
      instance: instance,
      routeState: state,
      summary: null,
      quotas: const [],
      routeObservedAt: now,
      usageObservedAt: null,
      quotaObservedAt: null,
    );
    expect(WidgetSnapshot.decode(snapshot.encode()).route?['provider'],
        'plugin:OPENAI/gpt-4o');
  });

  test(
    'malformed nested widget fields can be recovered as a damaged snapshot',
    () {
      for (final field in ['windows', 'periods']) {
        expect(
          () => WidgetSnapshot.decode(
            jsonEncode({'instanceId': 'a', 'schemaVersion': 1, field: 42}),
          ),
          throwsFormatException,
        );
      }
    },
  );

  test('writes display data without credentials or address', () {
    final snapshot = WidgetSnapshot.fromState(
      instance: instance,
      routeState: RouteMonitorState.empty(),
      summary: UsageSummary.fromJson({
        'period': 'today',
        'input': 100,
        'output': 20,
        'cache_read': 5,
        'cache_write': 2,
        'series': [],
      }),
      quotas: const [],
      routeObservedAt: DateTime.utc(2026, 12, 10),
      usageObservedAt: DateTime.utc(2026, 12, 10),
      quotaObservedAt: null,
    );
    final encoded = snapshot.encode();
    final decoded = jsonDecode(encoded) as Map<String, dynamic>;
    expect(decoded['schemaVersion'], 1);
    expect(decoded['instanceId'], instance.id);
    expect(decoded['activeCount'], 0);
    expect(decoded['allTokens'], 127);
    expect(encoded, isNot(contains(instance.secretReference)));
    expect(encoded, isNot(contains(instance.address)));
  });

  test('retains successful usage when the next source read is missing', () {
    final previous = WidgetSnapshot.decode(
      jsonEncode({
        'schemaVersion': 1,
        'instanceId': 'gateway-id',
        'name': 'Home',
        'activeCount': 0,
        'allTokens': 42,
        'period': 'today',
        'usageObservedAt': '2026-12-09T00:00:00.000Z',
        'quotaObservedAt': '2026-12-09T00:00:00.000Z',
      }),
    );
    final snapshot = WidgetSnapshot.fromState(
      instance: instance,
      routeState: RouteMonitorState.empty(),
      summary: null,
      quotas: const [],
      routeObservedAt: DateTime.utc(2026, 12, 10),
      usageObservedAt: null,
      quotaObservedAt: null,
      previous: previous,
    );
    expect(snapshot.allTokens, 42);
    expect(snapshot.usageObservedAt, DateTime.utc(2026, 12, 9));
    expect(snapshot.quotaObservedAt, DateTime.utc(2026, 12, 9));
  });

  test(
    'keeps the stable quota window key across all five widget templates',
    () {
      for (final template in [
        'status',
        'browser',
        'routes',
        'tokens',
        'quota',
      ]) {
        final quota = ProviderQuota.fromJson({
          'provider': 'primary',
          'name': 'Personal',
          'user': 'user@example.invalid',
          'from': 'subscription',
          'kind': 'account',
          'windows': [
            {
              'name': 'five hours',
              'lane': 'images',
              'used': 82,
              'remaining': 18,
              'unlimited': false,
              'text': false,
              'pool': 'Gemini',
              'aside': true,
            },
          ],
        });
        final snapshot = WidgetSnapshot.fromState(
          instance: instance,
          routeState: RouteMonitorState.empty(),
          summary: null,
          quotas: [quota],
          routeObservedAt: null,
          usageObservedAt: null,
          quotaObservedAt: DateTime.utc(2026, 12, 10),
        );
        final encoded = snapshot.encode();
        final decoded = jsonDecode(encoded) as Map<String, dynamic>;
        expect(decoded['windows'].keys, [
          'd2ad12eec8bd8c6d2ab349ea6df2e0d7065a5c08926504be355bffada1534a9b',
        ], reason: '$template widget template must keep its quota window key');
        final originalKey = decoded['windows'].keys.single;
        final restored = WidgetSnapshot.decode(encoded);
        expect(
          restored.windows[originalKey]['supplierKey'],
          matches(RegExp(r'^[0-9a-f]{64}$')),
        );
        expect(encoded, isNot(contains('user@example.invalid')));
        expect(encoded, isNot(contains('Gemini')));
        expect(encoded, isNot(contains('subscription')));
        expect(encoded, isNot(contains('images')));
        expect(encoded, isNot(contains('aside')));
        expect(encoded, isNot(contains('pool')));
        expect(encoded, isNot(contains(instance.address)));
        expect(encoded, isNot(contains(instance.secretReference)));
      }
    },
  );

  test('round trips safe quota group names without changing window keys', () {
    final quota = ProviderQuota.fromJson({
      'provider': 'plugin/agy',
      'name': 'Antigravity',
      'user': 'user@example.invalid',
      'windows': [
        {'name': '5 hours', 'pool': 'Gemini', 'remaining': 12},
        {'name': 'Weekly', 'pool': 'Claude/Codex', 'remaining': 68},
        {'name': 'other', 'pool': 'private.example', 'remaining': 42},
      ],
    });
    final snapshot = WidgetSnapshot.fromState(
      instance: instance,
      routeState: RouteMonitorState.empty(),
      summary: null,
      quotas: [quota],
      routeObservedAt: null,
      usageObservedAt: null,
      quotaObservedAt: DateTime.utc(2026, 12, 10),
    );
    final encoded = snapshot.encode();
    final restored = WidgetSnapshot.decode(encoded);
    final keys = quota.windows.map(
      (window) => WidgetSnapshot.windowKey(instance.id, quota, window),
    );
    expect(restored.windows.keys, keys);
    expect(restored.windows.values.map((window) => window['groupName']), [
      'Gemini',
      'Claude/Codex',
      null,
    ]);
    expect(restored.quota, isNot(contains('groupName')));
    expect(encoded, isNot(contains('user@example.invalid')));
    expect(encoded, isNot(contains('private.example')));
  });

  test('includes a display-safe route and the selected quota window', () {
    final route = RouteActivity(
      id: 'private-route-cursor',
      agent: 'builder',
      attempt: 2,
      phase: 'done',
      provider: 'primary',
      model: 'model-x',
      fallback: true,
      status: 200,
    );
    final routeState = RouteMonitorState.empty().applySnapshot(
      RouteSnapshot(cursor: 'private-sse-cursor', active: 1, routes: [route]),
      observedAt: DateTime.utc(2026, 12, 10),
    );
    final snapshot = WidgetSnapshot.fromState(
      instance: instance,
      routeState: routeState,
      summary: null,
      quotas: const [
        ProviderQuota(
          provider: 'primary',
          name: 'Personal',
          plan: null,
          kind: 'account',
          asOf: null,
          readAt: null,
          error: null,
          windows: [
            QuotaWindow(
              name: 'five hours',
              usedPercent: 82,
              remainingPercent: 18,
              resetAt: null,
              unlimited: false,
              textOnly: false,
              display: '2 hours',
              notReadSince: null,
            ),
          ],
        ),
      ],
      routeObservedAt: DateTime.utc(2026, 12, 10),
      usageObservedAt: null,
      quotaObservedAt: DateTime.utc(2026, 12, 10),
    );

    final encoded = snapshot.encode();
    final decoded = jsonDecode(encoded) as Map<String, dynamic>;
    expect(decoded['route'], {
      'agent': 'builder',
      'provider': 'primary',
      'model': 'model-x',
      'phase': 'done',
      'status': 200,
      'fallback': true,
    });
    expect(decoded['quota'], {
      'provider': 'primary',
      'name': 'Personal',
      'windowName': 'five hours',
      'remainingPercent': 18.0,
      'display': '2 hours',
      'resetAt': null,
    });
    expect(encoded, isNot(contains('private-route-cursor')));
    expect(encoded, isNot(contains('private-sse-cursor')));
  });

  test(
    'keeps the prior route, count, quota and observation times after failures',
    () {
      final previous = WidgetSnapshot.decode(
        jsonEncode({
          'schemaVersion': 1,
          'instanceId': 'gateway-id',
          'name': 'Home',
          'activeCount': 2,
          'route': {'agent': 'coder', 'phase': 'started'},
          'allTokens': 42,
          'period': 'today',
          'usageObservedAt': '2026-12-09T00:00:00.000Z',
          'routeObservedAt': '2026-12-09T01:00:00.000Z',
          'quotaObservedAt': '2026-12-09T02:00:00.000Z',
          'quota': {'provider': 'primary', 'remainingPercent': 18},
        }),
      );

      final snapshot = WidgetSnapshot.fromState(
        instance: instance,
        routeState: RouteMonitorState.empty(),
        summary: null,
        quotas: const [],
        routeObservedAt: null,
        usageObservedAt: null,
        quotaObservedAt: null,
        previous: previous,
      );

      expect(snapshot.activeCount, 2);
      expect(snapshot.route?['agent'], 'coder');
      expect(snapshot.allTokens, 42);
      expect(snapshot.quota?['provider'], 'primary');
      expect(snapshot.routeObservedAt, DateTime.utc(2026, 12, 9, 1));
      expect(snapshot.usageObservedAt, DateTime.utc(2026, 12, 9));
      expect(snapshot.quotaObservedAt, DateTime.utc(2026, 12, 9, 2));
    },
  );

  test('does not carry data across different instances', () {
    final previous = WidgetSnapshot.decode(
      jsonEncode({
        'schemaVersion': 1,
        'instanceId': 'other-gateway',
        'name': 'Other',
        'activeCount': 5,
        'allTokens': 99,
        'period': '7d',
        'route': {'agent': 'other-agent'},
        'quota': {'provider': 'other-provider'},
      }),
    );

    final snapshot = WidgetSnapshot.fromState(
      instance: instance,
      routeState: RouteMonitorState.empty(),
      summary: null,
      quotas: const [],
      routeObservedAt: null,
      usageObservedAt: null,
      quotaObservedAt: null,
      previous: previous,
    );

    expect(snapshot.activeCount, 0);
    expect(snapshot.allTokens, isNull);
    expect(snapshot.route, isNull);
    expect(snapshot.quota, isNull);
  });

  test('rejects corrupt and unsupported snapshots', () {
    expect(() => WidgetSnapshot.decode('{broken'), throwsFormatException);
    expect(
      () => WidgetSnapshot.decode(
        jsonEncode({'schemaVersion': 2, 'instanceId': 'a'}),
      ),
      throwsFormatException,
    );
  });
}
