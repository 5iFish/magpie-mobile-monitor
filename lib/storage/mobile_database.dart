import 'package:sqflite/sqflite.dart';

class MobileDatabase {
  MobileDatabase._();

  static const fileName = 'magpie_monitor.db';
  static const version = 2;
  static const _resetV1WidgetSnapshots = 'migration.v2.reset_widget_snapshots';

  static Future<Database> open() async {
    final directory = await getDatabasesPath();
    return openDatabase(
      '$directory/$fileName',
      options: OpenDatabaseOptions(
        version: version,
        // A second Flutter engine can open the same native database while the
        // first is migrating. It must not roll back a live transaction.
        rollbackActiveTransactionOnOpen: false,
        onCreate: (database, _) => createSchema(database),
        onUpgrade: _upgrade,
      ),
    );
  }

  static Future<void> _upgrade(Database database, int oldVersion, int _) async {
    if (oldVersion < 2) {
      // v1 lost the gateway's input/output counts. The saved cursor and
      // sequence checks prevent those rows from being corrected in place.
      // sqflite commits onUpgrade and the new version in one transaction.
      await database.delete('usage_rows');
      await database.delete('usage_sync');
      await database.delete('usage_tombstones');
      await database.insert('app_settings', {
        'key': _resetV1WidgetSnapshots,
        'value': '1',
      });
    }
  }

  static Future<void> clearV1WidgetSnapshots(
    Database database,
    Future<void> Function(String instanceId) clearSnapshot,
  ) => database.transaction((txn) async {
    // Serialize the foreground and background engines: neither may publish
    // before the other has finished clearing the old settlements.
    final pending = await txn.query(
      'app_settings',
      columns: ['key'],
      where: 'key = ?',
      whereArgs: [_resetV1WidgetSnapshots],
    );
    if (pending.isEmpty) return;
    final instances = await txn.query('remote_instances', columns: ['id']);
    for (final instance in instances) {
      await clearSnapshot(instance['id']! as String);
    }
    await txn.delete(
      'app_settings',
      where: 'key = ?',
      whereArgs: [_resetV1WidgetSnapshots],
    );
  });

  static Future<void> createSchema(DatabaseExecutor database) async {
    await database.execute('''
      CREATE TABLE remote_instances (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        address TEXT NOT NULL,
        secret_reference TEXT NOT NULL,
        secret_version INTEGER NOT NULL,
        position INTEGER NOT NULL
      )
    ''');
    await database.execute('''
      CREATE TABLE app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
    await database.execute('''
      CREATE TABLE remote_cache (
        instance_id TEXT NOT NULL,
        data_key TEXT NOT NULL,
        payload TEXT NOT NULL,
        observed_at TEXT NOT NULL,
        secret_version INTEGER NOT NULL,
        PRIMARY KEY (instance_id, data_key)
      )
    ''');
    await database.execute('''
      CREATE TABLE usage_rows (
        instance_id TEXT NOT NULL,
        row_id TEXT NOT NULL,
        seq INTEGER NOT NULL,
        route_id INTEGER,
        occurred_at TEXT NOT NULL,
        payload TEXT NOT NULL,
        PRIMARY KEY (instance_id, row_id)
      )
    ''');
    await database.execute('''
      CREATE INDEX usage_rows_by_route
      ON usage_rows (instance_id, route_id)
    ''');
    await database.execute('''
      CREATE TABLE usage_sync (
        instance_id TEXT PRIMARY KEY,
        cursor TEXT NOT NULL,
        secret_version INTEGER NOT NULL
      )
    ''');
    await database.execute('''
      CREATE TABLE usage_tombstones (
        instance_id TEXT NOT NULL,
        row_id TEXT NOT NULL,
        seq INTEGER NOT NULL,
        PRIMARY KEY (instance_id, row_id)
      )
    ''');
  }

  static Future<void> clearInstanceData(
    DatabaseExecutor database,
    String instanceId,
  ) async {
    await database.delete(
      'remote_cache',
      where: 'instance_id = ?',
      whereArgs: [instanceId],
    );
    await database.delete(
      'usage_rows',
      where: 'instance_id = ?',
      whereArgs: [instanceId],
    );
    await database.delete(
      'usage_sync',
      where: 'instance_id = ?',
      whereArgs: [instanceId],
    );
    await database.delete(
      'usage_tombstones',
      where: 'instance_id = ?',
      whereArgs: [instanceId],
    );
  }
}
