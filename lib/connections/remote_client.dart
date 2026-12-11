import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'remote_instance.dart';
import 'secret_store.dart';

class RemoteResponse {
  const RemoteResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
  });

  final int statusCode;
  final Map<String, String> headers;
  final String body;

  bool get isSuccess => statusCode >= 200 && statusCode < 300;

  Object? decodeJson() => jsonDecode(body);
}

class RemoteStreamResponse {
  const RemoteStreamResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
    required this.disconnect,
  });

  final void Function() disconnect;
  final int statusCode;
  final Map<String, String> headers;
  final Stream<List<int>> body;
}

class RemoteClient {
  RemoteClient({
    required this._secrets,
    HttpClient? httpClient,
    this.requestTimeout = const Duration(seconds: 20),
  }) : _httpClient = httpClient ?? HttpClient();

  final SecretStore _secrets;
  final HttpClient _httpClient;
  final Duration requestTimeout;
  final Set<HttpClient> _streams = {};

  Future<RemoteResponse> get(RemoteInstance instance, String endpoint) async {
    final uri = _endpointUri(gatewayBase(instance.address), endpoint);
    final secret = instance.secretReference.isEmpty
        ? null
        : await _secrets.read(instance.secretReference);
    final request = await _httpClient.getUrl(uri).timeout(requestTimeout);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (secret != null && secret.isNotEmpty) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $secret');
    }

    final response = await request.close().timeout(requestTimeout);
    final body = await utf8.decoder
        .bind(response)
        .join()
        .timeout(requestTimeout);
    return RemoteResponse(
      statusCode: response.statusCode,
      headers: _responseHeaders(response.headers),
      body: body,
    );
  }

  Future<RemoteStreamResponse> openStream(
    RemoteInstance instance,
    String endpoint,
  ) async {
    final uri = _endpointUri(gatewayBase(instance.address), endpoint);
    final secret = instance.secretReference.isEmpty
        ? null
        : await _secrets.read(instance.secretReference);
    final transport = HttpClient();
    _streams.add(transport);
    void disconnect() { if (_streams.remove(transport)) transport.close(force: true); }
    try {
      final request = await transport.getUrl(uri).timeout(requestTimeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      if (secret != null && secret.isNotEmpty) request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $secret');
      final response = await request.close().timeout(requestTimeout);
      return RemoteStreamResponse(statusCode: response.statusCode, headers: _responseHeaders(response.headers), body: response, disconnect: disconnect);
    } catch (_) { disconnect(); rethrow; }
  }

  Future<List<ConnectionCheck>> checkConnection(RemoteInstance instance) async {
    const endpoints = [
      '/v1/magpie/route-events/snapshot',
      '/v1/magpie/usage?period=today',
      '/v1/magpie/usage/requests?cursor=now&limit=1',
      '/v1/magpie/quotas?kept=1',
    ];
    return Future.wait(
      endpoints.map((endpoint) async {
        try {
          final response = await get(instance, endpoint);
          return ConnectionCheck(
            endpoint: endpoint,
            statusCode: response.statusCode,
            message: _message(response),
          );
        } on Object {
          return ConnectionCheck(
            endpoint: endpoint,
            statusCode: null,
            message: '暂时无法连接，请检查地址和网络。',
          );
        }
      }),
    );
  }

  void close({bool force = false}) { for(final stream in _streams) { stream.close(force: true); } _streams.clear(); _httpClient.close(force: force); }

  Map<String, String> _responseHeaders(HttpHeaders source) {
    final headers = <String, String>{};
    source.forEach((name, values) {
      headers[name.toLowerCase()] = values.join(', ');
    });
    return Map.unmodifiable(headers);
  }

  Uri _endpointUri(Uri base, String endpoint) {
    final parsed = Uri.tryParse(endpoint);
    if (parsed == null ||
        parsed.hasAuthority ||
        parsed.hasScheme ||
        parsed.hasFragment) {
      throw const FormatException('网关接口地址无效');
    }

    final endpointSegments = parsed.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (endpointSegments.isNotEmpty && endpointSegments.first == 'v1') {
      endpointSegments.removeAt(0);
    }
    final pathSegments = [
      ...base.pathSegments.where((segment) => segment.isNotEmpty),
      ...endpointSegments,
    ];
    return base.replace(
      pathSegments: pathSegments,
      query: parsed.hasQuery ? parsed.query : null,
      fragment: null,
    );
  }

  String _message(RemoteResponse response) {
    if (response.isSuccess) {
      return '可读取';
    }
    if (response.statusCode == HttpStatus.unauthorized) {
      return '密钥无效或已停用，请检查连接设置。';
    }
    if (response.statusCode == HttpStatus.notFound) {
      return '远端暂不支持此监控接口。';
    }

    final detail = _errorMessage(response.body);
    if (response.statusCode == HttpStatus.forbidden) {
      final normalized = detail.toLowerCase();
      if (normalized.contains('share on the local network') ||
          normalized.contains('shared on the local network')) {
        return '请在远端 Magpie 的“设置 → 网络与共享”打开“局域网共享”。';
      }
      if (normalized.contains('held to a budget') ||
          normalized.contains('held to some models') ||
          normalized.contains('held to some accounts')) {
        return '此密钥仅允许访问部分数据，个人请求账本仍可用。';
      }
      return '远端拒绝读取（HTTP 403）。请检查共享状态和密钥权限。';
    }
    if (detail.isEmpty) {
      return '远端返回 HTTP ${response.statusCode}。';
    }
    return '远端返回 HTTP ${response.statusCode}。${_shortMessage(detail)}';
  }

  String _errorMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final error = decoded['error'];
        if (error is Map<String, dynamic> && error['message'] is String) {
          return error['message'] as String;
        }
        if (error is String) {
          return error;
        }
      }
    } on FormatException {
      return _shortMessage(body);
    }
    return _shortMessage(body);
  }

  String _shortMessage(String message) {
    final clean = message.trim();
    return clean.length <= 240 ? clean : '${clean.substring(0, 237)}…';
  }
}

@immutable
class ConnectionCheck {
  const ConnectionCheck({
    required this.endpoint,
    required this.statusCode,
    required this.message,
  });

  final String endpoint;
  final int? statusCode;
  final String message;

  bool get isAvailable =>
      statusCode != null && statusCode! >= 200 && statusCode! < 300;
}
