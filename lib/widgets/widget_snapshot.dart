import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';

import '../connections/remote_instance.dart';
import '../routes/route_monitor_state.dart';
import '../usage/usage_models.dart';
import '../usage/quota_follow_preferences.dart';

@immutable
class WidgetSnapshot {
  const WidgetSnapshot({
    required this.instanceId,
    required this.name,
    required this.activeCount,
    required this.route,
    required this.allTokens,
    required this.period,
    required this.usageObservedAt,
    required this.routeObservedAt,
    required this.quotaObservedAt,
    required this.quota,
    this.windows = const {},
    this.periods = const {},
    this.settledTokens,
    this.settledAt,
  });

  static const schemaVersion = 1;

  final Map<String, dynamic> windows;
  final Map<String, dynamic> periods;
  final int? settledTokens;
  final DateTime? settledAt;
  final String instanceId;
  final String name;
  final int activeCount;
  final Map<String, Object?>? route;
  final int? allTokens;
  final String period;
  final DateTime? usageObservedAt;
  final DateTime? routeObservedAt;
  final DateTime? quotaObservedAt;
  final Map<String, Object?>? quota;

  factory WidgetSnapshot.fromState({
    required RemoteInstance instance,
    required RouteMonitorState routeState,
    required UsageSummary? summary,
    required List<ProviderQuota> quotas,
    required DateTime? routeObservedAt,
    required DateTime? usageObservedAt,
    required DateTime? quotaObservedAt,
    WidgetSnapshot? previous,
    int? settledTokens,
    DateTime? settledAt,
  }) {
    final old = previous?.instanceId == instance.id ? previous : null;
    bool current(DateTime? next, DateTime? last) =>
        next != null && (last == null || !next.isBefore(last));
    final routeRead = current(routeObservedAt, old?.routeObservedAt);
    final quotaRead = current(quotaObservedAt, old?.quotaObservedAt);
    final periods = Map<String, dynamic>.of(old?.periods ?? {});
    final key = summary?.period ?? 'today';
    final usageRead =
        summary != null && current(usageObservedAt, _date(periods[key]?['at']));
    if (usageRead) {
      periods[key] = {
        'tokens': summary.allTokens,
        'calls': summary.calls,
        'at': _iso(usageObservedAt),
        'input': summary.input,
        'output': summary.output,
        'cache': summary.cacheTokens,
      };
    }
    final windows = quotaRead
        ? _windowSummaries(instance.id, quotas)
        : old?.windows ?? {};
    final settlement =
        settledTokens != null && current(settledAt, old?.settledAt);
    return WidgetSnapshot(
      instanceId: instance.id,
      name: _label(instance.name),
      activeCount: routeRead ? routeState.activeCount : old?.activeCount ?? 0,
      route: routeRead ? _routeSummary(routeState) : old?.route,
      routeObservedAt: routeRead ? routeObservedAt : old?.routeObservedAt,
      allTokens: usageRead ? summary.allTokens : old?.allTokens,
      period: usageRead ? key : old?.period ?? 'today',
      usageObservedAt: usageRead ? usageObservedAt : old?.usageObservedAt,
      quotaObservedAt: quotaRead ? quotaObservedAt : old?.quotaObservedAt,
      // Keep the legacy single-window summary unchanged; supplier IDs are only
      // needed in the selectable windows map.
      quota: quotaRead
          ? (windows.isEmpty
                ? null
                : (Map<String, Object?>.from(windows.values.first as Map)
                    ..remove('supplierKey')
                    ..remove('groupName')))
          : old?.quota,
      windows: windows,
      periods: periods,
      settledTokens: settlement ? settledTokens : old?.settledTokens,
      settledAt: settlement ? settledAt : old?.settledAt,
    );
  }

  factory WidgetSnapshot.decode(String source) {
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      rethrow;
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('桌面小组件快照格式无效');
    }

    final version = decoded['schemaVersion'];
    if (version is! int || version != schemaVersion) {
      throw const FormatException('不支持此桌面小组件快照版本');
    }
    final instanceId = decoded['instanceId'];
    if (instanceId is! String || instanceId.isEmpty) {
      throw const FormatException('桌面小组件快照缺少网关 ID');
    }

    final windows = decoded['windows'] ?? <String, dynamic>{};
    final periods = decoded['periods'] ?? <String, dynamic>{};
    if (windows is! Map<String, dynamic> ||
        periods is! Map<String, dynamic> ||
        windows.values.any((v) => v is! Map<String, dynamic>) ||
        periods.values.any((v) => v is! Map<String, dynamic>)) {
      throw const FormatException('桌面小组件窗口或周期格式无效');
    }
    return WidgetSnapshot(
      instanceId: instanceId,
      name: _string(decoded['name']) ?? '',
      activeCount: _nonNegativeInt(decoded['activeCount']) ?? 0,
      route: _routeMap(decoded['route']),
      allTokens: _nonNegativeInt(decoded['allTokens']),
      period: _string(decoded['period']) ?? 'today',
      usageObservedAt: _date(decoded['usageObservedAt']),
      routeObservedAt: _date(decoded['routeObservedAt']),
      quotaObservedAt: _date(decoded['quotaObservedAt']),
      quota: _quotaMap(decoded['quota']),
      windows: {for (final e in windows.entries) e.key: _quotaMap(e.value)},
      periods: {
        for (final key in ['today', '7d'])
          if (periods[key] case final Map value)
            key: {
              for (final field in [
                'tokens',
                'calls',
                'input',
                'output',
                'cache',
              ])
                if (value.containsKey(field))
                  field: _nonNegativeInt(value[field]),
              'at': _iso(_date(value['at'])),
            },
      },
      settledTokens: _nonNegativeInt(decoded['settledTokens']),
      settledAt: _date(decoded['settledAt']),
    );
  }

  String encode() => jsonEncode({
    'schemaVersion': schemaVersion,
    'instanceId': instanceId,
    'name': name,
    'activeCount': activeCount,
    'route': route,
    'allTokens': allTokens,
    'period': period,
    'usageObservedAt': _iso(usageObservedAt),
    'routeObservedAt': _iso(routeObservedAt),
    'quotaObservedAt': _iso(quotaObservedAt),
    'quota': quota,
    'windows': windows,
    'periods': periods,
    'settledTokens': settledTokens,
    'settledAt': _iso(settledAt),
  });

  static Map<String, Object?>? _routeSummary(RouteMonitorState state) {
    final activity = state.activeRoutes.values.firstOrNull?.current;
    if (activity == null) return null;
    return Map.unmodifiable({
      'agent': _label(activity.agent),
      'provider': _safe(activity.provider),
      'model': _safe(activity.model),
      'phase': activity.phase,
      if (activity.time != null) 'startedAt': _iso(activity.time),
      'status': activity.status,
      'fallback': activity.fallback,
    });
  }

  static String? _iso(DateTime? value) => value?.toUtc().toIso8601String();
  static String _label(String value) =>
      value.replaceAll(RegExp(r'[^\s·<>]+@[^\s·<>]+'), '账户');
  static String? _safe(String? value) => value == null ? null : _label(value);

  // Existing Android/iOS widgets keep this exact identifier across updates.
  static String windowKey(
    String gatewayId,
    ProviderQuota quota,
    QuotaWindow window,
  ) => sha256
      .convert(
        utf8.encode(
          jsonEncode([
            gatewayId,
            quota.provider,
            quota.kind,
            quota.from,
            quota.account,
            window.name,
            window.lane,
          ]),
        ),
      )
      .toString();

  static Map<String, dynamic> _windowSummaries(
    String id,
    List<ProviderQuota> quotas,
  ) {
    final result = <String, dynamic>{};
    for (final provider in quotas) {
      final supplierKey = QuotaFollowPreferences.identity(id, provider);
      for (final window in provider.windows) {
        final key = windowKey(id, provider, window);
        final group = window.textOnly || window.lane.isNotEmpty
            ? null
            : safeQuotaPool(window.pool);
        result[key] = {
          'provider': _label(provider.provider),
          'name': _label(
            provider.name == provider.account
                ? provider.provider
                : provider.name,
          ),
          'windowName': _label(window.name),
          'supplierKey': supplierKey,
          'groupName': ?group,
          'remainingPercent': window.remainingPercent,
          'display': window.unlimited ? '不限量' : _safe(window.display),
          'resetAt': _iso(window.resetAt),
          if ((provider.asOf ?? provider.readAt) != null)
            'sourceAt': _iso(provider.asOf ?? provider.readAt),
        };
      }
    }
    return result;
  }

  static Map<String, Object?>? _routeMap(Object? value) {
    if (value == null) return null;
    if (value is! Map<String, dynamic>) {
      throw const FormatException('桌面小组件路由摘要格式无效');
    }
    return Map.unmodifiable({
      'agent': _string(value['agent']),
      'provider': _string(value['provider']),
      'model': _string(value['model']),
      'phase': _string(value['phase']),
      if (value['startedAt'] != null)
        'startedAt': _iso(_date(value['startedAt'])),
      'status': _nonNegativeInt(value['status']),
      'fallback': value['fallback'] is bool ? value['fallback'] : false,
    });
  }

  static Map<String, Object?>? _quotaMap(Object? value) {
    if (value == null) return null;
    if (value is! Map<String, dynamic>) {
      throw const FormatException('桌面小组件额度摘要格式无效');
    }
    final resetAt = value['resetAt'];
    return Map.unmodifiable({
      'provider': _string(value['provider']),
      if (value['supplierKey'] case final String key
          when RegExp(r'^[0-9a-f]{64}$').hasMatch(key))
        'supplierKey': key,
      'groupName': ?safeQuotaPool(value['groupName']),
      'name': _string(value['name']),
      'windowName': _string(value['windowName']),
      'remainingPercent': value['remainingPercent'] is num
          ? (value['remainingPercent'] as num).toDouble()
          : null,
      'display': _string(value['display']),
      'resetAt': resetAt is String ? _date(resetAt)?.toIso8601String() : null,
      if (value['sourceAt'] != null) 'sourceAt': _iso(_date(value['sourceAt'])),
    });
  }

  static String? _string(Object? value) => value is String ? value : null;

  static int? _nonNegativeInt(Object? value) =>
      value is int && value >= 0 ? value : null;

  static DateTime? _date(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;
}
