import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../connections/remote_instance.dart';
import 'route_feed.dart';
import 'route_feed_parser.dart';
import 'route_monitor_state.dart';

class RouteMonitorController extends ChangeNotifier {
  RouteMonitorController({
    required this._feed,
    this.database,
    DateTime Function()? clock,
    Future<void> Function(Duration)? delay,
  }) : _clock = clock ?? DateTime.now,
       _delay = delay ?? Future<void>.delayed;

  final RouteFeedSource _feed;
  final Database? database;
  final DateTime Function() _clock;
  final Future<void> Function(Duration) _delay;
  final Random _random = Random();

  RemoteInstance? _selectedInstance;
  RouteMonitorState _state = RouteMonitorState.empty();
  StreamSubscription<RouteFeedMessage>? _subscription;
  int _generation = 0;
  int _stateRevision = 0;
  Completer<void>? _endStream;
  void Function()? _disconnect;
  bool _foreground = true;
  bool _disposed = false;
  bool _synchronizing = false;
  bool _stale = false;
  DateTime? _lastSuccessfulReadAt;
  Object? _connectionIssue;
  void Function(RemoteInstance instance, String routeId)? onRequestFinished;

  RemoteInstance? get selectedInstance => _selectedInstance;

  RouteMonitorState get state => _state;

  bool get isSynchronizing => _synchronizing;

  bool get isStale => _stale;

  DateTime? get lastSuccessfulReadAt => _lastSuccessfulReadAt;

  Object? get connectionIssue => _connectionIssue;

  void select(RemoteInstance? instance) {
    if (instance?.id == _selectedInstance?.id &&
        instance?.secretVersion == _selectedInstance?.secretVersion &&
        instance?.address == _selectedInstance?.address) {
      return;
    }
    _generation++;
    _stateRevision++;
    _cancelSubscription();
    _selectedInstance = instance;
    _state = RouteMonitorState.empty();
    _stale = false;
    _connectionIssue = null;
    _lastSuccessfulReadAt = null;
    _setSynchronizing(false);
    _notify();
    if (_foreground && instance != null) {
      unawaited(_restoreCachedState(instance, _generation));
      unawaited(_start(instance));
    }
  }

  void setForeground(bool foreground) {
    if (_foreground == foreground) {
      return;
    }
    _generation++;
    _stateRevision++;
    _foreground = foreground;
    if (!foreground) {
      _cancelSubscription();
      return;
    }
    final instance = _selectedInstance;
    if (instance != null) {
      unawaited(_start(instance));
    }
  }

  void _cancelSubscription() {
    final end = _endStream;
    if (end != null && !end.isCompleted) end.complete();
    _endStream = null;
    _disconnect?.call();
    _disconnect = null;
    final old = _subscription;
    _subscription = null;
    if (old != null) unawaited(old.cancel());
  }

  Future<void> _start(RemoteInstance instance) async {
    final generation = _generation;
    bool current() => !_disposed && _foreground && generation == _generation;
    var needSnapshot = true;
    var failures = 0;
    _setSynchronizing(true);
    while (current()) {
      try {
        if (needSnapshot) {
          final snapshot = await _feed.readSnapshot(instance);
          if (!current()) return;
          _applySnapshot(snapshot);
          needSnapshot = false;
        }
        final connection = await _feed.openEvents(instance, _state.cursor);
        if (!current()) {
          connection.disconnect?.call();
          return;
        }
        if (connection.statusCode == 409) {
          needSnapshot = true;
          if (failures++ == 0) continue;
        } else if (connection.statusCode != 200) {
          throw RemoteFeedException(connection.statusCode, '');
        } else {
          _setSynchronizing(false);
          final end = Completer<void>();
          _endStream = end;
          _disconnect = connection.disconnect;
          void finish() {
            if (!end.isCompleted) end.complete();
          }

          _subscription = connection.messages
              .timeout(const Duration(seconds: 45))
              .listen(
                (message) {
                  if (!current() || end.isCompleted) return;
                  if (message is RouteReset) {
                    needSnapshot = true;
                    finish();
                    return;
                  }
                  failures = 0;
                  final next = _state.applyMessage(
                    message,
                    observedAt: _clock(),
                  );
                  if (identical(next, _state)) return;
                  _state = next;
                  _lastSuccessfulReadAt = next.lastHealthyAt;
                  _stale = false;
                  _connectionIssue = null;
                  _notify();
                  if (message is RouteChanged &&
                      message.kind == 'request_finished') {
                    onRequestFinished?.call(instance, message.route.id);
                  }
                  _stateRevision++;
                  unawaited(_persistState(instance, generation));
                },
                onError: (Object error) {
                  _connectionIssue = error;
                  finish();
                },
                onDone: finish,
              );
          await end.future;
          if (!current()) return;
          _cancelSubscription();
          if (needSnapshot) continue;
        }
      } catch (error) {
        if (!current()) return;
        _connectionIssue = error;
      }
      if (!current()) return;
      _stale = true;
      _setSynchronizing(true);
      _notify();
      await _delay(_backoffDuration(++failures));
    }
  }

  void _applySnapshot(RouteSnapshot snapshot) {
    _state = _state.applySnapshot(snapshot, observedAt: _clock());
    _stateRevision++;
    _lastSuccessfulReadAt = _state.lastHealthyAt;
    _stale = false;
    _connectionIssue = null;
    _notify();
    _setSynchronizing(false);
    final instance = _selectedInstance;
    if (instance != null) unawaited(_persistState(instance, _generation));
  }

  Future<void> _restoreCachedState(
    RemoteInstance instance,
    int generation,
  ) async {
    final database = this.database;
    if (database == null) return;
    final revision = _stateRevision;
    try {
      final rows = await database.query(
        'remote_cache',
        columns: ['payload', 'secret_version'],
        where: 'instance_id = ? AND data_key = ?',
        whereArgs: [instance.id, 'route_monitor'],
        limit: 1,
      );
      if (!_isCurrent(instance, generation) ||
          _stateRevision != revision ||
          rows.isEmpty ||
          rows.single['secret_version'] != instance.secretVersion) {
        return;
      }
      final cached = RouteMonitorState.decode(
        rows.single['payload']! as String,
      );
      _state = cached;
      // 旧缓存的本地观察时间缺少偏移，换区后只能恢复数据，不能据此判断新鲜度。
      _lastSuccessfulReadAt = cached.lastHealthyAt?.isUtc == true
          ? cached.lastHealthyAt
          : null;
      _stale = true;
      _connectionIssue = null;
      _stateRevision++;
      _notify();
    } catch (_) {
      return;
    }
  }

  Future<void> _persistState(RemoteInstance instance, int generation) async {
    final database = this.database;
    if (database == null || !_isCurrent(instance, generation)) return;
    final state = _state;
    final observedAt = state.lastHealthyAt;
    if (observedAt == null) return;
    try {
      await database.insert('remote_cache', {
        'instance_id': instance.id,
        'data_key': 'route_monitor',
        'payload': state.encode(),
        'observed_at': observedAt.toUtc().toIso8601String(),
        'secret_version': instance.secretVersion,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    } catch (_) {
      return;
    }
  }

  bool _isCurrent(RemoteInstance instance, int generation) =>
      !_disposed &&
      _generation == generation &&
      _selectedInstance?.id == instance.id &&
      _selectedInstance?.secretVersion == instance.secretVersion;

  Duration _backoffDuration(int failures) {
    final seconds = min(30, 1 << min(failures, 5));
    return Duration(milliseconds: (seconds * 800 + _random.nextInt(400)));
  }

  void _setSynchronizing(bool value) {
    if (_synchronizing == value || _disposed) {
      return;
    }
    _synchronizing = value;
    _notify();
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelSubscription();
    super.dispose();
  }
}
