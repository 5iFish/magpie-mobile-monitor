import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/connections/secret_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('routes secret operations through the secure platform channel', () async {
    const channel = MethodChannel('magpie.mobile/secure-storage');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'read' ? 'local-test-key' : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final store = PlatformSecretStore(channel: channel);
    await store.write('gateway:one:1', 'local-test-key');
    final value = await store.read('gateway:one:1');
    await store.delete('gateway:one:1');

    expect(value, 'local-test-key');
    expect(calls.map((call) => call.method), ['write', 'read', 'delete']);
    expect(calls.first.arguments, {
      'reference': 'gateway:one:1',
      'value': 'local-test-key',
    });
  });
}
