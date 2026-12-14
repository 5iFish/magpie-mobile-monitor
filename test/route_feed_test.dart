import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/routes/route_feed_parser.dart';

void main() {
  test('parses split UTF-8 route, heartbeat, reset, and dropped events', () async {
    const source =
        'id: boot:1\r\nevent: route\r\ndata: {"cursor":"boot:1","kind":"first_content","active":1,"route":{"id":"r1","time":"2026-12-10T10:00:00Z","agent":"Claude 中文","provider":"anthropic","model":"sonnet","attempt":1,"fallback":false,"phase":"responding","ttft_ms":640}}\r\n\r\n'
        'event: heartbeat\r\ndata: {}\r\n\r\n'
        'event: reset\r\ndata: {"error":"snapshot_required","snapshot":"/v1/magpie/route-events/snapshot"}\r\n\r\n'
        'id: boot:2\r\nevent: route\r\ndata: {"cursor":"boot:2","kind":"request_dropped","active":0,"route":{"id":"r1","agent":"Claude 中文","attempt":1,"phase":"dropped"}}\r\n\r\n';
    final bytes = utf8.encode(source);
    final chunks = Stream<List<int>>.fromIterable(
      bytes.map((value) => [value]),
    );

    final messages = await const RouteFeedParser().parse(chunks).toList();

    expect(messages, hasLength(4));
    final route = messages[0] as RouteChanged;
    expect(route.cursor, 'boot:1');
    expect(route.kind, 'first_content');
    expect(route.active, 1);
    expect(route.route.agent, 'Claude 中文');
    expect(route.route.provider, 'anthropic');
    expect(route.route.ttftMilliseconds, 640);
    expect(messages[1], isA<RouteHeartbeat>());
    final reset = messages[2] as RouteReset;
    expect(reset.snapshotPath, '/v1/magpie/route-events/snapshot');
    final dropped = messages[3] as RouteChanged;
    expect(dropped.route.phase, 'dropped');
    expect(dropped.route.status, isNull);
  });

  test('preserves two attempts from the same provider and repeated cursors', () async {
    const source =
        'id: boot:7\nevent: route\ndata: {"cursor":"boot:7","kind":"attempt_started","active":1,"route":{"id":"r2","agent":"Codex","provider":"openai","attempt":1,"phase":"attempt","status":429,"failed":true,"fallback":true}}\n\n'
        'id: boot:8\nevent: route\ndata: {"cursor":"boot:8","kind":"attempt_started","active":1,"route":{"id":"r2","agent":"Codex","provider":"openai","attempt":2,"phase":"responding","ttft_ms":300}}\n\n'
        'id: boot:8\nevent: route\ndata: {"cursor":"boot:8","kind":"attempt_started","active":1,"route":{"id":"r2","agent":"Codex","provider":"openai","attempt":2,"phase":"responding","ttft_ms":300}}\n\n';
    final messages = await const RouteFeedParser()
        .parse(Stream<List<int>>.value(utf8.encode(source)))
        .toList();

    expect(messages, hasLength(3));
    final firstAttempt = messages[0] as RouteChanged;
    final secondAttempt = messages[1] as RouteChanged;
    expect(firstAttempt.route.attempt, 1);
    expect(firstAttempt.route.provider, 'openai');
    expect(firstAttempt.route.status, 429);
    expect(secondAttempt.route.attempt, 2);
    expect(secondAttempt.route.provider, 'openai');
    expect(secondAttempt.route.ttftMilliseconds, 300);
    expect((messages[2] as RouteChanged).cursor, 'boot:8');
  });

  test('only parses route timestamps with an explicit zone', () {
    final absolute = RouteActivity.fromJson({
      'id': 'r-time',
      'time': '2026-12-13T16:00:00+08:00',
      'attempt': 1,
      'phase': 'done',
    });
    final unzoned = RouteActivity.fromJson({
      'id': 'r-ambiguous',
      'time': '2026-12-13T16:00:00',
      'attempt': 1,
      'phase': 'done',
    });

    expect(absolute.time, DateTime.utc(2026, 12, 13, 8));
    expect(unzoned.time, isNull);
  });

  test('decodes a snapshot that starts after a request has already begun', () {
    final snapshot = RouteSnapshot.fromJson({
      'cursor': 'boot:12',
      'active': 1,
      'routes': [
        {
          'id': 'r3',
          'agent': 'Claude Code',
          'attempt': 2,
          'phase': 'responding',
          'ttft_ms': 510,
        },
      ],
    });

    expect(snapshot.cursor, 'boot:12');
    expect(snapshot.active, 1);
    expect(snapshot.routes.single.attempt, 2);
    expect(snapshot.routes.single.provider, isNull);
  });
}
