import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'usage_models.dart';

@immutable
class QuotaFollowPreferences {
  const QuotaFollowPreferences({
    this.maxItems = 2,
    this.configured = false,
    this.followedByGateway = const {},
  });

  static const storageKey = 'quota_follow_preferences';
  final int maxItems;
  final bool configured;
  final Map<String, Set<String>> followedByGateway;

  Set<String> forGateway(String gatewayId) =>
      followedByGateway[gatewayId] ?? const {};

  bool isFollowed(String gatewayId, ProviderQuota quota) =>
      forGateway(gatewayId).contains(identity(gatewayId, quota));

  QuotaFollowPreferences setMaxItems(int count) => QuotaFollowPreferences(
    maxItems: count.clamp(1, 5),
    configured: true,
    followedByGateway: followedByGateway,
  );

  QuotaFollowPreferences toggle(String gatewayId, ProviderQuota quota) {
    final next = Map<String, Set<String>>.of(followedByGateway);
    final keys = Set<String>.of(next[gatewayId] ?? const {});
    final id = identity(gatewayId, quota);
    if (!keys.add(id)) keys.remove(id);
    next[gatewayId] = keys;
    return QuotaFollowPreferences(
      maxItems: maxItems,
      configured: true,
      followedByGateway: next,
    );
  }

  QuotaFollowPreferences replaceGateway(String gatewayId, Set<String> keys) =>
      QuotaFollowPreferences(
        maxItems: maxItems,
        configured: true,
        followedByGateway: Map.unmodifiable({
          ...followedByGateway,
          gatewayId: Set<String>.unmodifiable(keys),
        }),
      );

  Map<String, Object?> widgetJson() => {
    'configured': configured,
    'maxQuotaItems': maxItems.clamp(1, 5),
    'followed': {
      for (final entry in followedByGateway.entries)
        entry.key: entry.value.toList()..sort(),
    },
  };

  Map<String, Object?> toJson() => {'version': 1, ...widgetJson()};

  String encode() => jsonEncode(toJson());

  factory QuotaFollowPreferences.decode(String source) {
    final Object? raw;
    try {
      raw = jsonDecode(source);
    } on FormatException {
      return const QuotaFollowPreferences();
    }
    if (raw is! Map<String, dynamic> || raw['version'] != 1) {
      return const QuotaFollowPreferences();
    }
    final gateways = raw['followed'] ?? raw['gateways'];
    final parsed = <String, Set<String>>{};
    if (gateways is Map<String, dynamic>) {
      for (final entry in gateways.entries) {
        if (entry.key.isEmpty || entry.value is! List) continue;
        final values = (entry.value as List)
            .whereType<String>()
            .where((value) => RegExp(r'^[a-f0-9]{64}$').hasMatch(value))
            .toSet();
        parsed[entry.key] = Set.unmodifiable(values);
      }
    }
    final max = raw['maxQuotaItems'] ?? raw['maxItems'];
    return QuotaFollowPreferences(
      maxItems: (max is num ? max.toInt() : 2).clamp(1, 5),
      configured: raw['configured'] == true,
      followedByGateway: Map.unmodifiable(parsed),
    );
  }

  /// A display-safe identity for one gateway subscription/account, never its key.
  static String identity(String gatewayId, ProviderQuota quota) {
    final canonical = jsonEncode([
      gatewayId.trim(),
      quota.provider.trim(),
      quota.kind.trim(),
      quota.from.trim(),
      quota.account.trim(),
    ]);
    return sha256.convert(utf8.encode(canonical)).toString();
  }
}
