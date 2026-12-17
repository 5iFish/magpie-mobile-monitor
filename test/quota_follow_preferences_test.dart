import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/connections/remote_instance.dart';
import 'package:magpie_monitor/usage/quota_follow_preferences.dart';
import 'package:magpie_monitor/usage/usage_models.dart';

void main() {
  const gateway = RemoteInstance(
    id: 'gateway-one',
    name: 'Home',
    address: 'https://example.invalid',
    secretReference: 'secret-ref',
    secretVersion: 1,
  );

  test(
    'uses a display-safe account digest and ignores mutable display name',
    () {
      final first = _quota(name: 'Old name', user: 'seat-one@local.invalid');
      final renamed = _quota(name: 'New name', user: 'seat-one@local.invalid');
      final otherSeat = _quota(
        name: 'New name',
        user: 'seat-two@local.invalid',
      );
      final id = QuotaFollowPreferences.identity(gateway.id, first);

      expect(id, matches(RegExp(r'^[a-f0-9]{64}$')));
      expect(QuotaFollowPreferences.identity(gateway.id, renamed), id);
      expect(QuotaFollowPreferences.identity(gateway.id, otherSeat), isNot(id));
      expect(id, isNot(contains('seat-one')));
      expect(id, isNot(contains(gateway.secretReference)));
    },
  );

  test('uses the gateway pin when two accounts share one visible email', () {
    final first = _quota(
      name: 'Shared seat',
      user: 'shared@example.invalid',
      pin: 'codex/account-a',
    );
    final second = _quota(
      name: 'Shared seat',
      user: 'shared@example.invalid',
      pin: 'codex/account-b',
    );

    final firstId = QuotaFollowPreferences.identity(gateway.id, first);
    final secondId = QuotaFollowPreferences.identity(gateway.id, second);

    expect(firstId, isNot(secondId));
    expect(firstId, isNot(contains('account-a')));
    expect(secondId, isNot(contains('shared@example.invalid')));
  });

  test('retains an old follow when a later response supplies its pin', () {
    final old = _quota(user: 'seat@example.invalid');
    final current = _quota(
      user: 'seat@example.invalid',
      pin: 'codex/account-a',
    );
    final preferences = const QuotaFollowPreferences().toggle(gateway.id, old);

    expect(preferences.isFollowed(gateway.id, current), isTrue);
  });

  test(
    'watch state is isolated by gateway and round trips with a clamped cap',
    () {
      final a = _quota(user: 'seat-a@local.invalid');
      final b = _quota(user: 'seat-b@local.invalid');
      final preferences = const QuotaFollowPreferences()
          .toggle(gateway.id, a)
          .toggle('gateway-two', b)
          .setMaxItems(9);

      final encoded = preferences.encode();
      final restored = QuotaFollowPreferences.decode(encoded);

      expect(restored.configured, isTrue);
      expect(restored.maxItems, 5);
      expect(restored.isFollowed(gateway.id, a), isTrue);
      expect(restored.isFollowed(gateway.id, b), isFalse);
      expect(restored.isFollowed('gateway-two', b), isTrue);
      expect(encoded, isNot(contains('seat-a')));
      expect(encoded, isNot(contains(gateway.address)));
      expect(encoded, isNot(contains(gateway.secretReference)));
    },
  );

  test('unconfigured and corrupt settings keep safe defaults', () {
    const empty = QuotaFollowPreferences();
    expect(empty.configured, isFalse);
    expect(empty.maxItems, 2);
    expect(QuotaFollowPreferences.decode('{broken').configured, isFalse);
    expect(
      QuotaFollowPreferences.decode(jsonEncode({'version': 8})).maxItems,
      2,
    );
    expect(empty.setMaxItems(0).maxItems, 1);
  });
}

ProviderQuota _quota({
  String name = 'Subscription',
  required String user,
  String pin = '',
}) =>
    ProviderQuota.fromJson({
      'provider': 'agy-cpa',
      'name': name,
      'user': user,
      'pin': pin,
      'from': 'subscription',
      'kind': 'subscription',
      'windows': const [],
    });
