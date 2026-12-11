import 'dart:convert';

import 'package:flutter/foundation.dart';

@immutable
class RouteActivity {
  const RouteActivity({
    required this.id,
    required this.agent,
    required this.attempt,
    required this.phase,
    this.time,
    this.provider,
    this.model,
    this.fallback = false,
    this.status,
    this.failed = false,
    this.elapsedMilliseconds,
    this.ttftMilliseconds,
  });

  final String id;
  final DateTime? time;
  final String agent;
  final String? provider;
  final String? model;
  final int attempt;
  final bool fallback;
  final String phase;
  final int? status;
  final bool failed;
  final int? elapsedMilliseconds;
  final int? ttftMilliseconds;

  factory RouteActivity.fromJson(Map<String, dynamic> json) {
    return RouteActivity(
      id: json['id'] is String ? json['id'] as String : '',
      time: json['time'] is String
          ? DateTime.tryParse(json['time'] as String)
          : null,
      agent: json['agent'] is String ? json['agent'] as String : '',
      provider: json['provider'] is String ? json['provider'] as String : null,
      model: json['model'] is String ? json['model'] as String : null,
      attempt: _integer(json['attempt']) ?? 0,
      fallback: json['fallback'] is bool ? json['fallback'] as bool : false,
      phase: json['phase'] is String ? json['phase'] as String : 'started',
      status: _integer(json['status']),
      failed: json['failed'] is bool ? json['failed'] as bool : false,
      elapsedMilliseconds: _integer(json['ms']),
      ttftMilliseconds: _integer(json['ttft_ms']),
    );
  }
}

@immutable
class RouteSnapshot {
  const RouteSnapshot({
    required this.cursor,
    required this.active,
    required this.routes,
  });

  final String cursor;
  final int active;
  final List<RouteActivity> routes;

  factory RouteSnapshot.fromJson(Map<String, dynamic> json) {
    final routeValues = json['routes'];
    final routes = routeValues is List
        ? routeValues
              .whereType<Map<String, dynamic>>()
              .map(RouteActivity.fromJson)
              .toList(growable: false)
        : const <RouteActivity>[];
    return RouteSnapshot(
      cursor: json['cursor'] is String ? json['cursor'] as String : '',
      active: _integer(json['active']) ?? routes.length,
      routes: routes,
    );
  }
}

sealed class RouteFeedMessage {
  const RouteFeedMessage();
}

@immutable
class RouteChanged extends RouteFeedMessage {
  const RouteChanged({
    required this.cursor,
    required this.kind,
    required this.active,
    required this.route,
  });

  final String cursor;
  final String kind;
  final int active;
  final RouteActivity route;
}

@immutable
class RouteHeartbeat extends RouteFeedMessage {
  const RouteHeartbeat();
}

@immutable
class RouteReset extends RouteFeedMessage {
  const RouteReset({required this.snapshotPath});

  final String snapshotPath;
}

class RouteFeedParser {
  const RouteFeedParser();

  Stream<RouteFeedMessage> parse(Stream<List<int>> chunks) async* {
    var event = 'message';
    String? pendingId;
    String? lastEventId;
    final data = <String>[];

    RouteFeedMessage? dispatch() {
      final message = _decodeMessage(event, pendingId, lastEventId, data);
      if (pendingId != null) {
        lastEventId = pendingId;
      }
      event = 'message';
      pendingId = null;
      data.clear();
      return message;
    }

    await for (final line
        in chunks.transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.isEmpty) {
        final message = dispatch();
        if (message != null) {
          yield message;
        }
        continue;
      }
      if (line.startsWith(':')) {
        continue;
      }

      final colon = line.indexOf(':');
      final field = colon < 0 ? line : line.substring(0, colon);
      final value = colon < 0
          ? ''
          : line.substring(colon + 1).replaceFirst(RegExp(r'^ '), '');
      switch (field) {
        case 'event':
          event = value;
        case 'data':
          data.add(value);
        case 'id':
          if (!value.contains('\u0000')) {
            pendingId = value;
          }
      }
    }

    final message = dispatch();
    if (message != null) {
      yield message;
    }
  }

  RouteFeedMessage? _decodeMessage(
    String event,
    String? pendingId,
    String? lastEventId,
    List<String> data,
  ) {
    if (event == 'heartbeat') {
      return const RouteHeartbeat();
    }
    if (data.isEmpty) {
      return null;
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(data.join('\n'));
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic>) {
      return null;
    }
    if (event == 'reset') {
      final path = decoded['snapshot'];
      return RouteReset(
        snapshotPath: path is String
            ? path
            : '/v1/magpie/route-events/snapshot',
      );
    }
    if (event != 'route') {
      return null;
    }

    final route = decoded['route'];
    final cursor = decoded['cursor'] ?? pendingId ?? lastEventId;
    if (route is! Map<String, dynamic> || route['id'] is! String) {
      return null;
    }
    return RouteChanged(
      cursor: cursor is String ? cursor : '',
      kind: decoded['kind'] is String
          ? decoded['kind'] as String
          : 'route_changed',
      active: _integer(decoded['active']) ?? 0,
      route: RouteActivity.fromJson(route),
    );
  }
}

int? _integer(Object? value) => value is num ? value.toInt() : null;
