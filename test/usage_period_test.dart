import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/usage/usage_models.dart';

void main() {
  final now = DateTime(2026, 12, 10, 12);
  final rows = [
    _row('today', DateTime(2026, 12, 10, 9)),
    _row('yesterday', DateTime(2026, 12, 9, 23, 59)),
    _row('week', DateTime(2026, 12, 4, 10)),
    _row('outside', DateTime(2026, 12, 3, 23, 59)),
    _row('future', DateTime(2026, 12, 10, 13)),
    _row('unknown', null),
  ];

  test(
    'filters request ledger entries to the selected local calendar period',
    () {
      expect(
        ledgerRowsForPeriod(
          rows,
          UsagePeriod.today,
          now: now,
          periodStart: DateTime(2026, 12, 10, 10),
        ).map((row) => row.id),
        ['today'],
      );
      expect(
        ledgerRowsForPeriod(
          rows,
          UsagePeriod.sevenDays,
          now: now,
          periodStart: DateTime(2026, 12, 4, 10),
        ).map((row) => row.id),
        ['today', 'yesterday', 'week'],
      );
    },
  );
}

UsageLedgerRow _row(String id, DateTime? time) => UsageLedgerRow(
  id: id,
  seq: 1,
  routeId: null,
  time: time,
  agent: 'codex',
  provider: 'openai',
  model: 'gpt-6',
  input: 1,
  output: 0,
  cacheRead: 0,
  cacheWrite: 0,
  status: null,
  failed: false,
  origin: 'gateway',
  providerName: '',
  agentName: '',
);
