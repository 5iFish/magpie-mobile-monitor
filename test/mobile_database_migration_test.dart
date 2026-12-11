import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/connections/remote_instance.dart';
import 'package:magpie_monitor/main.dart' as app;
import 'package:magpie_monitor/storage/mobile_database.dart';
import 'package:magpie_monitor/usage/usage_models.dart';
import 'package:magpie_monitor/usage/usage_repository.dart';
import 'package:magpie_monitor/widgets/widget_bridge.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database fixture;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  // A named SQLite memory database survives closing and reopening the app's
  // connection while the independent fixture connection is alive. The fragment
  // lets MobileDatabase append its normal filename without changing the URI.
  const directory = 'file:/magpie-monitor-migration?vfs=memdb#';
  const path = '$directory/${MobileDatabase.fileName}';
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await databaseFactory.setDatabasesPath(directory);
  });
  setUp(() async {
    fixture = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(widgetChannel, null);
    await (await databaseFactoryFfi.openDatabase(path)).close();
    await fixture.close();
  });

  test(
    'v1 upgrade preserves gateway data and replays the ledger from start',
    () async {
      await _installV1(path);
      final instances = await fixture.query('remote_instances', orderBy: 'id');
      final cache = await fixture.query(
        'remote_cache',
        orderBy: 'instance_id, data_key',
      );
      final db = await MobileDatabase.open();
      expect(
        await db.query('usage_rows'),
        isEmpty,
        reason: 'v1 stored zero input/output for this row',
      );
      expect(await db.query('usage_sync'), isEmpty);
      expect(await db.query('usage_tombstones'), isEmpty);
      expect(await db.getVersion(), 2);
      expect(await db.query('remote_instances', orderBy: 'id'), instances);
      expect(
        await db.query('remote_cache', orderBy: 'instance_id, data_key'),
        cache,
      );
      expect(await db.query('app_settings'), containsAll(_settings));

      final source = _LedgerReplay();
      final repo = UsageRepository(
        database: db,
        source: source,
        isCurrent: (_, _) => true,
      );
      addTearDown(repo.dispose);
      await repo.syncLedger(RemoteInstance.fromJson(instances.first));
      expect(source.cursors, ['start']);
      final repaired = await repo.rows('desk');
      expect(repaired.single.input, 120);
      expect(repaired.single.output, 34);
      await db.close();
      final reopened = await MobileDatabase.open();
      expect((await reopened.query('usage_sync')).single['cursor'], 'replayed');
      expect(await reopened.query('usage_rows'), hasLength(1));
    },
  );

  test('widget worker retries a failed v1 snapshot clear and then leaves new snapshots alone', () async {
    await _installV1(path);
    var failClear = true;
    final cleared = <String>[];
    final finished = <bool>[];
    messenger.setMockMethodCallHandler(widgetChannel, (call) async {
      switch (call.method) {
        case 'clear':
          final id = call.arguments as String;
          if (failClear && id == 'travel') {
            throw PlatformException(code: 'widget_storage');
          }
          cleared.add(id);
        case 'boundIds':
          // A binding with no matching instance requires no network request.
          return ['removed'];
        case 'backgroundFinished':
          finished.add(call.arguments as bool);
        default:
          fail('Unexpected widget operation: ${call.method}');
      }
      return null;
    });

    await app.widgetBackground();
    expect(finished, [false], reason: 'do not publish through a failed clear');
    expect(
      await fixture.getVersion(),
      2,
      reason: 'native failure must not roll back the ledger upgrade',
    );
    await (await databaseFactoryFfi.openDatabase(path)).close();

    failClear = false;
    cleared.clear();
    await app.widgetBackground();
    expect(cleared, unorderedEquals(['desk', 'travel']));
    expect(await fixture.query('app_settings'), unorderedEquals(_settings));
    await (await databaseFactoryFfi.openDatabase(path)).close();
    await app.widgetBackground();
    expect(cleared, hasLength(2));
    expect(finished, [false, true, true]);
  });

  test('overlapping startup waits for the same snapshot reset', () async {
    await _installV1(path);
    final db = await MobileDatabase.open();
    final entered = Completer<void>();
    final release = Completer<void>();
    final clears = <String>[];
    Future<void> clear(String id) async {
      clears.add(id);
      if (!entered.isCompleted) entered.complete();
      await release.future;
    }

    // Two Dart handles, like the foreground and worker engines sharing the
    // native sqflite connection (not just two users of the same Dart lock).
    final other = await createDatabaseFactoryFfi().openDatabase(path);
    addTearDown(other.close);
    final first = MobileDatabase.clearV1WidgetSnapshots(db, clear);
    await entered.future;
    final second = MobileDatabase.clearV1WidgetSnapshots(other, clear);
    release.complete();
    await Future.wait([first, second]);
    expect(clears, unorderedEquals(['desk', 'travel']));
  });

  test('a fresh v2 install does not clear a valid gateway snapshot', () async {
    final db = await MobileDatabase.open();
    await db.insert('remote_instances', {
      'id': 'new',
      'name': 'New',
      'address': 'https://new.example',
      'secret_reference': 'gateway:new:1',
      'secret_version': 1,
      'position': 0,
    });
    await db.close();
    await MobileDatabase.clearV1WidgetSnapshots(
      await MobileDatabase.open(),
      (id) async => fail('Fresh snapshot for $id must be kept'),
    );
  });
}

const _settings = [
  {'key': 'selected_instance_id', 'value': 'travel'},
  {'key': 'theme', 'value': 'dark'},
  {'key': 'hide_provider_aliases', 'value': 'true'},
];

// Keep the shipped v1 schema independent of the schema for a fresh install.
Future<void> _installV1(String path) async {
  final db = await databaseFactoryFfi.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: 1,
      onCreate: (db, _) async {
        final batch = db.batch();
        for (final sql in [
          'CREATE TABLE remote_instances (id TEXT PRIMARY KEY, name TEXT NOT NULL, address TEXT NOT NULL, secret_reference TEXT NOT NULL, secret_version INTEGER NOT NULL, position INTEGER NOT NULL)',
          'CREATE TABLE app_settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          'CREATE TABLE remote_cache (instance_id TEXT NOT NULL, data_key TEXT NOT NULL, payload TEXT NOT NULL, observed_at TEXT NOT NULL, secret_version INTEGER NOT NULL, PRIMARY KEY (instance_id, data_key))',
          'CREATE TABLE usage_rows (instance_id TEXT NOT NULL, row_id TEXT NOT NULL, seq INTEGER NOT NULL, route_id INTEGER, occurred_at TEXT NOT NULL, payload TEXT NOT NULL, PRIMARY KEY (instance_id, row_id))',
          'CREATE INDEX usage_rows_by_route ON usage_rows (instance_id, route_id)',
          'CREATE TABLE usage_sync (instance_id TEXT PRIMARY KEY, cursor TEXT NOT NULL, secret_version INTEGER NOT NULL)',
          'CREATE TABLE usage_tombstones (instance_id TEXT NOT NULL, row_id TEXT NOT NULL, seq INTEGER NOT NULL, PRIMARY KEY (instance_id, row_id))',
        ]) {
          batch.execute(sql);
        }
        for (final setting in _settings) {
          batch.insert('app_settings', setting);
        }
        const at = '2026-12-10T00:00:00.000Z';
        for (final (index, id) in ['desk', 'travel'].indexed) {
          batch.insert('remote_instances', {
            'id': id,
            'name': id,
            'address': 'https://$id.example',
            'secret_reference': 'gateway:$id:3',
            'secret_version': 3,
            'position': index,
          });
          batch.insert('remote_cache', {
            'instance_id': id,
            'data_key': 'summary:today',
            'payload': '{"period":"today","input":120}',
            'observed_at': at,
            'secret_version': 3,
          });
          batch.insert('usage_rows', {
            'instance_id': id,
            'row_id': 'request',
            'seq': 9,
            'route_id': 17,
            'occurred_at': at,
            'payload':
                '{"id":"request","seq":9,"route_id":17,"t":"$at","origin":"gateway","input":0,"output":0}',
          });
          batch.insert('usage_sync', {
            'instance_id': id,
            'cursor': 'already-synced',
            'secret_version': 3,
          });
          batch.insert('usage_tombstones', {
            'instance_id': id,
            'row_id': 'deleted',
            'seq': 10,
          });
        }
        await batch.commit(noResult: true);
      },
    ),
  );
  expect(await db.getVersion(), 1);
  await db.close();
}

class _LedgerReplay extends Fake implements UsageSource {
  final cursors = <String>[];

  @override
  Future<UsageFeedPage> readLedger(
    RemoteInstance instance,
    String cursor,
  ) async {
    cursors.add(cursor);
    return UsageFeedPage.fromJson({
      'rows': [
        {
          'id': 'request',
          'seq': 9,
          'route_id': 17,
          't': '2026-12-10T00:00:00Z',
          'origin': 'gateway',
          'in': 120,
          'out': 34,
        },
      ],
      'next_cursor': 'replayed',
    });
  }
}
