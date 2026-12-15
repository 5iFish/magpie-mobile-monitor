import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../connections/remote_client.dart';
import '../connections/remote_instance.dart';
import '../storage/mobile_database.dart';
import 'usage_local_today.dart';
import 'usage_models.dart';
import 'usage_time_zone.dart';
import 'usage_trend.dart';

abstract interface class UsageSource {
  Future<UsageSummary> readSummary(RemoteInstance instance, UsagePeriod period);
  Future<UsageTrend> readTrend(
    RemoteInstance instance,
    UsageTrendPeriod period, {
    required String timeZone,
    Map<String, String> filters = const {},
  });
  Future<UsageFeedPage> readLedger(RemoteInstance instance, String cursor);
  Future<List<ProviderQuota>> readQuotas(RemoteInstance instance);
}

class RemoteUsageSource implements UsageSource {
  RemoteUsageSource(
    this.client, {
    DateTime Function() clock = DateTime.now,
    UsageLocalTime Function(DateTime) local = UsageLocalTime.device,
  }) : _today = UsageTodayReader(clock: clock, local: local);

  final UsageTodayReader _today;

  final RemoteClient client;

  @override
  Future<UsageSummary> readSummary(
    RemoteInstance instance,
    UsagePeriod period,
  ) async {
    final response = await client.get(
      instance,
      '/v1/magpie/usage?period=${period.query}',
    );
    final body = _jsonBody(response);
    if (!response.isSuccess) {
      throw UsageSourceException(
        response.statusCode,
        _message(body),
        retryAfter: int.tryParse(response.headers['retry-after'] ?? ''),
      );
    }
    if (body is! Map<String, dynamic>) throw const FormatException('用量汇总格式无效');
    return UsageSummary.fromJson(body);
  }

  @override
  Future<UsageTrend> readTrend(
    RemoteInstance instance,
    UsageTrendPeriod period, {
    required String timeZone,
    Map<String, String> filters = const {},
  }) async {
    final picks = <String, String>{
      for (final entry in filters.entries)
        if (const {
              'model',
              'provider',
              'agent',
              'callerKey',
              'day',
              'account',
              'via',
              'failed',
              'retried',
              'q',
              'purpose',
              'computer',
            }.contains(entry.key) &&
            entry.value.isNotEmpty)
          entry.key: entry.value,
    };
    // day 是网关日下钻，会使合计、排名和小时序列的范围不一致。
    if (period == UsageTrendPeriod.today) picks.remove('day');
    final query = {
      ...picks,
      'period': period.query,
      'offset': '0',
      'limit': '1',
      if (timeZone.isNotEmpty) 'tz': timeZone,
    };
    if (period == UsageTrendPeriod.today) {
      return _today.read(
        instance,
        timeZone,
        picks,
        (range) => _requestTrend(instance, {...query, 'period': range}),
      );
    }
    return UsageTrend.fromJson(await _requestTrend(instance, query));
  }

  Future<Map<String, dynamic>> _requestTrend(
    RemoteInstance instance,
    Map<String, String> query,
  ) async {
    final encoded = query.entries
        .map((entry) => '${entry.key}=${Uri.encodeQueryComponent(entry.value)}')
        .join('&');
    final response = await client.get(
      instance,
      '/v1/magpie/usage/requests?$encoded',
    );
    final body = _jsonBody(response);
    if (!response.isSuccess) {
      throw UsageSourceException(
        response.statusCode,
        _message(body),
        retryAfter: int.tryParse(response.headers['retry-after'] ?? ''),
      );
    }
    if (body is! Map<String, dynamic>) {
      throw const FormatException('用量趋势格式无效');
    }
    if (body['period'] != query['period']) {
      throw const FormatException('网关返回的用量周期与所选范围不一致');
    }
    return body;
  }

  @override
  Future<UsageFeedPage> readLedger(
    RemoteInstance instance,
    String cursor,
  ) async {
    final encoded = Uri.encodeQueryComponent(cursor);
    final response = await client.get(
      instance,
      '/v1/magpie/usage/requests?cursor=$encoded&limit=500',
    );
    final body = _jsonBody(response);
    if (!response.isSuccess) {
      throw UsageSourceException(
        response.statusCode,
        _message(body),
        retryAfter: int.tryParse(response.headers['retry-after'] ?? ''),
      );
    }
    if (body is! Map<String, dynamic>) throw const FormatException('请求账本格式无效');
    return UsageFeedPage.fromJson(body);
  }

  @override
  Future<List<ProviderQuota>> readQuotas(RemoteInstance instance) async {
    final response = await client.get(instance, '/v1/magpie/quotas?kept=1');
    final body = _jsonBody(response);
    if (!response.isSuccess) {
      throw UsageSourceException(
        response.statusCode,
        _message(body),
        retryAfter: int.tryParse(response.headers['retry-after'] ?? ''),
      );
    }
    return quotasFromJson(body);
  }

  Object? _jsonBody(RemoteResponse response) {
    try {
      return response.decodeJson();
    } on FormatException {
      return response.body;
    }
  }

  String _message(Object? body) {
    if (body is Map<String, dynamic>) {
      final error = body['error'];
      if (error is Map<String, dynamic> && error['message'] is String) {
        return error['message'] as String;
      }
      if (error is String) return error;
    }
    return body is String ? body : '';
  }
}

class UsageSourceException implements Exception {
  const UsageSourceException(this.statusCode, this.message, {this.retryAfter});
  final int? retryAfter;
  final int statusCode;
  final String message;
}

class UsageRepository extends ChangeNotifier {
  UsageRepository({
    required this._database,
    required this._source,
    required this._isCurrent,
    DateTime Function()? clock,
    Future<void> Function(Duration)? wait,
  }) : _clock = clock ?? DateTime.now,
       _wait = wait ?? Future<void>.delayed;

  final Database _database;
  final UsageSource _source;
  final bool Function(String instanceId, int secretVersion) _isCurrent;
  final DateTime Function() _clock;
  final Future<void> Function(Duration) _wait;
  final Map<String, Future<UsageSummary?>> _summaryTasks = {};
  final Map<String, Future<UsageTrend?>> _trendTasks = {};
  final Set<String> _summaryAgain = {};
  final Map<String, Future<void>> _ledgerTasks = {};
  final Set<String> _ledgerAgain = {};
  final Map<String, int> _instanceEpochs = {};
  final Map<String, List<ProviderQuota>> _quotas = {};
  final Map<String, DateTime> _quotaObservedAt = {};
  final Map<String, Object> _errors = {};
  final Map<String, DateTime> _observedAt = {};

  Object? errorFor(String instanceId, String key) =>
      _errors[_stateKey(instanceId, key)];
  DateTime? observedAtFor(String instanceId, String key) =>
      _observedAt[_stateKey(instanceId, key)];
  List<ProviderQuota> quotasFor(String instanceId) =>
      _quotas[instanceId] ?? const [];
  DateTime? quotaObservedAt(String instanceId) => _quotaObservedAt[instanceId];

  Future<List<ProviderQuota>> restoreQuotas(RemoteInstance instance) async {
    final rows = await _database.query(
      'remote_cache',
      columns: ['payload', 'observed_at', 'secret_version'],
      where: 'instance_id = ? AND data_key = ?',
      whereArgs: [instance.id, 'quotas'],
      limit: 1,
    );
    if (rows.isEmpty || !_accepts(instance, _epochFor(instance.id))) {
      return quotasFor(instance.id);
    }
    final row = rows.single;
    if (row['secret_version'] != instance.secretVersion) {
      return quotasFor(instance.id);
    }
    try {
      final quotas = quotasFromJson(jsonDecode(row['payload']! as String));
      _quotas[instance.id] = quotas;
      final observedAt = parseAbsoluteInstant(row['observed_at']);
      if (observedAt != null) _quotaObservedAt[instance.id] = observedAt;
      _errors.remove(_stateKey(instance.id, 'quotas'));
      notifyListeners();
      return quotas;
    } on FormatException catch (error) {
      _errors[_stateKey(instance.id, 'quotas')] = error;
      return quotasFor(instance.id);
    }
  }

  Future<void> clearInstanceData(String instanceId) async {
    _instanceEpochs[instanceId] = _epochFor(instanceId) + 1;
    await _database.transaction((transaction) async {
      await MobileDatabase.clearInstanceData(transaction, instanceId);
    });

    _quotas.remove(instanceId);
    _quotaObservedAt.remove(instanceId);
    final prefix = '$instanceId:';
    _errors.removeWhere((key, _) => key.startsWith(prefix));
    _observedAt.removeWhere((key, _) => key.startsWith(prefix));
    notifyListeners();
  }

  Future<UsageSummary?> summary(String instanceId, UsagePeriod period) async {
    final row = await _readCache(instanceId, 'summary:${period.query}');
    if (row != null) {
      final observedAt = parseAbsoluteInstant(row['observed_at']);
      if (observedAt != null) {
        _observedAt.putIfAbsent(
          _stateKey(instanceId, 'summary:${period.query}'),
          () => observedAt,
        );
      }
    }
    return row == null
        ? null
        : UsageSummary.fromJson(_decodeMap(row['payload']!));
  }

  Future<UsageSummary?> refreshSummary(
    RemoteInstance instance,
    UsagePeriod period,
  ) {
    final epoch = _epochFor(instance.id);
    final stateKey = _stateKey(instance.id, 'summary:${period.query}');
    final taskKey = '$stateKey:${instance.secretVersion}:$epoch';
    final existing = _summaryTasks[taskKey];
    if (existing != null) {
      _summaryAgain.add(taskKey);
      return existing;
    }
    late Future<UsageSummary?> task;
    task = _refreshSummaryLoop(instance, period, taskKey, stateKey, epoch)
        .whenComplete(() {
          if (identical(_summaryTasks[taskKey], task)) {
            _summaryTasks.remove(taskKey);
          }
        });
    _summaryTasks[taskKey] = task;
    return task;
  }

  Future<UsageTrend?> refreshTrend(
    RemoteInstance instance,
    UsageTrendPeriod period, {
    required String timeZone,
    Map<String, String> filters = const {},
  }) {
    final epoch = _epochFor(instance.id);
    final filterKeys = filters.keys.toList()..sort();
    final stableFilters = Map<String, String>.unmodifiable({
      for (final key in filterKeys) key: filters[key]!,
    });
    final day = period == UsageTrendPeriod.today
        ? usageDayStart(_clock())
        : null;
    final taskKey = jsonEncode([
      instance.id,
      instance.secretVersion,
      epoch,
      period.query,
      timeZone,
      stableFilters,
      day?.millisecondsSinceEpoch,
    ]);
    final existing = _trendTasks[taskKey];
    if (existing != null) return existing;
    late Future<UsageTrend?> task;
    task = _readTrend(instance, period, timeZone, stableFilters, epoch)
        .whenComplete(() {
          if (identical(_trendTasks[taskKey], task)) {
            _trendTasks.remove(taskKey);
          }
        });
    _trendTasks[taskKey] = task;
    return task;
  }

  Future<UsageTrend?> _readTrend(
    RemoteInstance instance,
    UsageTrendPeriod period,
    String timeZone,
    Map<String, String> filters,
    int epoch,
  ) async {
    try {
      final trend = await _source.readTrend(
        instance,
        period,
        timeZone: timeZone,
        filters: filters,
      );
      return _accepts(instance, epoch) ? trend : null;
    } catch (_) {
      if (!_accepts(instance, epoch)) return null;
      rethrow;
    }
  }

  Future<UsageSummary?> _refreshSummaryLoop(
    RemoteInstance instance,
    UsagePeriod period,
    String taskKey,
    String stateKey,
    int epoch,
  ) async {
    UsageSummary? latest;
    do {
      _summaryAgain.remove(taskKey);
      try {
        final value = await _source.readSummary(instance, period);
        if (!_accepts(instance, epoch)) return latest;
        await _writeCache(
          instance,
          'summary:${period.query}',
          jsonEncode(value.toJson()),
        );
        if (!_accepts(instance, epoch)) return null;
        latest = value;
        _errors.remove(stateKey);
        _observedAt[stateKey] = _clock();
        notifyListeners();
      } catch (error) {
        if (!_accepts(instance, epoch)) return latest;
        _errors[stateKey] = error;
        notifyListeners();
        rethrow;
      }
    } while (_summaryAgain.remove(taskKey));
    return latest;
  }

  Future<List<ProviderQuota>> refreshQuotas(RemoteInstance instance) async {
    final key = _stateKey(instance.id, 'quotas');
    final epoch = _epochFor(instance.id);
    try {
      final quotas = await _source.readQuotas(instance);
      if (!_accepts(instance, epoch)) {
        return quotasFor(instance.id);
      }
      await _writeCache(
        instance,
        'quotas',
        jsonEncode({'data': quotas.map((quota) => quota.toJson()).toList()}),
      );
      if (!_accepts(instance, epoch)) return quotasFor(instance.id);
      _quotas[instance.id] = List.unmodifiable(quotas);
      _quotaObservedAt[instance.id] = _clock();
      _errors.remove(key);
      notifyListeners();
      return _quotas[instance.id]!;
    } catch (error) {
      if (_accepts(instance, epoch)) {
        _errors[key] = error;
        notifyListeners();
      }
      rethrow;
    }
  }

  Future<void> syncLedger(RemoteInstance instance) {
    final epoch = _epochFor(instance.id);
    final taskKey =
        '${_stateKey(instance.id, 'ledger')}:${instance.secretVersion}:$epoch';
    final existing = _ledgerTasks[taskKey];
    if (existing != null) {
      _ledgerAgain.add(taskKey);
      return existing;
    }
    late Future<void> task;
    task = _syncLedgerLoop(instance, epoch, taskKey).whenComplete(() {
      if (identical(_ledgerTasks[taskKey], task)) {
        _ledgerTasks.remove(taskKey);
      }
    });
    _ledgerTasks[taskKey] = task;
    return task;
  }

  Future<void> _syncLedgerLoop(
    RemoteInstance instance,
    int epoch,
    String taskKey,
  ) async {
    do {
      _ledgerAgain.remove(taskKey);
      await _syncLedgerPass(instance, epoch);
    } while (_ledgerAgain.remove(taskKey) && _accepts(instance, epoch));
  }

  Future<void> _syncLedgerPass(RemoteInstance instance, int epoch) async {
    if (!_accepts(instance, epoch)) return;
    var cursor = await _cursorFor(instance, epoch);
    var rebuilding = false;
    var busyRetries = 0;
    while (_accepts(instance, epoch)) {
      UsageFeedPage page;
      try {
        page = await _source.readLedger(instance, cursor);
      } on UsageSourceException catch (error) {
        if (!_accepts(instance, epoch)) return;
        if (error.statusCode == 503 && busyRetries++ < 2) {
          final seconds = error.retryAfter ?? 2;
          if (seconds > 60) rethrow;
          await _wait(Duration(seconds: seconds.clamp(1, 60)));
          continue;
        }
        if ((error.statusCode != 410 && error.statusCode != 400) ||
            cursor == 'start' ||
            rebuilding) {
          rethrow;
        }
        cursor = 'start';
        rebuilding = true;
        continue;
      }
      if (!_accepts(instance, epoch)) return;
      if (page.nextCursor.isEmpty ||
          (page.hasMore && page.nextCursor == cursor)) {
        throw const FormatException('请求账本没有推进同步游标');
      }
      await _applyPage(
        instance,
        page,
        rebuilding: rebuilding,
        firstPage: cursor == 'start',
        epoch: epoch,
      );
      if (!_accepts(instance, epoch)) return;
      if (rebuilding && page.hasMore) {
        cursor = page.nextCursor;
        continue;
      }
      cursor = page.nextCursor;
      _errors.remove(_stateKey(instance.id, 'ledger'));
      _observedAt[_stateKey(instance.id, 'ledger')] = _clock();
      notifyListeners();
      if (!page.hasMore) break;
    }
  }

  Future<String> _cursorFor(RemoteInstance instance, int epoch) async {
    final rows = await _database.query(
      'usage_sync',
      where: 'instance_id = ?',
      whereArgs: [instance.id],
      limit: 1,
    );
    if (!_accepts(instance, epoch) || rows.isEmpty) return 'start';
    final row = rows.single;
    if (row['secret_version'] != instance.secretVersion) {
      await _resetLedger(instance, epoch);
      return 'start';
    }
    return row['cursor'] as String;
  }

  Future<void> _applyPage(
    RemoteInstance instance,
    UsageFeedPage page, {
    required bool rebuilding,
    required bool firstPage,
    required int epoch,
  }) async {
    await _database.transaction((transaction) async {
      if (!_accepts(instance, epoch)) return;
      // Stage a replacement on this SQLite connection. Readers keep the old
      // ledger and cursor until the last replacement page commits.
      final rowsTable = rebuilding ? 'staged_usage_rows' : 'usage_rows';
      final tombTable = rebuilding
          ? 'staged_usage_tombstones'
          : 'usage_tombstones';
      if (rebuilding && firstPage) {
        for (final table in ['usage_rows', 'usage_tombstones']) {
          await transaction.execute(
            'CREATE TEMP TABLE IF NOT EXISTS staged_$table AS SELECT * FROM $table WHERE 0',
          );
          await transaction.execute(
            'CREATE UNIQUE INDEX IF NOT EXISTS temp.staged_${table}_key ON staged_$table(instance_id, row_id)',
          );
          await transaction.delete(
            'staged_$table',
            where: 'instance_id = ?',
            whereArgs: [instance.id],
          );
        }
      }
      for (final deletion in page.deleted) {
        if (deletion.id.isEmpty) continue;
        final existing = await transaction.query(
          rowsTable,
          columns: ['seq'],
          where: 'instance_id = ? AND row_id = ?',
          whereArgs: [instance.id, deletion.id],
          limit: 1,
        );
        final currentSeq = existing.isEmpty
            ? -1
            : existing.single['seq'] as int;
        final tomb = await transaction.query(
          tombTable,
          columns: ['seq'],
          where: 'instance_id = ? AND row_id = ?',
          whereArgs: [instance.id, deletion.id],
        );
        if (deletion.seq >= currentSeq &&
            (tomb.isEmpty || deletion.seq > (tomb.first['seq'] as int))) {
          await transaction.delete(
            rowsTable,
            where: 'instance_id = ? AND row_id = ? AND seq <= ?',
            whereArgs: [instance.id, deletion.id, deletion.seq],
          );
          await transaction.insert(tombTable, {
            'instance_id': instance.id,
            'row_id': deletion.id,
            'seq': deletion.seq,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      for (final row in page.rows) {
        if (row.id.isEmpty) continue;
        final tombstone = await transaction.query(
          tombTable,
          columns: ['seq'],
          where: 'instance_id = ? AND row_id = ?',
          whereArgs: [instance.id, row.id],
          limit: 1,
        );
        final deletedAt = tombstone.isEmpty
            ? -1
            : tombstone.single['seq'] as int;
        if (row.seq <= deletedAt) continue;
        final existing = await transaction.query(
          rowsTable,
          columns: ['seq'],
          where: 'instance_id = ? AND row_id = ?',
          whereArgs: [instance.id, row.id],
          limit: 1,
        );
        final oldSeq = existing.isEmpty ? -1 : existing.single['seq'] as int;
        if (row.seq <= oldSeq) continue;
        await transaction.delete(
          tombTable,
          where: 'instance_id = ? AND row_id = ?',
          whereArgs: [instance.id, row.id],
        );
        await transaction.insert(rowsTable, {
          'instance_id': instance.id,
          'row_id': row.id,
          'seq': row.seq,
          'route_id': row.routeId,
          'occurred_at': (row.time ?? _clock()).toUtc().toIso8601String(),
          'payload': jsonEncode(row.toJson()),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      if (rebuilding) {
        if (page.hasMore) return;
        for (final table in ['usage_rows', 'usage_tombstones']) {
          await transaction.delete(
            table,
            where: 'instance_id = ?',
            whereArgs: [instance.id],
          );
          await transaction.rawInsert(
            'INSERT INTO $table SELECT * FROM staged_$table WHERE instance_id = ?',
            [instance.id],
          );
          await transaction.delete(
            'staged_$table',
            where: 'instance_id = ?',
            whereArgs: [instance.id],
          );
        }
      }
      await transaction.insert('usage_sync', {
        'instance_id': instance.id,
        'cursor': page.nextCursor,
        'secret_version': instance.secretVersion,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<List<UsageLedgerRow>> rows(String instanceId) async {
    final stored = await _database.query(
      'usage_rows',
      where: 'instance_id = ?',
      whereArgs: [instanceId],
      orderBy: 'occurred_at DESC, seq DESC',
    );
    return List.unmodifiable(
      stored.map(
        (row) => UsageLedgerRow.fromStoredJson(row['payload']! as String),
      ),
    );
  }

  Future<List<UsageLedgerRow>> rowsForRoute(
    String instanceId,
    int routeId,
  ) async {
    final stored = await _database.query(
      'usage_rows',
      where: 'instance_id = ? AND route_id = ?',
      whereArgs: [instanceId, routeId],
      orderBy: 'occurred_at ASC, seq ASC',
    );
    return List.unmodifiable(
      stored.map(
        (row) => UsageLedgerRow.fromStoredJson(row['payload']! as String),
      ),
    );
  }

  Future<String?> ledgerCursor(String instanceId) async {
    final rows = await _database.query(
      'usage_sync',
      columns: ['cursor'],
      where: 'instance_id = ?',
      whereArgs: [instanceId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single['cursor'] as String;
  }

  Future<void> _writeCache(
    RemoteInstance instance,
    String key,
    String payload,
  ) async {
    await _database.insert('remote_cache', {
      'instance_id': instance.id,
      'data_key': key,
      'payload': payload,
      'observed_at': _clock().toUtc().toIso8601String(),
      'secret_version': instance.secretVersion,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Map<String, String>?> _readCache(String instanceId, String key) async {
    final rows = await _database.query(
      'remote_cache',
      columns: ['payload', 'observed_at'],
      where: 'instance_id = ? AND data_key = ?',
      whereArgs: [instanceId, key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return {
      'payload': rows.single['payload']! as String,
      'observed_at': rows.single['observed_at']! as String,
    };
  }

  Future<void> _resetLedger(RemoteInstance instance, int epoch) async {
    if (!_accepts(instance, epoch)) return;
    await _database.transaction((transaction) async {
      if (!_accepts(instance, epoch)) return;
      await _deleteLedgerRows(transaction, instance.id);
      await _deleteTombstones(transaction, instance.id);
      await transaction.delete(
        'usage_sync',
        where: 'instance_id = ?',
        whereArgs: [instance.id],
      );
    });
  }

  Future<void> _deleteLedgerRows(
    DatabaseExecutor transaction,
    String instanceId,
  ) async {
    await transaction.delete(
      'usage_rows',
      where: 'instance_id = ?',
      whereArgs: [instanceId],
    );
  }

  Future<void> _deleteTombstones(
    DatabaseExecutor transaction,
    String instanceId,
  ) async {
    await transaction.delete(
      'usage_tombstones',
      where: 'instance_id = ?',
      whereArgs: [instanceId],
    );
  }

  String _stateKey(String instanceId, String key) => '$instanceId:$key';

  int _epochFor(String instanceId) => _instanceEpochs[instanceId] ?? 0;

  bool _accepts(RemoteInstance instance, int epoch) =>
      _isCurrent(instance.id, instance.secretVersion) &&
      _epochFor(instance.id) == epoch;

  Map<String, dynamic> _decodeMap(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('本地用量汇总格式无效');
    }
    return decoded;
  }
}
