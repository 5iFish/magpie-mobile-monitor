import 'package:flutter/services.dart';

abstract interface class SecretStore {
  Future<String?> read(String reference);
}

abstract interface class MutableSecretStore implements SecretStore {
  Future<void> write(String reference, String value);

  Future<void> delete(String reference);
}

class PlatformSecretStore implements MutableSecretStore {
  PlatformSecretStore({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('magpie.mobile/secure-storage');

  final MethodChannel _channel;

  @override
  Future<String?> read(String reference) {
    return _channel.invokeMethod<String>('read', {'reference': reference});
  }

  @override
  Future<void> write(String reference, String value) {
    return _channel.invokeMethod<void>('write', {
      'reference': reference,
      'value': value,
    });
  }

  @override
  Future<void> delete(String reference) {
    return _channel.invokeMethod<void>('delete', {'reference': reference});
  }
}
