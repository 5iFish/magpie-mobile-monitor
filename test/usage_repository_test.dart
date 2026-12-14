import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:magpie_monitor/connections/remote_instance.dart';
import 'package:magpie_monitor/storage/mobile_database.dart';
import 'package:magpie_monitor/usage/usage_models.dart';
import 'package:magpie_monitor/usage/usage_repository.dart';
import 'package:magpie_monitor/usage/usage_trend.dart';

void main() {
  late Database database;
  late _FakeUsageSource source;
  late UsageRepository repository;
  final currentVersions = <String, int>{};

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await MobileDatabase.createSchema(database);
    source = _FakeUsageSource();
    currentVersions
      ..clear()
      ..['home'] = 1;
    repository = UsageRepository(
      database: database,
      source: source,
      isCurrent: (id, version) => currentVersions[id] == version,
    );
  });

  tearDown(() => database.close());

  test(
    'combines input, output, and cache in the confirmed token total',
    () async {
      final instance = _instance();
      source.summaries['home:today'] = [
        _summary(
          input: 940000,
          output: 210000,
          cacheRead: 100000,
          cacheWrite: 30000,
        ),
      ];
      final summary = await repository.refreshSummary(
        instance,
        UsagePeriod.today,
      );
      expect(summary!.allTokens, 1280000);
      expect(summary.cacheTokens, 130000);
      final cache = await database.query(
        'remote_cache',
        columns: ['observed_at'],
        where: 'instance_id = ? AND data_key = ?',
        whereArgs: [instance.id, 'summary:today'],
      );
      expect(
        DateTime.parse(cache.single['observed_at']! as String).isUtc,
        isTrue,
      );
    },
  );

  test(
    'legacy local cache observation time does not masquerade as an instant',
    () async {
      final instance = _instance();
      await database.insert('remote_cache', {
        'instance_id': instance.id,
        'data_key': 'summary:today',
        'payload': jsonEncode(_summary(input: 7).toJson()),
        'observed_at': '2026-12-10T12:00:00',
        'secret_version': instance.secretVersion,
      });

      final restored = await repository.summary(instance.id, UsagePeriod.today);

      expect(restored?.input, 7);
      expect(repository.observedAtFor(instance.id, 'summary:today'), isNull);
    },
  );

  test(
    'restores the last successful quota response after repository restart',
    () async {
      final instance = _instance();
      source.quotas = [_quota('openai', 'weekly', 18)];
      await repository.refreshQuotas(instance);

      final restored = UsageRepository(
        database: database,
        source: source,
        isCurrent: (id, version) => currentVersions[id] == version,
      );
      final cached = await restored.restoreQuotas(instance);

      expect(cached.single.provider, 'openai');
      expect(cached.single.windows.single.remainingPercent, 18);
      expect(restored.quotaObservedAt(instance.id), isNotNull);
      expect(source.quotaCalls, 1);
      restored.dispose();
    },
  );

  test('follows usage cursors and upserts only newer row versions', () async {
    final instance = _instance();
    source.pages['start'] = [
      _page(
        cursor: 'page:1',
        hasMore: true,
        rows: [
          _row('row-a', 1, input: 100, output: 20),
          _row('row-b', 1, input: 50),
        ],
      ),
    ];
    source.pages['page:1'] = [
      _page(
        cursor: 'page:2',
        rows: [
          _row('row-a', 1, input: 1),
          _row('row-a', 2, input: 120, output: 24),
          _row('row-b', 1, input: 1),
        ],
      ),
    ];

    await repository.syncLedger(instance);
    final rows = await repository.rows(instance.id);

    expect(source.requestedCursors, ['start', 'page:1']);
    expect(await repository.ledgerCursor(instance.id), 'page:2');
    expect(rows, hasLength(2));
    expect(rows.singleWhere((row) => row.id == 'row-a').input, 120);
    expect(rows.singleWhere((row) => row.id == 'row-b').input, 50);
  });

  test(
    'applies deletions only to older row versions and keeps pagination atomic',
    () async {
      final instance = _instance();
      source.pages['start'] = [
        _page(cursor: 'page:1', rows: [_row('row-a', 2, input: 200)]),
      ];
      source.pages['page:1'] = [
        _page(
          cursor: 'page:2',
          hasMore: true,
          deleted: const [UsageDeletion(id: 'row-a', seq: 1)],
        ),
      ];
      await repository.syncLedger(instance);
      expect((await repository.rows(instance.id)).single.input, 200);

      source.pages['page:2'] = [
        _page(
          cursor: 'page:3',
          deleted: const [UsageDeletion(id: 'row-a', seq: 3)],
        ),
      ];
      await repository.syncLedger(instance);

      expect(source.requestedCursors, ['start', 'page:1', 'page:2']);
      expect(await repository.rows(instance.id), isEmpty);
      expect(await repository.ledgerCursor(instance.id), 'page:3');
    },
  );

  test(
    'restarts an expired cursor and atomically replaces the ledger',
    () async {
      final instance = _instance();
      source.pages['start'] = [
        _page(cursor: 'page:1', rows: [_row('old', 1, input: 1)]),
      ];
      await repository.syncLedger(instance);
      source.errors['page:1'] = const UsageSourceException(
        410,
        'cursor_expired',
      );
      source.pages['start'] = [
        _page(cursor: 'page:2', rows: [_row('new', 1, input: 2)]),
      ];
      await repository.syncLedger(instance);

      expect(source.requestedCursors, ['start', 'page:1', 'start']);
      expect((await repository.rows(instance.id)).map((row) => row.id), [
        'new',
      ]);
      expect(await repository.ledgerCursor(instance.id), 'page:2');
    },
  );

  test('an interrupted multi-page rebuild retains the last complete ledger and cursor', () async {
    source.pages['start'] = [
      _page(cursor: 'old', rows: [_row('prior', 8)]),
      _page(cursor: 'partial', hasMore: true, rows: [_row('new', 1)]),
    ];
    await repository.syncLedger(_instance());
    source.errors['old'] = const UsageSourceException(410, 'expired');
    source.errors['partial'] = const UsageSourceException(500, 'unavailable');
    await expectLater(
      repository.syncLedger(_instance()),
      throwsA(isA<UsageSourceException>()),
    );
    expect(await repository.ledgerCursor('home'), 'old');
    expect((await repository.rows('home')).single.id, 'prior');
  });

  test('does not assign concurrent global Token growth to one route', () async {
    final instance = _instance();
    source.summaries['home:today'] = [
      _summary(input: 1284320),
      _summary(input: 1289140),
    ];
    source.pages['start'] = [
      _page(
        cursor: 'cursor:1',
        rows: [
          _row('one', 1, routeId: 101, input: 1800),
          _row('two', 1, routeId: 102, input: 1580),
        ],
      ),
    ];

    await repository.refreshSummary(instance, UsagePeriod.today);
    await repository.syncLedger(instance);
    final summary = await repository.refreshSummary(
      instance,
      UsagePeriod.today,
    );
    final rowOne = await repository.rowsForRoute('home', 101);
    final rowTwo = await repository.rowsForRoute('home', 102);

    expect(summary!.allTokens, 1289140);
    expect(rowOne.single.input, 1800);
    expect(rowTwo.single.input, 1580);
    expect(rowOne.single.attributableTokens, 1800);
  });

  test(
    'coalesces overlapping summary reads and refreshes again at most once',
    () async {
      final instance = _instance();
      final firstRead = Completer<UsageSummary>();
      source.slowSummaries['home:today'] = firstRead;
      source.summaries['home:today'] = [_summary(input: 2)];
      final first = repository.refreshSummary(instance, UsagePeriod.today);
      final second = repository.refreshSummary(instance, UsagePeriod.today);
      firstRead.complete(_summary(input: 1));
      await Future.wait([first, second]);

      expect(source.summaryCalls, 2);
      expect(
        (await repository.summary('home', UsagePeriod.today))!.allTokens,
        2,
      );
    },
  );

  test(
    'drops a late trend response after the gateway key version changes',
    () async {
      final instance = _instance();
      final pending = Completer<UsageTrend>();
      source.slowTrends['home:last:24h:Asia/Shanghai'] = pending;

      final refresh = repository.refreshTrend(
        instance,
        UsageTrendPeriod.last24Hours,
        timeZone: 'Asia/Shanghai',
      );
      currentVersions['home'] = 2;
      pending.complete(_trend('last:24h'));

      expect(await refresh, isNull);
      expect(source.trendRequests.single, ('last:24h', 'Asia/Shanghai'));
    },
  );

  test(
    'keeps concurrent period responses associated with their requested range',
    () async {
      final today = Completer<UsageTrend>();
      final rolling = Completer<UsageTrend>();
      source.slowTrends['home:today:Etc/UTC'] = today;
      source.slowTrends['home:last:24h:Etc/UTC'] = rolling;

      final todayRead = repository.refreshTrend(
        _instance(),
        UsageTrendPeriod.today,
        timeZone: 'Etc/UTC',
      );
      final rollingRead = repository.refreshTrend(
        _instance(),
        UsageTrendPeriod.last24Hours,
        timeZone: 'Etc/UTC',
      );
      rolling.complete(_trend('last:24h'));
      today.complete(_trend('today'));

      expect((await todayRead)!.period, 'today');
      expect((await rollingRead)!.period, 'last:24h');
    },
  );

  test('coalesces identical trend reads but not different filters', () async {
    final pending = Completer<UsageTrend>();
    source.slowTrends['home:today:Etc/UTC'] = pending;
    final first = repository.refreshTrend(
      _instance(),
      UsageTrendPeriod.today,
      timeZone: 'Etc/UTC',
      filters: {'agent': 'a'},
    );
    final same = repository.refreshTrend(
      _instance(),
      UsageTrendPeriod.today,
      timeZone: 'Etc/UTC',
      filters: {'agent': 'a'},
    );
    final other = repository.refreshTrend(
      _instance(),
      UsageTrendPeriod.today,
      timeZone: 'Etc/UTC',
      filters: {'agent': 'b'},
    );
    expect(identical(first, same), isTrue);
    expect(identical(first, other), isFalse);
    expect(source.trendRequests.length, 2);
    pending.complete(_trend('today'));
    await Future.wait([first, same, other]);
  });

  test('clearing cached readings rejects an in-flight trend', () async {
    final pending = Completer<UsageTrend>();
    source.slowTrends['home:today:Etc/UTC'] = pending;
    final read = repository.refreshTrend(
      _instance(),
      UsageTrendPeriod.today,
      timeZone: 'Etc/UTC',
    );
    await repository.clearInstanceData('home');
    pending.complete(_trend('today'));
    expect(await read, isNull);
  });

  test('drops a late response from an old key version', () async {
    final instance = _instance();
    final pending = Completer<UsageSummary>();
    source.slowSummaries['home:today'] = pending;
    final refresh = repository.refreshSummary(instance, UsagePeriod.today);
    currentVersions['home'] = 2;
    pending.complete(_summary(input: 999999));
    final result = await refresh;
    expect(result, isNull);
    expect(await repository.summary('home', UsagePeriod.today), isNull);
  });

  test(
    'clears cached data and drops a summary read already in flight',
    () async {
      final instance = _instance();
      final pending = Completer<UsageSummary>();
      source.slowSummaries['home:today'] = pending;
      final refresh = repository.refreshSummary(instance, UsagePeriod.today);

      await repository.clearInstanceData(instance.id);
      pending.complete(_summary(input: 999));

      expect(await refresh, isNull);
      expect(await repository.summary(instance.id, UsagePeriod.today), isNull);
      expect(repository.observedAtFor(instance.id, 'summary:today'), isNull);
    },
  );
}

RemoteInstance _instance() => const RemoteInstance(
  id: 'home',
  name: 'Home',
  address: 'https://magpie.example',
  secretReference: 'home-key',
  secretVersion: 1,
);

UsageTrend _trend(String period) => UsageTrend.fromJson({
  'period': period,
  'bucket': 'hour',
  'series': [],
  'by': {},
});

UsageSummary _summary({
  int input = 0,
  int output = 0,
  int cacheRead = 0,
  int cacheWrite = 0,
}) => UsageSummary.fromJson({
  'period': 'today',
  'input': input,
  'output': output,
  'cache_read': cacheRead,
  'cache_write': cacheWrite,
  'series': [],
});

UsageLedgerRow _row(
  String id,
  int seq, {
  int? routeId,
  int input = 0,
  int output = 0,
}) => UsageLedgerRow.fromJson({
  'id': id,
  'seq': seq,
  'route_id': routeId,
  't': '2026-12-10T10:00:00Z',
  'agent': 'codex',
  'provider': 'openai',
  'model': 'gpt-6',
  'input': input,
  'output': output,
  'cache_read': 0,
  'cache_write': 0,
});

UsageFeedPage _page({
  required String cursor,
  bool hasMore = false,
  List<UsageLedgerRow> rows = const [],
  List<UsageDeletion> deleted = const [],
}) => UsageFeedPage(
  rows: rows,
  deleted: deleted,
  nextCursor: cursor,
  hasMore: hasMore,
);

ProviderQuota _quota(String provider, String window, double remaining) =>
    ProviderQuota(
      provider: provider,
      name: provider,
      plan: null,
      kind: 'subscription',
      asOf: DateTime.utc(2026, 12, 10, 10),
      readAt: DateTime.utc(2026, 12, 10, 10),
      error: null,
      windows: [
        QuotaWindow(
          name: window,
          usedPercent: 100 - remaining,
          remainingPercent: remaining,
          resetAt: DateTime.utc(2026, 12, 11),
          unlimited: false,
          textOnly: false,
          display: null,
          notReadSince: null,
        ),
      ],
    );

class _FakeUsageSource implements UsageSource {
  List<ProviderQuota> quotas = const [];
  int quotaCalls = 0;

  final Map<String, List<UsageSummary>> summaries = {};
  final Map<String, Completer<UsageSummary>> slowSummaries = {};
  final Map<String, Completer<UsageTrend>> slowTrends = {};
  final List<(String, String)> trendRequests = [];
  final Map<String, List<UsageFeedPage>> pages = {};
  final Map<String, UsageSourceException> errors = {};
  final List<String> requestedCursors = [];
  int summaryCalls = 0;

  @override
  Future<UsageTrend> readTrend(
    RemoteInstance instance,
    UsageTrendPeriod period, {
    required String timeZone,
    Map<String, String> filters = const {},
  }) async {
    trendRequests.add((period.query, timeZone));
    final pending = slowTrends.remove(
      '${instance.id}:${period.query}:$timeZone',
    );
    if (pending != null) return pending.future;
    return UsageTrend.fromJson({
      'period': period.query,
      'bucket': 'hour',
      'series': [],
      'by': {},
    });
  }

  @override
  Future<List<ProviderQuota>> readQuotas(RemoteInstance instance) async {
    quotaCalls++;
    return quotas;
  }

  @override
  Future<UsageSummary> readSummary(
    RemoteInstance instance,
    UsagePeriod period,
  ) async {
    summaryCalls++;
    final key = '${instance.id}:${period.query}';
    final slow = slowSummaries.remove(key);
    if (slow != null) return slow.future;
    return summaries[key]!.removeAt(0);
  }

  @override
  Future<UsageFeedPage> readLedger(
    RemoteInstance instance,
    String cursor,
  ) async {
    requestedCursors.add(cursor);
    final error = errors.remove(cursor);
    if (error != null) throw error;
    return pages[cursor]!.removeAt(0);
  }
}
