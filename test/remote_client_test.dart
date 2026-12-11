import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/connections/secret_store.dart';
import 'package:magpie_monitor/connections/remote_client.dart';
import 'package:magpie_monitor/connections/remote_instance.dart';
import 'package:magpie_monitor/routes/route_feed_parser.dart';

void main() {
  group('gatewayBase', () {
    test('a written scheme is kept; without one only local hosts use HTTP', () {
      expect(gatewayBase('monitor.example.org:8317').scheme, 'https');
      expect(gatewayBase('http://8.8.8.8:8317').scheme, 'http');
      expect(gatewayBase('http://monitor.example.org').scheme, 'http');
      expect(gatewayBase('http://magpie:8317').scheme, 'http');
      expect(gatewayBase('magpie:8317').scheme, 'https');
      expect(gatewayBase('192.168.1.2:8317').scheme, 'http');
      expect(gatewayBase('[fd00::2]:8317').scheme, 'http');
    });
    final cases = <(String, String)>[
      ('localhost:8317', 'http://localhost:8317/v1'),
      ('http://localhost:8317/', 'http://localhost:8317/v1'),
      ('http://8.8.8.8:8317', 'http://8.8.8.8:8317/v1'),
      ('https://magpie.example/proxy', 'https://magpie.example/proxy/v1'),
      ('https://magpie.example/proxy/v1/', 'https://magpie.example/proxy/v1'),
      ('[::1]:8317', 'http://[::1]:8317/v1'),
    ];

    for (final (address, expected) in cases) {
      test('normalizes $address', () {
        expect(gatewayBase(address).toString(), expected);
      });
    }

    test('rejects unsupported schemes and embedded credentials', () {
      expect(() => gatewayBase('ftp://magpie.example'), throwsFormatException);
      expect(
        () => gatewayBase('https://operator@magpie.example'),
        throwsFormatException,
      );
      expect(
        () => gatewayBase('https://magpie.example/?token=local-test'),
        throwsFormatException,
      );
    });
  });

  test('stores only the secret reference in the instance record', () {
    const instance = RemoteInstance(
      id: 'instance-a',
      name: 'Home',
      address: 'http://localhost:8317',
      secretReference: 'instance-a-key',
      secretVersion: 3,
    );

    final stored = instance.encode();

    expect(stored, contains('instance-a-key'));
    expect(stored, isNot(contains('local-test-a')));
  });

  test(
    'keeps a proxy prefix and sends a bearer key without duplicating v1',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final received = Completer<HttpRequest>();
      server.listen((request) async {
        received.complete(request);
        request.response
          ..statusCode = HttpStatus.ok
          ..write('{"period":"today"}');
        await request.response.close();
      });

      final secrets = _MemorySecretStore({'instance-a-key': 'local-test-a'});
      final client = RemoteClient(secrets: secrets);
      addTearDown(client.close);
      final instance = RemoteInstance(
        id: 'instance-a',
        name: 'Home',
        address: 'http://127.0.0.1:${server.port}/magpie/proxy/v1/',
        secretReference: 'instance-a-key',
        secretVersion: 1,
      );

      final response = await client.get(
        instance,
        '/v1/magpie/usage?period=today',
      );
      final request = await received.future;

      expect(response.statusCode, HttpStatus.ok);
      expect(request.uri.path, '/magpie/proxy/v1/magpie/usage');
      expect(request.uri.queryParameters['period'], 'today');
      expect(
        request.headers.value(HttpHeaders.authorizationHeader),
        'Bearer local-test-a',
      );
    },
  );

  test('does not forward a bearer key through a redirect', () async {
    final destination = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => destination.close(force: true));
    final reachedDestination = Completer<void>();
    destination.listen((request) async {
      expect(request.headers.value(HttpHeaders.authorizationHeader), isNull);
      reachedDestination.complete();
      await request.response.close();
    });

    final source = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => source.close(force: true));
    source.listen((request) async {
      request.response
        ..statusCode = HttpStatus.movedTemporarily
        ..headers.set(
          HttpHeaders.locationHeader,
          'http://127.0.0.1:${destination.port}/capture',
        );
      await request.response.close();
    });

    final client = RemoteClient(
      secrets: _MemorySecretStore({'key': 'local-test-key'}),
    );
    addTearDown(client.close);
    final response = await client.get(
      RemoteInstance(
        id: 'instance-a',
        name: 'Home',
        address: 'http://127.0.0.1:${source.port}',
        secretReference: 'key',
        secretVersion: 1,
      ),
      '/v1/magpie/usage',
    );

    expect(response.statusCode, HttpStatus.movedTemporarily);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(reachedDestination.isCompleted, isFalse);
  });

  test(
    'reports each read permission separately during connection setup',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        if (request.uri.path.endsWith('route-events/snapshot')) {
          request.response
            ..statusCode = HttpStatus.forbidden
            ..write(
              '{"error":{"message":"share on the local network is off"}}',
            );
        } else if (request.uri.path.endsWith('/quotas')) {
          request.response
            ..statusCode = HttpStatus.forbidden
            ..write(
              '{"error":{"message":"this gateway key is held to a budget"}}',
            );
        } else {
          request.response
            ..statusCode = HttpStatus.ok
            ..write('{}');
        }
        await request.response.close();
      });

      final client = RemoteClient(secrets: _MemorySecretStore({}));
      addTearDown(client.close);
      final checks = await client.checkConnection(
        RemoteInstance(
          id: 'instance-a',
          name: 'Home',
          address: 'http://127.0.0.1:${server.port}',
          secretReference: '',
          secretVersion: 1,
        ),
      );
      final routes = checks.firstWhere(
        (check) => check.endpoint.contains('route-events'),
      );
      final quotas = checks.firstWhere(
        (check) => check.endpoint.contains('quotas'),
      );

      expect(checks, hasLength(4));
      expect(routes.message, contains('设置'));
      expect(quotas.message, contains('仅允许访问部分数据'));
      expect(checks.where((check) => check.isAvailable), hasLength(2));
    },
  );
  test(
    'opens an SSE stream with the latest cursor and returns events as a stream',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        expect(request.uri.queryParameters['after'], 'boot:20');
        expect(
          request.headers.value(HttpHeaders.acceptHeader),
          'text/event-stream',
        );
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType('text', 'event-stream')
          ..write('event: heartbeat\ndata: {}\n\n');
        await request.response.close();
      });

      final client = RemoteClient(secrets: _MemorySecretStore({}));
      addTearDown(client.close);
      final response = await client.openStream(
        RemoteInstance(
          id: 'instance-a',
          name: 'Home',
          address: 'http://127.0.0.1:${server.port}',
          secretReference: '',
          secretVersion: 1,
        ),
        '/v1/magpie/route-events?after=boot%3A20',
      );

      expect(response.statusCode, HttpStatus.ok);
      expect(await const RouteFeedParser().parse(response.body).toList(), [
        isA<RouteHeartbeat>(),
      ]);
    },
  );
}

class _MemorySecretStore implements SecretStore {
  _MemorySecretStore(this.values);

  final Map<String, String> values;

  @override
  Future<String?> read(String reference) async => values[reference];
}
