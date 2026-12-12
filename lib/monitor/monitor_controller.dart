import 'dart:async';

import 'package:flutter/foundation.dart';

import '../connections/instance_repository.dart';
import '../connections/remote_client.dart';
import '../connections/remote_instance.dart';
import '../routes/route_monitor_controller.dart';
import '../usage/usage_models.dart';
import '../usage/usage_repository.dart';

class MonitorController extends ChangeNotifier {
  MonitorController({
    required SqliteInstanceRepository instances,
    required this._usage,
    required this._routes,
    required this._remoteClient,
  }) : _instancesRepository = instances {
    _routes.onRequestFinished = (instance, routeId) {
      unawaited(_settleRequest(instance, routeId));
    };
    _routes.addListener(_notify);
    _usage.addListener(_notify);
  }

  final SqliteInstanceRepository _instancesRepository;
  final UsageRepository _usage;
  final RouteMonitorController _routes;
  final RemoteClient _remoteClient;
  List<RemoteInstance> _instances = const [];
  RemoteInstance? _selectedInstance;
  final _summaries = <UsagePeriod, UsageSummary>{};
  List<UsageLedgerRow> _rows = const [];
  List<UsageLedgerRow> get rows => _rows;
  UsageSummary? summaryFor(UsagePeriod period) => _summaries[period];
  Timer? _calibration;
  bool _foreground = true;
  final _settling = <String>{};
  bool get settling => _settling.isNotEmpty;

  List<ProviderQuota> _quotas = const [];
  List<ConnectionCheck> _connectionChecks = const [];
  bool _initialized = false;
  bool _loading = false;
  bool _checkingConnection = false;
  bool _disposed = false;

  bool get checkingConnection => _checkingConnection;

  List<RemoteInstance> get instances => _instances;
  RemoteInstance? get selectedInstance => _selectedInstance;
  UsageSummary? get summary => _summaries[UsagePeriod.today];
  List<ProviderQuota> get quotas => _quotas;
  List<ConnectionCheck> get connectionChecks => _connectionChecks;

  // Read the requested gateway without switching the dashboard or its live stream.
  Future<List<ProviderQuota>> quotasForSettings(RemoteInstance gateway) async {
    if (_isSelected(gateway) && _quotas.isNotEmpty) return _quotas;
    final cached = _usage.quotasFor(gateway.id);
    if (cached.isNotEmpty) return cached;
    return RemoteUsageSource(_remoteClient).readQuotas(gateway);
  }

  RouteMonitorController get routes => _routes;
  UsageRepository get usage => _usage;
  bool get isSynchronizing => _loading || _routes.isSynchronizing;
  bool get isStale => _routes.isStale;

  DateTime? get lastUpdatedAt {
    final values = [
      _routes.lastSuccessfulReadAt,
      _usage.observedAtFor(_selectedInstance?.id ?? '', 'summary:today'),
      _usage.quotaObservedAt(_selectedInstance?.id ?? ''),
    ].whereType<DateTime>().toList();
    if (values.isEmpty) return null;
    return values.reduce((left, right) => left.isAfter(right) ? left : right);
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    _instances = await _instancesRepository.all();
    final selectedId = await _instancesRepository.selectedId();
    _selectedInstance =
        _instances.where((instance) => instance.id == selectedId).firstOrNull ??
        (_instances.isEmpty ? null : _instances.first);
    final selected = _selectedInstance;
    _routes.select(selected);
    _notify();
    if (selected != null) unawaited(_refreshSelected(selected));
  }

  Future<RemoteInstance> addGateway({
    required String name,
    required String address,
    required String secret,
  }) async {
    final instance = await _instancesRepository.add(
      name: name,
      address: address,
      secret: secret,
    );
    await _reloadInstances();
    await selectGateway(instance.id);
    await testConnection(instance);
    return instance;
  }

  Future<RemoteInstance> updateGateway(
    String id, {
    required String name,
    required String address,
    String? secret,
  }) async {
    final instance = await _instancesRepository.update(
      id,
      name: name,
      address: address,
      secret: secret,
    );
    await _reloadInstances();
    if (_selectedInstance?.id == instance.id) {
      await selectGateway(instance.id);
    }
    await testConnection(instance);
    return instance;
  }

  Future<void> removeGateway(String id) async {
    await _instancesRepository.remove(id);
    await _reloadInstances();
    final selectedId = await _instancesRepository.selectedId();
    final next =
        _instances.where((instance) => instance.id == selectedId).firstOrNull ??
        (_instances.isEmpty ? null : _instances.first);
    await _setSelected(next, persist: false);
    if (next != null) unawaited(_refreshSelected(next));
  }

  Future<void> selectGateway(String id) async {
    final instance = _instances
        .where((candidate) => candidate.id == id)
        .firstOrNull;
    if (instance == null) throw StateError('找不到要切换的网关');
    await _instancesRepository.select(id);
    await _setSelected(instance, persist: false);
    unawaited(_refreshSelected(instance));
  }

  Future<List<ConnectionCheck>> testConnection(RemoteInstance instance) async {
    if (_selectedInstance?.id == instance.id) {
      _connectionChecks = const [];
      _checkingConnection = true;
      _notify();
    }
    try {
      final checks = await _remoteClient.checkConnection(instance);
      if (_selectedInstance?.id == instance.id &&
          _selectedInstance?.secretVersion == instance.secretVersion) {
        _connectionChecks = checks;
      }
      return checks;
    } finally {
      if (_selectedInstance?.id == instance.id) {
        _checkingConnection = false;
        _notify();
      }
    }
  }

  Future<void> refreshSelected() async {
    final selected = _selectedInstance;
    if (selected == null) return;
    await _refreshSelected(selected, refreshLedger: true);
  }

  Future<void> refreshSummary(UsagePeriod period) async {
    final selected = _selectedInstance;
    if (selected == null) return;
    try {
      final summary = await _usage.refreshSummary(selected, period);
      if (summary != null && _isSelected(selected)) {
        _summaries[period] = summary;
        _notify();
      }
    } catch (error) {
      if (_isSelected(selected)) {
        _notify();
      }
      return;
    }
  }

  Future<void> refreshQuotas() async {
    final selected = _selectedInstance;
    if (selected == null) return;
    try {
      final quotas = await _usage.refreshQuotas(selected);
      if (_isSelected(selected)) {
        _quotas = quotas;
        _notify();
      }
    } catch (error) {
      if (_isSelected(selected)) {
        _notify();
      }
      return;
    }
  }

  void setForeground(bool foreground) {
    _foreground = foreground;
    _calibration?.cancel();
    if (foreground) {
      _calibration = Timer.periodic(
        const Duration(minutes: 1),
        (_) => unawaited(refreshSelected()),
      );
    }
    _routes.setForeground(foreground);
    if (foreground) unawaited(_refreshSelected(_selectedInstance));
  }

  Future<void> _refreshSelected(
    RemoteInstance? instance, {
    bool refreshLedger = true,
  }) async {
    if (instance == null || !_isSelected(instance)) return;
    _loading = true;
    _notify();
    UsageSummary? cachedSummary;
    UsageSummary? cachedSevenDaySummary;
    var cachedRows = const <UsageLedgerRow>[];
    var cachedQuotas = const <ProviderQuota>[];
    try {
      cachedSummary = await _usage.summary(instance.id, UsagePeriod.today);
      if (!_isSelected(instance)) return;
      cachedSevenDaySummary = await _usage.summary(
        instance.id,
        UsagePeriod.sevenDays,
      );
      if (!_isSelected(instance)) return;
      cachedRows = await _usage.rows(instance.id);
      if (!_isSelected(instance)) return;
      cachedQuotas = await _usage.restoreQuotas(instance);
      if (!_isSelected(instance)) return;
    } catch (_) {
      if (!_isSelected(instance)) return;
    }
    _rows = cachedRows;
    _quotas = cachedQuotas;
    if (_isSelected(instance) && cachedSummary != null) {
      _summaries[UsagePeriod.today] = cachedSummary;
    }
    if (_isSelected(instance) && cachedSevenDaySummary != null) {
      _summaries[UsagePeriod.sevenDays] = cachedSevenDaySummary;
    }
    _notify();
    final reads = <Future<void>>[
      refreshSummary(UsagePeriod.today),
      refreshSummary(UsagePeriod.sevenDays),
      refreshQuotas(),
    ];
    if (refreshLedger) reads.add(_syncLedger(instance));
    await Future.wait(reads.map((read) => read.catchError((Object _) {})));
    if (_isSelected(instance)) {
      _loading = false;
      _notify();
    }
  }

  Future<void> _settleRequest(RemoteInstance instance, String routeId) async {
    final key = '${instance.id}:${instance.secretVersion}:$routeId';
    if (!_isSelected(instance) || !_settling.add(key)) return;
    _notify();
    try {
      await Future.wait([
        refreshSummary(UsagePeriod.sevenDays),
        _syncLedger(instance),
        refreshSummary(UsagePeriod.today).catchError((Object _) {}),
      ]);
      final routeNumber = _routeNumber(routeId);
      if (routeNumber == null) return;
      for (final wait in const [
        Duration(milliseconds: 500),
        Duration(seconds: 1),
        Duration(milliseconds: 1500),
      ]) {
        if (!_isSelected(instance) || !_foreground) return;
        final finalAttempt = _routes.state.recentRoutes
            .where((r) => r.current.id == routeId)
            .firstOrNull
            ?.current;
        final linked = (await _usage.rowsForRoute(
          instance.id,
          routeNumber,
        )).where((r) => r.origin == 'gateway');
        if (finalAttempt != null &&
            finalAttempt.attempt > 0 &&
            linked.length >= finalAttempt.attempt &&
            linked.any(
              (row) =>
                  row.failed == finalAttempt.failed &&
                  (finalAttempt.status == null ||
                      row.status == finalAttempt.status),
            )) {
          return;
        }
        await Future<void>.delayed(wait);
        if (!_foreground || !_isSelected(instance)) return;
        await Future.wait([
          refreshSummary(UsagePeriod.sevenDays),
          _syncLedger(instance),
          refreshSummary(UsagePeriod.today).catchError((Object _) {}),
        ]);
      }
    } finally {
      _settling.remove(key);
      _notify();
    }
  }

  Future<void> _syncLedger(RemoteInstance instance) async {
    try {
      await _usage.syncLedger(instance);
      if (!_isSelected(instance)) return;
      final rows = await _usage.rows(instance.id);
      if (!_isSelected(instance)) return;
      _rows = rows;
      _notify();
    } catch (error) {
      if (_isSelected(instance)) {
        _notify();
      }
    }
  }

  Future<void> _setSelected(
    RemoteInstance? instance, {
    required bool persist,
  }) async {
    if (persist) {
      if (instance == null) {
        if (_selectedInstance != null) {
          await _instancesRepository.remove(_selectedInstance!.id);
        }
      } else {
        await _instancesRepository.select(instance.id);
      }
    }
    _selectedInstance = instance;
    _summaries.clear();
    _settling.clear();
    _rows = const [];
    _quotas = const [];
    _connectionChecks = const [];
    _routes.select(instance);
    _notify();
  }

  Future<void> clearLocalReadings() async {
    final id = _selectedInstance?.id;
    if (id == null) return;
    _summaries.clear();
    _rows = const [];
    _quotas = const [];
    await _usage.clearInstanceData(id);
    _notify();
  }

  Future<void> _reloadInstances() async {
    _instances = await _instancesRepository.all();
    _notify();
  }

  bool _isSelected(RemoteInstance instance) =>
      !_disposed &&
      _selectedInstance?.id == instance.id &&
      _selectedInstance?.secretVersion == instance.secretVersion;

  int? _routeNumber(String routeId) {
    try {
      return int.parse(routeId, radix: 36);
    } on FormatException {
      return null;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _calibration?.cancel();
    _routes.removeListener(_notify);
    _usage.removeListener(_notify);
    _remoteClient.close();
    super.dispose();
  }
}
