import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:magpie_monitor/connections/instance_repository.dart';
import 'package:magpie_monitor/connections/secret_store.dart';
import 'package:magpie_monitor/storage/mobile_database.dart';

void main() {
  late Database database;
  late _MemorySecretStore secrets;
  late SqliteInstanceRepository repository;
  late List<String> invalidatedInstances;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await MobileDatabase.createSchema(database);
    secrets = _MemorySecretStore();
    invalidatedInstances = [];
    repository = SqliteInstanceRepository(
      database: database,
      secrets: secrets,
      invalidateCache: (id) async => invalidatedInstances.add(id),
    );
  });

  tearDown(() => database.close());

  test(
    'persists a stable instance ID and keeps the secret out of SQLite data',
    () async {
      final instance = await repository.add(
        name: 'Home',
        address: 'http://localhost:8317',
        secret: 'local-test-a',
      );

      final restored = (await repository.all()).single;

      expect(instance.id, isNotEmpty);
      expect(restored.id, instance.id);
      expect(restored.secretReference, isNotEmpty);
      expect(restored.secretVersion, 1);
      expect(restored.encode(), isNot(contains('local-test-a')));
      expect(await secrets.read(instance.secretReference), 'local-test-a');
    },
  );

  test('requires a new key when the gateway target changes', () async {
    final instance = await repository.add(
      name: 'Home',
      address: 'http://localhost:8317',
      secret: 'local-test-a',
    );

    await expectLater(
      repository.update(
        instance.id,
        name: 'Home',
        address: 'https://magpie.example',
      ),
      throwsStateError,
    );

    expect((await repository.all()).single.address, 'http://localhost:8317');
    expect(await secrets.read(instance.secretReference), 'local-test-a');
  });

  test(
    'rotates the key and clears the selected ID when its instance is deleted',
    () async {
      final instance = await repository.add(
        name: 'Home',
        address: 'http://localhost:8317',
        secret: 'local-test-a',
      );
      await repository.select(instance.id);
      await database.insert('remote_cache', {
        'instance_id': instance.id,
        'data_key': 'usage:today',
        'payload': '{}',
        'observed_at': DateTime.now().toIso8601String(),
        'secret_version': instance.secretVersion,
      });
      await database.insert('usage_rows', {
        'instance_id': instance.id,
        'row_id': 'row-1',
        'seq': 1,
        'route_id': 42,
        'occurred_at': DateTime.now().toIso8601String(),
        'payload': '{}',
      });
      await database.insert('usage_sync', {
        'instance_id': instance.id,
        'cursor': 'cursor-1',
        'secret_version': instance.secretVersion,
      });

      final updated = await repository.update(
        instance.id,
        name: 'Home',
        address: 'https://magpie.example',
        secret: 'local-test-b',
      );

      expect(updated.id, instance.id);
      expect(updated.secretVersion, instance.secretVersion + 1);
      expect(updated.secretReference, isNot(instance.secretReference));
      expect(await secrets.read(instance.secretReference), isNull);
      expect(await secrets.read(updated.secretReference), 'local-test-b');
      expect(await repository.selectedId(), instance.id);
      expect(await database.query('remote_cache'), isEmpty);
      expect(await database.query('usage_rows'), isEmpty);
      expect(await database.query('usage_sync'), isEmpty);
      expect(invalidatedInstances, [instance.id]);

      await repository.remove(instance.id);

      expect(await repository.all(), isEmpty);
      expect(await repository.selectedId(), isNull);
      expect(await secrets.read(updated.secretReference), isNull);
    },
  );
}

class _MemorySecretStore implements MutableSecretStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String reference) async => values[reference];

  @override
  Future<void> write(String reference, String value) async {
    values[reference] = value;
  }

  @override
  Future<void> delete(String reference) async {
    values.remove(reference);
  }
}
