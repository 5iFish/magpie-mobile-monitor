import 'dart:convert';

import '../connections/remote_client.dart';
import '../connections/remote_instance.dart';
import 'route_feed_parser.dart';

class RouteFeedConnection {
  const RouteFeedConnection({required this.statusCode, required this.messages, this.disconnect});
  final void Function()? disconnect;

  final int statusCode;
  final Stream<RouteFeedMessage> messages;
}

abstract interface class RouteFeedSource {
  Future<RouteSnapshot> readSnapshot(RemoteInstance instance);

  Future<RouteFeedConnection> openEvents(RemoteInstance instance, String after);

  Future<void> close();
}

class RemoteRouteFeed implements RouteFeedSource {
  RemoteRouteFeed(this.client);

  final RemoteClient client;

  @override
  Future<RouteSnapshot> readSnapshot(RemoteInstance instance) async {
    final response = await client.get(
      instance,
      '/v1/magpie/route-events/snapshot',
    );
    if (!response.isSuccess) {
      throw RemoteFeedException(response.statusCode, response.body);
    }
    final body = response.decodeJson();
    if (body is! Map<String, dynamic>) {
      throw const FormatException('路由快照格式无效');
    }
    return RouteSnapshot.fromJson(body);
  }

  @override
  Future<RouteFeedConnection> openEvents(
    RemoteInstance instance,
    String after,
  ) async {
    final encodedCursor = Uri.encodeQueryComponent(after);
    final response = await client.openStream(
      instance,
      '/v1/magpie/route-events?after=$encodedCursor',
    );
    if (response.statusCode != 200) {
      response.disconnect();
      return RouteFeedConnection(
        statusCode: response.statusCode,
        messages: const Stream<RouteFeedMessage>.empty(),
      );
    }
    return RouteFeedConnection(
      statusCode: response.statusCode,
      messages: const RouteFeedParser().parse(response.body),
      disconnect: response.disconnect,
    );
  }

  @override
  Future<void> close() async => client.close();
}

class RemoteFeedException implements Exception {
  const RemoteFeedException(this.statusCode, this.body);

  final int statusCode;
  final String body;

  String get message {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final error = decoded['error'];
        if (error is Map<String, dynamic> && error['message'] is String) {
          return error['message'] as String;
        }
      }
    } on FormatException {
      return body;
    }
    return body;
  }
}
