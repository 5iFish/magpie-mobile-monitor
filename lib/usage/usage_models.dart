import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'usage_time_zone.dart';
import 'usage_trend.dart';

enum UsagePeriod {
  today('today', '今天'),
  sevenDays('7d', '近七天');

  const UsagePeriod(this.query, this.label);

  final String query;
  final String label;
}

List<UsageLedgerRow> ledgerRowsForPeriod(
  List<UsageLedgerRow> rows,
  UsagePeriod period, {
  required DateTime now,
  DateTime? periodStart,
  UsageLocalTime Function(DateTime) local = UsageLocalTime.device,
}) {
  final localNow = now.toUtc().toLocal();
  // 今天与趋势共用手机日界线；仅七天沿用网关摘要的绝对起点。
  final start = period == UsagePeriod.today
      ? usageDayStart(now, local: local)
      : periodStart ??
            DateTime(localNow.year, localNow.month, localNow.day - 6);
  return List.unmodifiable(
    rows.where((row) {
      final time = row.time;
      return time != null && !time.isBefore(start) && !time.isAfter(localNow);
    }),
  );
}

@immutable
class UsagePoint {
  const UsagePoint({
    required this.label,
    required this.time,
    required this.input,
    required this.output,
    required this.cacheRead,
    required this.cacheWrite,
  });

  final String label;
  final DateTime? time;
  final int input;
  final int output;
  final int cacheRead;
  final int cacheWrite;

  int get allTokens => input + output + cacheRead + cacheWrite;

  factory UsagePoint.fromJson(Map<String, dynamic> json) => UsagePoint(
    label: json['label'] is String ? json['label'] as String : '',
    time: parseAbsoluteInstant(json['time']),
    input: _int(json['input']),
    output: _int(json['output']),
    cacheRead: _int(json['cache_read']),
    cacheWrite: _int(json['cache_write']),
  );
}

@immutable
class UsageSummary {
  const UsageSummary({
    required this.period,
    required this.since,
    this.until,
    required this.calls,
    required this.input,
    required this.output,
    required this.cacheRead,
    required this.cacheWrite,
    required this.reasoning,
    required this.bucket,
    required this.series,
  });

  final String period;
  final DateTime? since;
  final DateTime? until;
  final int calls;
  final int input;
  final int output;
  final int cacheRead;
  final int cacheWrite;
  final int reasoning;
  final String bucket;
  final List<UsagePoint> series;

  int get allTokens => input + output + cacheRead + cacheWrite;

  int get cacheTokens => cacheRead + cacheWrite;

  // 仅供应用内明细使用。网关摘要和小组件快照仍按其原有周期存取。
  factory UsageSummary.localToday(UsageTrend trend) => UsageSummary(
    period: 'today',
    since: trend.since,
    until: trend.localToday ? trend.until : null,
    calls: trend.total.calls,
    input: trend.total.input,
    output: trend.total.output,
    cacheRead: trend.total.cacheRead,
    cacheWrite: trend.total.cacheWrite,
    reasoning: trend.total.reasoning,
    bucket: trend.bucket,
    series: List.unmodifiable(
      trend.series.map(
        (p) => UsagePoint(
          label: trend.tick(p),
          time: p.time,
          input: p.input,
          output: p.output,
          cacheRead: p.cacheRead,
          cacheWrite: p.cacheWrite,
        ),
      ),
    ),
  );

  factory UsageSummary.fromJson(Map<String, dynamic> json) {
    final points = json['series'];
    return UsageSummary(
      period: json['period'] is String ? json['period'] as String : '',
      since: parseAbsoluteInstant(json['since']),
      calls: _int(json['calls']),
      input: _int(json['input']),
      output: _int(json['output']),
      cacheRead: _int(json['cache_read']),
      cacheWrite: _int(json['cache_write']),
      reasoning: _int(json['reasoning']),
      bucket: json['bucket'] is String ? json['bucket'] as String : '',
      series: points is List
          ? List.unmodifiable(
              points.whereType<Map<String, dynamic>>().map(UsagePoint.fromJson),
            )
          : const [],
    );
  }

  Map<String, Object?> toJson() => {
    'period': period,
    'since': since?.toUtc().toIso8601String(),
    'calls': calls,
    'input': input,
    'output': output,
    'cache_read': cacheRead,
    'cache_write': cacheWrite,
    'reasoning': reasoning,
    'bucket': bucket,
    'series': series
        .map(
          (point) => {
            'label': point.label,
            'time': point.time?.toUtc().toIso8601String(),
            'input': point.input,
            'output': point.output,
            'cache_read': point.cacheRead,
            'cache_write': point.cacheWrite,
          },
        )
        .toList(),
  };
}

@immutable
class UsageLedgerRow {
  const UsageLedgerRow({
    required this.id,
    required this.seq,
    required this.routeId,
    required this.time,
    required this.agent,
    required this.provider,
    required this.model,
    required this.input,
    required this.output,
    required this.cacheRead,
    required this.cacheWrite,
    required this.status,
    required this.failed,
    required this.origin,
    required this.providerName,
    required this.agentName,
  });

  final String id;
  final int seq;
  final int? routeId;
  final DateTime? time;
  final String agent;
  final String provider;
  final String model;
  final int input;
  final int output;
  final int cacheRead;
  final int cacheWrite;
  final int? status;
  final bool failed;
  final String origin;
  final String providerName;
  final String agentName;

  int get attributableTokens => input + output + cacheRead + cacheWrite;

  factory UsageLedgerRow.fromJson(Map<String, dynamic> json) {
    final routeId = _int(json['route_id']);
    final id = json['id'];
    return UsageLedgerRow(
      id: id is String ? id : '',
      seq: _int(json['seq']),
      routeId: routeId > 0 ? routeId : null,
      time: parseAbsoluteInstant(json['t']),
      agent: json['agent'] is String ? json['agent'] as String : '',
      provider: json['provider'] is String ? json['provider'] as String : '',
      model: json['model'] is String ? json['model'] as String : '',
      input: _int(json['input']),
      output: _int(json['output']),
      cacheRead: _int(json['cache_read']),
      cacheWrite: _int(json['cache_write']),
      status: _int(json['status']),
      failed: json['failed'] is bool ? json['failed'] as bool : false,
      origin: json['origin'] is String ? json['origin'] as String : '',
      providerName: json['providerName'] is String
          ? json['providerName'] as String
          : '',
      agentName: json['agentName'] is String ? json['agentName'] as String : '',
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'seq': seq,
    'route_id': routeId,
    't': time?.toUtc().toIso8601String(),
    'agent': agent,
    'provider': provider,
    'model': model,
    'input': input,
    'output': output,
    'cache_read': cacheRead,
    'cache_write': cacheWrite,
    'status': status,
    'failed': failed,
    'origin': origin,
    'providerName': providerName,
    'agentName': agentName,
  };

  // A row as GET /v1/magpie/usage/requests sends it. The gateway names the
  // tokens `in` and `out` and tells no `failed`: whether the call failed is
  // read as the gateway reads it (usage.Record.Failed).
  factory UsageLedgerRow.fromGateway(Map<String, dynamic> json) =>
      UsageLedgerRow.fromJson({
        ...json,
        'input': json['in'],
        'output': json['out'],
        'failed': _failedOnGateway(json),
      });

  factory UsageLedgerRow.fromStoredJson(String source) =>
      UsageLedgerRow.fromJson(_decodeMap(source));
}

@immutable
class UsageDeletion {
  const UsageDeletion({required this.id, required this.seq});

  final String id;
  final int seq;

  factory UsageDeletion.fromJson(Map<String, dynamic> json) {
    return UsageDeletion(
      id: json['id'] is String ? json['id'] as String : '',
      seq: _int(json['seq']),
    );
  }
}

@immutable
class UsageFeedPage {
  const UsageFeedPage({
    required this.rows,
    required this.deleted,
    required this.nextCursor,
    required this.hasMore,
  });

  final List<UsageLedgerRow> rows;
  final List<UsageDeletion> deleted;
  final String nextCursor;
  final bool hasMore;

  factory UsageFeedPage.fromJson(Map<String, dynamic> json) {
    final rows = json['rows'];
    final deleted = json['deleted'];
    return UsageFeedPage(
      rows: rows is List
          ? List.unmodifiable(
              rows.whereType<Map<String, dynamic>>().map(
                UsageLedgerRow.fromGateway,
              ),
            )
          : const [],
      deleted: deleted is List
          ? List.unmodifiable(
              deleted.whereType<Map<String, dynamic>>().map(
                UsageDeletion.fromJson,
              ),
            )
          : const [],
      nextCursor: json['next_cursor'] is String
          ? json['next_cursor'] as String
          : '',
      hasMore: json['has_more'] is bool ? json['has_more'] as bool : false,
    );
  }
}

@immutable
class QuotaWindow {
  const QuotaWindow({
    required this.name,
    this.lane = '',
    required this.usedPercent,
    required this.remainingPercent,
    required this.resetAt,
    required this.unlimited,
    required this.textOnly,
    required this.display,
    required this.notReadSince,
    this.pool,
    this.aside = false,
  });

  final String name;
  final String lane;
  final double? usedPercent;
  final double? remainingPercent;
  final DateTime? resetAt;
  final bool unlimited;
  final bool textOnly;
  final String? display;
  final DateTime? notReadSince;
  final String? pool;
  final bool aside;

  Map<String, Object?> toJson() => {
    'name': name,
    'lane': lane,
    'used': usedPercent,
    'remaining': remainingPercent,
    'resetsAt': resetAt?.toUtc().toIso8601String(),
    'unlimited': unlimited,
    'text': textOnly,
    'display': display,
    'notReadSince': notReadSince?.toUtc().toIso8601String(),
    'pool': safeQuotaPool(pool),
    'aside': aside,
  };

  factory QuotaWindow.fromJson(Map<String, dynamic> json) => QuotaWindow(
    name: json['name'] is String ? json['name'] as String : '',
    lane: json['lane'] as String? ?? '',
    usedPercent: _nullableDouble(json['used']),
    remainingPercent:
        json['notReadSince'] == null &&
            json['text'] != true &&
            json['balance'] == null
        ? _nullableDouble(json['remaining'])
        : null,
    resetAt: json['resetsAt'] is String
        ? parseAbsoluteInstant(json['resetsAt'])
        : null,
    unlimited: json['unlimited'] is bool ? json['unlimited'] as bool : false,
    textOnly: json['text'] is bool ? json['text'] as bool : false,
    display: json['display'] is String ? json['display'] as String : null,
    notReadSince: json['notReadSince'] is String
        ? parseAbsoluteInstant(json['notReadSince'])
        : null,
    pool: safeQuotaPool(json['pool']),
    aside: json['aside'] is bool ? json['aside'] as bool : false,
  );
}

@immutable
class ProviderQuota {
  const ProviderQuota({
    required this.provider,
    required this.name,
    this.account = '',
    this.pin = '',
    this.from = '',
    required this.plan,
    required this.kind,
    required this.asOf,
    required this.readAt,
    required this.error,
    required this.windows,
  });

  final String provider;
  final String name;
  final String? plan;
  final String account;
  /// The gateway's stable account/key identity, when it can identify one.
  ///
  /// `/v1/magpie/quotas` calls this `pin` and uses the same value as
  /// `/v1/magpie/accounts` and `X-Magpie-Account`. Older gateways and remote
  /// cards may omit it, so callers must retain the account fallback.
  final String pin;
  final String from;
  final String kind;
  final DateTime? asOf;
  final DateTime? readAt;
  final String? error;
  final List<QuotaWindow> windows;

  Map<String, Object?> toJson() => {
    'provider': provider,
    'name': name,
    'user': account,
    'pin': pin,
    'from': from,
    'plan': plan,
    'kind': kind,
    'asOf': asOf?.toUtc().toIso8601String(),
    'readAt': readAt?.toUtc().toIso8601String(),
    'error': error,
    'windows': windows.map((window) => window.toJson()).toList(),
  };

  factory ProviderQuota.fromJson(Map<String, dynamic> json) {
    final windows = json['windows'];
    return ProviderQuota(
      provider: json['provider'] is String ? json['provider'] as String : '',
      name: json['name'] is String ? json['name'] as String : '',
      account:
          (json['user'] ?? json['seat'] ?? json['alias'] ?? json['name'])
              as String? ??
          '',
      pin: json['pin'] is String ? json['pin'] as String : '',
      from: json['from'] as String? ?? '',
      plan: json['plan'] is String ? json['plan'] as String : null,
      kind: json['kind'] is String ? json['kind'] as String : '',
      asOf: json['asOf'] is String ? parseAbsoluteInstant(json['asOf']) : null,
      readAt: json['readAt'] is String
          ? parseAbsoluteInstant(json['readAt'])
          : null,
      error: json['error'] is String ? json['error'] as String : null,
      windows: windows is List
          ? List.unmodifiable(
              windows.whereType<Map<String, dynamic>>().map(
                QuotaWindow.fromJson,
              ),
            )
          : const [],
    );
  }
}

List<ProviderQuota> quotasFromJson(Object? body) {
  final data = body is Map<String, dynamic> ? body['data'] : body;
  if (data is! List) {
    throw const FormatException('远端额度格式无效');
  }
  return List.unmodifiable(
    data.whereType<Map<String, dynamic>>().map(ProviderQuota.fromJson),
  );
}

Map<String, dynamic> _decodeMap(String source) {
  final decoded = jsonDecode(source);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('本地请求记录格式无效');
  }
  return decoded;
}

int _int(Object? value) => value is num ? value.toInt() : 0;

// The gateway's rule for a failed call (usage.Record.Failed): an error
// status or an error on the row, unless the agent itself canceled the call.
bool _failedOnGateway(Map<String, dynamic> json) {
  final status = _int(json['status']);
  final error = json['err'];
  final canceled =
      status == 499 &&
      (json['err_type'] == 'agent_canceled' ||
          error == 'the agent canceled the request');
  return (status >= 400 || error is String && error.isNotEmpty) && !canceled;
}

double? _nullableDouble(Object? value) =>
    value is num ? value.toDouble() : null;

String? safeQuotaPool(Object? value) {
  if (value is! String) return null;
  final pool = value.trim();
  if (pool.isEmpty || pool.runes.length > 80) return null;
  if (pool.toLowerCase() == 'claude/codex') return pool;
  if (!RegExp(r'^[\p{L}\p{M}\p{N} _&().+-]+$', unicode: true).hasMatch(pool)) {
    return null;
  }
  if (RegExp(
        r'^(?:[\w-]+\.)+[a-z]{2,}$',
        caseSensitive: false,
      ).hasMatch(pool) ||
      RegExp(r'^(?:\d{1,3}\.){3}\d{1,3}$').hasMatch(pool) ||
      RegExp(
        r'(?:sk|ghp|gho|ghu|ghs|github_pat|xox[baprs]|AIza|AKIA|ASIA|bearer|token|secret|password|api[_-]?key)[_-]?[A-Za-z0-9_-]{8,}',
        caseSensitive: false,
      ).hasMatch(pool)) {
    return null;
  }
  return pool;
}
