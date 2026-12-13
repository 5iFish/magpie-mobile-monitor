import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../connections/instance_repository.dart';
import '../connections/remote_client.dart';
import '../connections/remote_instance.dart';
import '../connections/secret_store.dart';
import '../routes/route_feed.dart';
import '../routes/route_monitor_state.dart';
import '../storage/mobile_database.dart';
import '../usage/usage_models.dart';
import '../usage/quota_follow_preferences.dart';
import '../usage/usage_repository.dart';
import 'widget_snapshot.dart';

const widgetChannel = MethodChannel('magpie.mobile/widgets');

@immutable
class WidgetBinding {
  const WidgetBinding({
    required this.widgetId,
    required this.gatewayId,
    required this.template,
    this.period = 'today',
    this.window,
    this.widthDp,
    this.heightDp,
    this.sizeTier,
    this.backgroundColor,
    this.backgroundAlpha = 1,
  });
  final int widgetId;
  final String gatewayId;
  final String template;
  final String period;
  final String? window;
  final int? widthDp;
  final int? heightDp;
  final String? sizeTier;
  final String? backgroundColor;
  final double backgroundAlpha;

  String get effectiveSizeTier {
    if (sizeTier == 'small' || sizeTier == 'medium' || sizeTier == 'large') {
      return sizeTier!;
    }
    final h = heightDp ?? 140;
    final w = widthDp ?? 320;
    if (h >= 220) return 'large';
    if (w >= 220) return 'medium';
    return 'small';
  }

  int get effectiveWidthDp =>
      widthDp ?? (effectiveSizeTier == 'small' ? 150 : 320);

  int get effectiveHeightDp =>
      heightDp ?? (effectiveSizeTier == 'large' ? 300 : 140);

  String get sizeLabel => switch (effectiveSizeTier) {
    'small' => '小 · 2×2',
    'large' => '大 · 4×4',
    _ => '中 · 2×4',
  };

  Map<String, Object?> toMap() => {
    'widgetId': widgetId,
    'id': gatewayId,
    'template': template,
    'period': period,
    'window': ?window,
    'backgroundColor': ?backgroundColor,
    'backgroundAlpha': backgroundAlpha.isFinite
        ? backgroundAlpha.clamp(0.35, 1.0)
        : 1.0,
  };

  factory WidgetBinding.fromMap(Map<dynamic, dynamic> row) => WidgetBinding(
    widgetId: row['widgetId'] as int,
    gatewayId: row['id'] as String? ?? '',
    template: row['template'] as String? ?? 'routes',
    period: row['period'] as String? ?? 'today',
    window: row['window'] as String?,
    widthDp: row['widthDp'] as int?,
    heightDp: row['heightDp'] as int?,
    sizeTier: row['sizeTier'] as String?,
    backgroundColor: row['backgroundColor'] is String &&
            RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(row['backgroundColor'] as String)
        ? (row['backgroundColor'] as String).toUpperCase()
        : null,
    backgroundAlpha: row['backgroundAlpha'] is num &&
            (row['backgroundAlpha'] as num).toDouble().isFinite
        ? (row['backgroundAlpha'] as num).toDouble().clamp(0.35, 1.0).toDouble()
        : 1.0,
  );
}

@immutable
class LiveSyncStatus {
  const LiveSyncStatus({
    required this.enabled,
    required this.running,
    required this.ignoringBatteryOptimizations,
  });

  static const disabled = LiveSyncStatus(
    enabled: false,
    running: false,
    ignoringBatteryOptimizations: false,
  );

  final bool enabled;
  final bool running;
  final bool ignoringBatteryOptimizations;
}

class WidgetBridge {
  String? _catalog;
  String? _preferences;

  Future<List<WidgetBinding>> widgetBindings() async {
    final rows =
        await widgetChannel.invokeListMethod<dynamic>('bindings') ?? const [];
    return rows
        .whereType<Map<dynamic, dynamic>>()
        .map(WidgetBinding.fromMap)
        .toList();
  }

  Future<void> saveWidgetBinding(WidgetBinding binding) =>
      widgetChannel.invokeMethod<void>('saveBinding', binding.toMap());

  Future<Uint8List?> previewWidgetBinding(
    WidgetBinding binding, {
    required int widthDp,
    int? heightDp,
  }) => widgetChannel.invokeMethod<Uint8List>('previewBinding', {
    ...binding.toMap(),
    'widthDp': widthDp,
    'heightDp': ?heightDp,
  });

  Future<LiveSyncStatus> liveSyncStatus() async {
    try {
      final raw = await widgetChannel.invokeMapMethod<dynamic, dynamic>(
        'liveSyncState',
      );
      if (raw == null) return LiveSyncStatus.disabled;
      return LiveSyncStatus(
        enabled: raw['enabled'] == true,
        running: raw['running'] == true,
        ignoringBatteryOptimizations:
            raw['ignoringBatteryOptimizations'] == true,
      );
    } on MissingPluginException {
      return LiveSyncStatus.disabled;
    } on PlatformException {
      return LiveSyncStatus.disabled;
    }
  }

  Future<bool> setLiveSync(bool enabled) async {
    try {
      return await widgetChannel.invokeMethod<bool>('setLiveSync', enabled) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> openBatterySettings() async {
    try {
      await widgetChannel.invokeMethod<void>('openBatterySettings');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  Future<void> triggerWidgetRefresh() async {
    try {
      await widgetChannel.invokeMethod<void>('triggerRefresh');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  Future<void> setAppForeground(bool foreground) async {
    try {
      await widgetChannel.invokeMethod<void>('setAppForeground', foreground);
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  Future<void> publishPreferences(QuotaFollowPreferences preferences) async {
    final next = jsonEncode(preferences.widgetJson());
    if (_preferences == next) return;
    try {
      await widgetChannel.invokeMethod<void>('widgetPreferences', next);
      _preferences = next;
    } on MissingPluginException {
      // WidgetKit uses the app-group snapshot rather than Android widget bindings.
      _preferences = next;
    }
  }

  Future<void> publishCatalog(
    List<RemoteInstance> gateways, {
    String? selectedId,
  }) async {
    final entries = {
      for (final g in gateways)
        g.id: {
          'name': g.name.replaceAll(RegExp(r'[^\s·<>]+@[^\s·<>]+'), '账户'),
          'version': g.secretVersion,
          'selected': g.id == selectedId,
        },
    };
    final encoded = jsonEncode(entries);
    if (_catalog == encoded) return;
    _catalog = encoded;
    try {
      await widgetChannel.invokeMethod<void>('catalog', encoded);
    } on MissingPluginException {
      return;
    } on PlatformException {
      _catalog = null;
    }
  }

  static Future<void> clear(String id) =>
      widgetChannel.invokeMethod<void>('clear', id);

  // Both foreground and scheduled reads may finish while the other is publishing.
  static Future<void> publish(
    RemoteInstance gateway,
    WidgetSnapshot Function(WidgetSnapshot?) build,
  ) async {
    final args = {'id': gateway.id, 'version': gateway.secretVersion};
    for (var attempt = 0; attempt < 5; attempt++) {
      final raw = await widgetChannel.invokeMethod<String>(
        'readSnapshot',
        args,
      );
      WidgetSnapshot? previous;
      if (raw != null) {
        try {
          previous = WidgetSnapshot.decode(raw);
        } on FormatException {
          /* replace damaged snapshot */
        }
      }
      final next = build(previous).encode();
      if (raw == next) return;
      final saved = await widgetChannel.invokeMethod<String>('writeSnapshot', {
        ...args,
        'previous': raw,
        'snapshot': next,
      });
      if (saved != 'conflict') return;
    }
  }
}

Future<void> refreshBoundWidgets() async {
  final ids = await widgetChannel.invokeListMethod<String>('boundIds') ?? [];
  if (ids.isEmpty) return;
  final db = await MobileDatabase.open();
  final secrets = PlatformSecretStore();
  final client = RemoteClient(
    secrets: secrets,
    requestTimeout: const Duration(seconds: 7),
  );
  try {
    final gateways = await SqliteInstanceRepository(
      database: db,
      secrets: secrets,
    ).all();
    final usage = RemoteUsageSource(client);
    final feed = RemoteRouteFeed(client);
    await Future.wait(
      gateways.where((g) => ids.contains(g.id)).map((g) async {
        var state = RouteMonitorState.empty();
        DateTime? routeAt, quotaAt;
        var quotas = <ProviderQuota>[];
        final readings = <(UsageSummary, DateTime)>[];
        Future<void> readRoute() async {
          final snapshot = await feed.readSnapshot(g);
          routeAt = DateTime.now();
          state = state.applySnapshot(snapshot, observedAt: routeAt!);
        }

        Future<void> readQuotas() async {
          quotas = await usage.readQuotas(g);
          quotaAt = DateTime.now();
        }

        Future<void> readPeriod(UsagePeriod period) async {
          final summary = await usage.readSummary(g, period);
          readings.add((summary, DateTime.now()));
        }

        await Future.wait(
          [
            readRoute(),
            readQuotas(),
            for (final period in UsagePeriod.values) readPeriod(period),
          ].map((f) => f.catchError((Object _) {})),
        );
        if (routeAt == null && quotaAt == null && readings.isEmpty) return;
        await WidgetBridge.publish(g, (old) {
          WidgetSnapshot merge(
            WidgetSnapshot? prev,
            UsageSummary? s,
            DateTime? at,
          ) => WidgetSnapshot.fromState(
            instance: g,
            routeState: state,
            summary: s,
            quotas: quotas,
            routeObservedAt: routeAt,
            usageObservedAt: at,
            quotaObservedAt: quotaAt,
            previous: prev,
          );
          var next = merge(old, null, null);
          for (final (summary, at) in readings) {
            next = merge(next, summary, at);
          }
          return next;
        });
      }),
    );
  } finally {
    client.close(force: true);
    // sqflite may share the database with the foreground engine.
  }
}

Future<void> runWidgetRefresh() async {
  WidgetsFlutterBinding.ensureInitialized();
  var success = false;
  try {
    await refreshBoundWidgets();
    success = true;
  } finally {
    await widgetChannel.invokeMethod<void>('backgroundFinished', success);
  }
}
