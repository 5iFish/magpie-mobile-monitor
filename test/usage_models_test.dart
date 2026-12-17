import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/usage/usage_models.dart';

void main() {
  // The keys are those of the gateway's usage.Record, as
  // GET /v1/magpie/usage/requests sends a row.
  Map<String, Object?> gatewayRow({
    int input = 0,
    int output = 0,
    int cacheRead = 0,
    int cacheWrite = 0,
    int? status,
    String? error,
    String? errorType,
  }) => {
    'id': 'u_row',
    'seq': 2,
    'route_id': 42,
    't': '2026-12-11T01:46:52Z',
    'agent': 'codex',
    'agentName': 'Codex',
    'provider': 'openai',
    'providerName': 'OpenAI',
    'model': 'gpt-6',
    'in': input,
    'out': output,
    'cache_read': cacheRead,
    'cache_write': cacheWrite,
    'status': ?status,
    'err': ?error,
    'err_type': ?errorType,
    'stop': 'completed',
    'origin': 'gateway',
  };

  UsageLedgerRow pageRow(Map<String, Object?> overrides) =>
      UsageFeedPage.fromJson({
        'rows': [
          {...gatewayRow(), ...overrides},
        ],
      }).rows.single;

  test(
    'absolute usage times require an explicit offset and retain the instant',
    () {
      final row = UsageFeedPage.fromJson({
        'rows': [gatewayRow()],
      }).rows.single;
      final ambiguous = UsageFeedPage.fromJson({
        'rows': [
          {...gatewayRow(), 't': '2026-12-11T01:46:52'},
        ],
      }).rows.single;
      final summary = UsageSummary.fromJson({
        'period': 'today',
        'since': '2026-12-13T16:00:00Z',
        'series': [],
      });
      final ambiguousSummary = UsageSummary.fromJson({
        'period': 'today',
        'since': '2026-12-13T16:00:00',
        'series': [],
      });

      expect(row.time, DateTime.utc(2026, 12, 11, 1, 46, 52));
      expect(ambiguous.time, isNull);
      expect(summary.since, DateTime.utc(2026, 12, 13, 16));
      expect(ambiguousSummary.since, isNull);
    },
  );

  test(
    'quota timestamps stay absolute and unzoned reset labels remain unknown',
    () {
      final quota = ProviderQuota.fromJson({
        'provider': 'p',
        'name': 'Provider',
        'kind': 'usage',
        'asOf': '2026-12-13T16:00:00Z',
        'readAt': '2026-12-13T16:01:00',
        'windows': [
          {
            'name': 'week',
            'resetsAt': '2026-12-14T00:00:00+08:00',
            'notReadSince': '2026-12-13T12:00:00Z',
          },
        ],
      });

      expect(quota.asOf, DateTime.utc(2026, 12, 13, 16));
      expect(quota.readAt, isNull);
      expect(quota.windows.single.resetAt, DateTime.utc(2026, 12, 13, 16));
      expect(quota.windows.single.notReadSince, DateTime.utc(2026, 12, 13, 12));
    },
  );

  test('keeps the gateway quota pin as the stable account identity', () {
    final quota = ProviderQuota.fromJson({
      'provider': 'codex',
      'name': 'ChatGPT',
      'user': 'shared@example.invalid',
      'pin': 'codex/account-2',
      'kind': 'subscription',
      'windows': [
        {'name': '5 hours', 'remaining': 72},
      ],
    });

    expect(quota.pin, 'codex/account-2');
    expect(ProviderQuota.fromJson(quota.toJson()).pin, quota.pin);
  });

  test('reads a ledger page as the gateway sends it', () {
    final page = UsageFeedPage.fromJson({
      'rows': [
        gatewayRow(input: 354000, output: 900),
        gatewayRow(input: 1500, output: 1200, cacheRead: 360000),
        gatewayRow(input: 800, output: 100, cacheRead: 2000, cacheWrite: 4096),
      ],
      'deleted': [
        {'id': 'u_gone', 'seq': 7},
      ],
      'next_cursor': 'c1.abc',
      'has_more': true,
    });

    expect(page.rows.map((row) => row.input), [354000, 1500, 800]);
    expect(page.rows.map((row) => row.output), [900, 1200, 100]);
    expect(page.rows.map((row) => row.attributableTokens), [
      354900,
      362700,
      6996,
    ]);
    expect(page.deleted.single.id, 'u_gone');
    expect(page.deleted.single.seq, 7);
    expect(page.nextCursor, 'c1.abc');
    expect(page.hasMore, isTrue);
  });

  test(
    'a call the gateway counts as failed is failed; a canceled one is not',
    () {
      expect(pageRow({'status': 200}).failed, isFalse);
      expect(pageRow({'status': 500}).failed, isTrue);
      expect(pageRow({'status': 200, 'err': 'rate limit'}).failed, isTrue);
      expect(
        pageRow({'status': 499, 'err': 'the agent canceled the request'})
            .failed,
        isFalse,
      );
      expect(
        pageRow({'status': 499, 'err': 'stopped', 'err_type': 'agent_canceled'})
            .failed,
        isFalse,
      );
      expect(
        pageRow({'status': 499, 'err': 'magpie stopped waiting'}).failed,
        isTrue,
      );
    },
  );

  test('a row keeps its counts and result through the local store', () {
    final row = UsageFeedPage.fromJson({
      'rows': [
        gatewayRow(input: 1500, output: 1200, cacheRead: 360000, status: 500),
      ],
    }).rows.single;

    final stored = UsageLedgerRow.fromStoredJson(jsonEncode(row.toJson()));

    expect(stored.input, 1500);
    expect(stored.output, 1200);
    expect(stored.attributableTokens, 362700);
    expect(stored.failed, isTrue);
    expect(stored.status, 500);
  });
}
