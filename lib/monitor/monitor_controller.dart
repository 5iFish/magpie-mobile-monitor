import 'dart:async';

import 'package:flutter/foundation.dart';

import '../connections/instance_repository.dart';
import '../connections/remote_client.dart';
import '../connections/remote_instance.dart';
import '../routes/route_monitor_controller.dart';
import '../usage/usage_models.dart';
import '../usage/usage_repository.dart';
import '../usage/usage_time_zone.dart';
import '../usage/usage_trend.dart';

class MonitorController extends ChangeNotifier {
  MonitorController({
    required SqliteInstanceRepository instances,
    required this._usage,
    required this._routes,
    required this._remoteClient,
    this.timeZone = '',
    this._clock = DateTime.now,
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
  String timeZone;
  final DateTime Function() _clock;
  late DateTime _day = usageDayStart(_clock());
  UsageSummary? _todayDetails;
  bool _todayDetailsVisible = false;
  Object _trendIdentity = Object();
  Object get trendIdentity => _trendIdentity;

  void _resetToday() {
    _day = usageDayStart(_clock());
    _todayDetails = null;
    _trendIdentity = Object();
    _trendEpoch++;
    _trends.clear();
    _trendLoading.clear();
    _trendErrors.clear();
    _trendObservedAt.clear();
  }

  bool _checkDate() {
    if (_day == usageDayStart(_clock())) return false;
    _resetToday();
    return true;
  }

  bool get _readingAllToday =>
      _homeTrendPeriod == UsageTrendPeriod.today && _trendFilters.isEmpty;

  void setTodayDetailsVisible(bool visible) {
    _todayDetailsVisible = visible;
    if (!visible) return;
    if (_checkDate()) {
      unawaited(refreshTrend(_homeTrendPeriod));
    }
    if (!_readingAllToday && _todayDetails == null) {
      unawaited(_refreshTodayDetails());
    }
  }

  // 筛选变化不改变下方独立明细的口径。默认直接复用图表的同一次响应。
  Future<void> _refreshTodayDetails() async {
    final selected = _selectedInstance;
    if (!_todayDetailsVisible || selected == null) return;
    _checkDate();
    final identity = _trendIdentity;
    UsageTrend? value;
    try {
      value = await _usage.refreshTrend(
        selected,
        UsageTrendPeriod.today,
        timeZone: timeZone,
      );
    } catch (_) {
      // 勿回退到周期不同的网关摘要。
    }
    if (_isSelected(selected) &&
        identity == _trendIdentity &&
        _day == usageDayStart(_clock())) {
      _todayDetails = value == null ? null : UsageSummary.localToday(value);
      _notify();
    }
  }

  List<RemoteInstance> _instances = const [];
  RemoteInstance? _selectedInstance;
  final _summaries = <UsagePeriod, UsageSummary>{};
  final _trends = <UsageTrendPeriod, UsageTrend>{};
  final _trendErrors = <UsageTrendPeriod, Object>{};
  final _trendLoading = <UsageTrendPeriod>{};
  final _trendObservedAt = <UsageTrendPeriod, DateTime>{};
  UsageTrendPeriod _homeTrendPeriod = UsageTrendPeriod.today;
  Map<String, String> _trendFilters = const {};
  Map<String, String> get trendFilters => _trendFilters;
  int _trendEpoch = 0;
  Timer? _trendTimer;
  bool _trendVisible = false;
  int _trendRefreshSeconds = 5;
  int get trendRefreshSeconds => _trendRefreshSeconds;

  void setTrendVisible(bool visible) {
    if (_trendVisible == visible) return;
    _trendVisible = visible;
    _scheduleTrend();
  }

  void setTrendRefreshSeconds(int seconds) {
    if (!const [0, 5, 10, 30, 60, 300, 900, 1800].contains(seconds)) return;
    _trendRefreshSeconds = seconds;
    _scheduleTrend();
    _notify();
  }

  void _scheduleTrend() {
    _trendTimer?.cancel();
    if (!_foreground || !_trendVisible || _trendRefreshSeconds == 0) return;
    _trendTimer = Timer.periodic(Duration(seconds: _trendRefreshSeconds), (_) {
      if (!_trendLoading.contains(_homeTrendPeriod)) {
        unawaited(refreshTrend(_homeTrendPeriod));
      }
    });
  }

  Future<void> updateTimeZone(String value) async {
    if (value == timeZone || _disposed) return;
    timeZone = value;
    _resetToday();
    _notify();
    if (_foreground && _trendVisible) {
      await Future.wait([
        refreshTrend(_homeTrendPeriod),
        if (!_readingAllToday) _refreshTodayDetails(),
      ]);
    }
  }

  Future<void> setTrendFilters(Map<String, String> filters) {
    _trendEpoch++;
    _trendFilters = Map.unmodifiable(filters);
    _trends.clear();
    _trendLoading.clear();
    _trendErrors.clear();
    return refreshTrend(_homeTrendPeriod);
  }

  List<UsageLedgerRow> _rows = const [];
  List<UsageLedgerRow> get rows => _rows;
  UsageSummary? gatewaySummaryFor(UsagePeriod period) => _summaries[period];
  UsageSummary? summaryFor(UsagePeriod period) => period == UsagePeriod.today
      ? (_day == usageDayStart(_clock()) ? _todayDetails : null)
      : _summaries[period];
  UsageTrend? trendFor(UsageTrendPeriod period) =>
      period == UsageTrendPeriod.today && _day != usageDayStart(_clock())
      ? null
      : _trends[period];
  Object? trendErrorFor(UsageTrendPeriod period) => _trendErrors[period];
  bool trendIsLoading(UsageTrendPeriod period) =>
      _trendLoading.contains(period);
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
  UsageSummary? get summary => summaryFor(UsagePeriod.today);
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
      _trendObservedAt[_homeTrendPeriod],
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

  Future<void> refreshTrend(UsageTrendPeriod period) async {
    final newDay = _checkDate();
    if ((period != _homeTrendPeriod || period == UsageTrendPeriod.today) &&
        _trendFilters.containsKey('day')) {
      _trendEpoch++;
      _trendFilters = Map.unmodifiable({..._trendFilters}..remove('day'));
      _trends.clear();
      _trendLoading.clear();
      _trendErrors.clear();
    }
    _homeTrendPeriod = period;
    final epoch = _trendEpoch;
    final selected = _selectedInstance;
    if (selected == null) return;
    bool current() => _isSelected(selected) && epoch == _trendEpoch;
    final allToday = _readingAllToday;
    if (newDay && !allToday) unawaited(_refreshTodayDetails());
    _trendLoading.add(period);
    _trendErrors.remove(period);
    _notify();
    try {
      final trend = await _usage.refreshTrend(
        selected,
        period,
        timeZone: timeZone,
        filters: _trendFilters,
      );
      if (trend != null &&
          current() &&
          (period != UsageTrendPeriod.today ||
              _day == usageDayStart(_clock()))) {
        if (allToday) _todayDetails = UsageSummary.localToday(trend);
        _trends[period] = trend;
        _trendObservedAt[period] = _clock();
      }
    } catch (error) {
      if (current()) {
        if (period == UsageTrendPeriod.today && error is FormatException) {
          _trends.remove(period);
          if (allToday) _todayDetails = null;
        }
        _trendErrors[period] = error;
      }
    } finally {
      if (current()) {
        _trendLoading.remove(period);
        _notify();
      }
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
    final resumed = foreground && !_foreground;
    _foreground = foreground;
    _scheduleTrend();
    _calibration?.cancel();
    if (foreground) {
      _calibration = Timer.periodic(
        const Duration(minutes: 1),
        (_) =>
            unawaited(_refreshSelected(_selectedInstance, refreshTrend: false)),
      );
    }
    _routes.setForeground(foreground);
    // initialize() already starts the first summary, quota and ledger reads.
    if (resumed) unawaited(_refreshSelected(_selectedInstance));
  }

  Future<void> _refreshSelected(
    RemoteInstance? instance, {
    bool refreshLedger = true,
    bool refreshTrend = true,
  }) async {
    if (instance == null || !_isSelected(instance)) return;
    final newDay = _checkDate();
    final readTrend = _trendVisible && (refreshTrend || newDay);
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
      if (readTrend && _trendVisible) this.refreshTrend(_homeTrendPeriod),
      if (!_readingAllToday) _refreshTodayDetails(),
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
        if (_trendVisible) refreshTrend(_homeTrendPeriod),
        if (!_readingAllToday) _refreshTodayDetails(),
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
    _trendFilters = const {};
    _resetToday();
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
    _resetToday();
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
    _trendTimer?.cancel();
    _calibration?.cancel();
    _routes.removeListener(_notify);
    _usage.removeListener(_notify);
    _remoteClient.close();
    super.dispose();
  }
}
