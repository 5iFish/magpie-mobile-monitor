import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

@immutable
class RemoteInstance {
  const RemoteInstance({
    required this.id,
    required this.name,
    required this.address,
    required this.secretReference,
    required this.secretVersion,
  });

  final String id;
  final String name;
  final String address;
  final String secretReference;
  final int secretVersion;

  RemoteInstance copyWith({
    String? name,
    String? address,
    String? secretReference,
    int? secretVersion,
  }) {
    return RemoteInstance(
      id: id,
      name: name ?? this.name,
      address: address ?? this.address,
      secretReference: secretReference ?? this.secretReference,
      secretVersion: secretVersion ?? this.secretVersion,
    );
  }

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'address': address,
    'secret_reference': secretReference,
    'secret_version': secretVersion,
  };

  factory RemoteInstance.fromJson(Map<String, Object?> json) {
    return RemoteInstance(
      id: json['id']! as String,
      name: json['name']! as String,
      address: json['address']! as String,
      secretReference: json['secret_reference']! as String,
      secretVersion: json['secret_version']! as int,
    );
  }

  String encode() => jsonEncode(toJson());

  factory RemoteInstance.decode(String source) {
    final value = jsonDecode(source);
    if (value is! Map<String, Object?>) {
      throw const FormatException('网关配置格式无效');
    }
    return RemoteInstance.fromJson(value);
  }
}

Uri gatewayBase(String address) {
  final input = address.trim();
  if (input.isEmpty) {
    throw const FormatException('请输入 Magpie 地址');
  }

  final hasScheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(input);
  var uri = Uri.tryParse(hasScheme ? input : 'http://$input');
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    throw const FormatException('地址必须使用 HTTP 或 HTTPS');
  }
  if (uri.host.isEmpty || uri.userInfo.isNotEmpty) {
    throw const FormatException('地址不能包含用户名或密码');
  }
  if (uri.hasQuery || uri.hasFragment) {
    throw const FormatException('地址不能包含查询参数或片段');
  }

  // A public host named without a scheme is read over TLS; a written
  // http:// is kept, so a gateway that serves plain HTTP can be reached.
  if (!hasScheme && !_localHost(uri.host)) {
    uri = Uri.parse('https://$input');
  }
  final segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.isEmpty || segments.last != 'v1') {
    segments.add('v1');
  }

  return uri.replace(pathSegments: segments, query: null, fragment: null);
}

bool _localHost(String host) {
  final ip = InternetAddress.tryParse(host);
  if (ip == null) {
    final name = host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
    return name == 'localhost' ||
        name.endsWith('.local') ||
        name.endsWith('.home.arpa');
  }
  if (ip.isLoopback || ip.isLinkLocal) return true;
  final bytes = ip.rawAddress;
  if (bytes.length == 16) return (bytes[0] & 0xfe) == 0xfc;
  return bytes[0] == 10 ||
      bytes[0] == 192 && bytes[1] == 168 ||
      bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31 ||
      bytes[0] == 100 && bytes[1] >= 64 && bytes[1] <= 127;
}
