import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../usage/usage_time_zone.dart';
import 'route_feed_parser.dart';

@immutable
class ObservedRoute {
  const ObservedRoute({
    required this.current,
    required this.attempts,
    required this.startedFromSnapshot,
    this.observations = const {},
  });

  final RouteActivity current;
  final List<RouteActivity> attempts;
  final bool startedFromSnapshot;
  final Map<int, DateTime> observations;

  bool get interrupted => current.phase == 'dropped';

  bool get cancelled => current.phase == 'done' && current.status == 499;

  bool get failed => current.failed && !interrupted && !cancelled;

  factory ObservedRoute.fromSnapshot(
    RouteActivity activity, {
    DateTime? observedAt,
  }) {
    return ObservedRoute(
      current: activity,
      attempts: [if (activity.attempt > 0) activity],
      observations: {
        if (activity.attempt > 0 && observedAt != null)
          activity.attempt: observedAt,
      },
      startedFromSnapshot: true,
    );
  }
}

@immutable
class RouteMonitorState {
  const RouteMonitorState._({
    required this.activeRoutes,
    required this.recentRoutes,
    required this.activeCount,
    required this.cursor,
    required this.lastHealthyAt,
    required this.seenCursors,
  });

  factory RouteMonitorState.empty() => const RouteMonitorState._(
    activeRoutes: {},
    recentRoutes: [],
    activeCount: 0,
    cursor: '',
    lastHealthyAt: null,
    seenCursors: {},
  );

  final Map<String, ObservedRoute> activeRoutes;
  final List<ObservedRoute> recentRoutes;
  final int activeCount;
  final String cursor;
  final DateTime? lastHealthyAt;
  final Set<String> seenCursors;

  String encode() => jsonEncode({
    'schemaVersion': 1,
    'activeRoutes': activeRoutes.values.map(_observedRouteJson).toList(),
    'recentRoutes': recentRoutes.map(_observedRouteJson).toList(),
    'activeCount': activeCount,
    'cursor': cursor,
    'lastHealthyAt': lastHealthyAt?.toUtc().toIso8601String(),
    'seenCursors': seenCursors.toList(),
  });

  factory RouteMonitorState.decode(String source) {
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      rethrow;
    }
    if (decoded is! Map<String, dynamic> || decoded['schemaVersion'] != 1) {
      throw const FormatException('路由缓存格式无效');
    }
    final active = _observedRoutes(decoded['activeRoutes']);
    final recent = _observedRoutes(decoded['recentRoutes']);
    final rawSeen = decoded['seenCursors'];
    final seen = rawSeen is List
        ? rawSeen.whereType<String>().toSet()
        : <String>{};
    final rawLastHealthyAt = decoded['lastHealthyAt'];
    if (rawLastHealthyAt != null && rawLastHealthyAt is! String) {
      throw const FormatException('路由缓存健康时间格式无效');
    }
    final cursor = decoded['cursor'] is String
        ? decoded['cursor'] as String
        : '';
    if (cursor.isNotEmpty) seen.add(cursor);
    return RouteMonitorState._(
      activeRoutes: Map.unmodifiable({
        for (final route in active) route.current.id: route,
      }),
      recentRoutes: List.unmodifiable(recent.take(20)),
      activeCount: decoded['activeCount'] is int
          ? (decoded['activeCount'] as int).clamp(0, 1 << 31).toInt()
          : active.length,
      cursor: cursor,
      lastHealthyAt: parseAbsoluteInstant(rawLastHealthyAt),
      seenCursors: Set.unmodifiable(seen),
    );
  }

  RouteMonitorState applySnapshot(
    RouteSnapshot snapshot, {
    required DateTime observedAt,
  }) {
    final active = <String, ObservedRoute>{};
    for (final route in snapshot.routes) {
      if (route.id.isNotEmpty) {
        active[route.id] = ObservedRoute.fromSnapshot(
          route,
          observedAt: observedAt,
        );
      }
    }
    return RouteMonitorState._(
      activeRoutes: Map.unmodifiable(active),
      recentRoutes: recentRoutes,
      activeCount: snapshot.active,
      cursor: snapshot.cursor,
      lastHealthyAt: observedAt,
      seenCursors: snapshot.cursor.isEmpty ? const {} : {snapshot.cursor},
    );
  }

  RouteMonitorState applyMessage(
    RouteFeedMessage message, {
    required DateTime observedAt,
  }) {
    if (message is RouteHeartbeat) {
      return RouteMonitorState._(
        activeRoutes: activeRoutes,
        recentRoutes: recentRoutes,
        activeCount: activeCount,
        cursor: cursor,
        lastHealthyAt: observedAt,
        seenCursors: seenCursors,
      );
    }
    if (message is! RouteChanged) {
      return this;
    }
    if (message.cursor.isNotEmpty && seenCursors.contains(message.cursor)) {
      return this;
    }
    if (message.route.id.isEmpty) {
      return this;
    }

    final nextActive = Map<String, ObservedRoute>.of(activeRoutes);
    final previous = nextActive[message.route.id];
    final observed = _updateRoute(previous, message.route, observedAt);
    final nextRecent = List<ObservedRoute>.of(recentRoutes);
    final finished =
        message.route.phase == 'done' || message.route.phase == 'dropped';
    if (finished) {
      nextActive.remove(message.route.id);
      nextRecent.removeWhere((route) => route.current.id == message.route.id);
      nextRecent.insert(0, observed);
      if (nextRecent.length > 20) {
        nextRecent.removeRange(20, nextRecent.length);
      }
    } else {
      nextActive[message.route.id] = observed;
    }

    final nextSeen = LinkedHashSet<String>.of(seenCursors);
    if (message.cursor.isNotEmpty) {
      nextSeen.add(message.cursor);
      if (nextSeen.length > 512) {
        nextSeen.remove(nextSeen.first);
      }
    }
    return RouteMonitorState._(
      activeRoutes: Map.unmodifiable(nextActive),
      recentRoutes: List.unmodifiable(nextRecent),
      activeCount: message.active,
      cursor: message.cursor.isEmpty ? cursor : message.cursor,
      lastHealthyAt: observedAt,
      seenCursors: Set.unmodifiable(nextSeen),
    );
  }

  ObservedRoute _updateRoute(
    ObservedRoute? previous,
    RouteActivity activity,
    DateTime at,
  ) {
    final attempts = {
      for (final item in previous?.attempts ?? <RouteActivity>[])
        item.attempt: item,
    };
    final observations = Map<int, DateTime>.of(previous?.observations ?? {});
    if (activity.attempt > 0) {
      attempts[activity.attempt] = activity;
      observations.putIfAbsent(activity.attempt, () => at);
    }
    return ObservedRoute(
      current: activity,
      attempts: List.unmodifiable(attempts.values),
      startedFromSnapshot: previous?.startedFromSnapshot ?? false,
      observations: Map.unmodifiable(observations),
    );
  }
}

Map<String, Object?> _observedRouteJson(ObservedRoute route) => {
  'current': _routeActivityJson(route.current),
  'attempts': route.attempts.map(_routeActivityJson).toList(),
  'startedFromSnapshot': route.startedFromSnapshot,
  'observations': {
    for (final entry in route.observations.entries)
      entry.key.toString(): entry.value.toUtc().toIso8601String(),
  },
};

List<ObservedRoute> _observedRoutes(Object? value) {
  if (value is! List) return const [];
  final result = <ObservedRoute>[];
  for (final item in value) {
    if (item is! Map<String, dynamic> ||
        item['current'] is! Map<String, dynamic>) {
      throw const FormatException('路由缓存记录格式无效');
    }
    final current = RouteActivity.fromJson(
      item['current'] as Map<String, dynamic>,
    );
    if (current.id.isEmpty) continue;
    final rawAttempts = item['attempts'];
    final attempts = rawAttempts is List
        ? rawAttempts
              .whereType<Map<String, dynamic>>()
              .map(RouteActivity.fromJson)
              .where((activity) => activity.id == current.id)
              .toList(growable: false)
        : <RouteActivity>[];
    final rawObservations = item['observations'];
    final observations = <int, DateTime>{};
    if (rawObservations is Map<String, dynamic>) {
      for (final entry in rawObservations.entries) {
        final attempt = int.tryParse(entry.key);
        final time = entry.value is String
            ? parseAbsoluteInstant(entry.value)
            : null;
        if (attempt != null && time != null) observations[attempt] = time;
      }
    }
    result.add(
      ObservedRoute(
        current: current,
        attempts: List.unmodifiable(attempts),
        startedFromSnapshot: item['startedFromSnapshot'] is bool
            ? item['startedFromSnapshot'] as bool
            : false,
        observations: Map.unmodifiable(observations),
      ),
    );
  }
  return result;
}

Map<String, Object?> _routeActivityJson(RouteActivity route) => {
  'id': route.id,
  'time': route.time?.toUtc().toIso8601String(),
  'agent': route.agent,
  'provider': route.provider,
  'model': route.model,
  'attempt': route.attempt,
  'fallback': route.fallback,
  'phase': route.phase,
  'status': route.status,
  'failed': route.failed,
  'ms': route.elapsedMilliseconds,
  'ttft_ms': route.ttftMilliseconds,
};
