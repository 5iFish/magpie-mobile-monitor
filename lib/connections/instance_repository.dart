import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../storage/mobile_database.dart';
import 'remote_instance.dart';
import 'secret_store.dart';

class SqliteInstanceRepository {
  SqliteInstanceRepository({
    required this._database,
    required this._secrets,
    this._invalidateCache,
  });

  static const _selectedIdKey = 'selected_instance_id';
  static final Random _random = Random.secure();

  final Database _database;
  final MutableSecretStore _secrets;
  final Future<void> Function(String instanceId)? _invalidateCache;

  Future<List<RemoteInstance>> all() async {
    final rows = await _database.query(
      'remote_instances',
      orderBy: 'position ASC, name COLLATE NOCASE ASC',
    );
    return rows.map(_fromRow).toList(growable: false);
  }

  Future<RemoteInstance> add({
    required String name,
    required String address,
    required String secret,
  }) async {
    final cleanName = name.trim();
    final cleanAddress = address.trim();
    _validate(cleanName, cleanAddress, secret);

    final id = _newId();
    const secretVersion = 1;
    final secretReference = _secretReference(id, secretVersion);
    final instance = RemoteInstance(
      id: id,
      name: cleanName,
      address: cleanAddress,
      secretReference: secretReference,
      secretVersion: secretVersion,
    );

    await _secrets.write(secretReference, secret);
    try {
      await _database.transaction((transaction) async {
        final positions = await transaction.rawQuery(
          'SELECT COALESCE(MAX(position), -1) AS last_position FROM remote_instances',
        );
        final position = (positions.single['last_position'] as int) + 1;
        await transaction.insert('remote_instances', {
          ...instance.toJson(),
          'position': position,
        });
        final selected = await transaction.query(
          'app_settings',
          columns: ['value'],
          where: 'key = ?',
          whereArgs: [_selectedIdKey],
          limit: 1,
        );
        if (selected.isEmpty) {
          await transaction.insert('app_settings', {
            'key': _selectedIdKey,
            'value': id,
          });
        }
      });
    } catch (_) {
      await _secrets.delete(secretReference);
      rethrow;
    }
    return instance;
  }

  Future<RemoteInstance> update(
    String id, {
    required String name,
    required String address,
    String? secret,
  }) async {
    final current = await _byId(id);
    if (current == null) {
      throw StateError('找不到要修改的网关');
    }

    final cleanName = name.trim();
    final cleanAddress = address.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError.value(name, 'name', '网关名称不能为空');
    }
    gatewayBase(cleanAddress);
    bool targetChanged;
    try {
      targetChanged = gatewayBase(current.address) != gatewayBase(cleanAddress);
    } on FormatException {
      targetChanged = true; // Allow correcting a previously saved public HTTP address.
    }
    if (targetChanged && secret == null) {
      throw StateError('修改网关地址后需要重新输入密钥');
    }
    if (secret != null && secret.isEmpty) {
      throw ArgumentError.value(secret, 'secret', '密钥不能为空');
    }

    final nextVersion = secret == null
        ? current.secretVersion
        : current.secretVersion + 1;
    final nextReference = secret == null
        ? current.secretReference
        : _secretReference(id, nextVersion);
    final updated = current.copyWith(
      name: cleanName,
      address: cleanAddress,
      secretReference: nextReference,
      secretVersion: nextVersion,
    );

    if (secret != null) {
      await _secrets.write(nextReference, secret);
    }
    try {
      await _database.transaction((transaction) async {
        final changed = await transaction.update(
          'remote_instances',
          {
            'name': updated.name,
            'address': updated.address,
            'secret_reference': updated.secretReference,
            'secret_version': updated.secretVersion,
          },
          where: 'id = ?',
          whereArgs: [id],
        );
        if (changed != 1) {
          throw StateError('网关已被删除，无法保存修改');
        }
        if (secret != null) {
          await MobileDatabase.clearInstanceData(transaction, id);
        }
      });
    } catch (_) {
      if (secret != null) {
        await _secrets.delete(nextReference);
      }
      rethrow;
    }

    if (secret != null) {
      await _secrets.delete(current.secretReference);
      await _invalidateCache?.call(id);
    }
    return updated;
  }

  Future<String?> selectedId() async {
    final rows = await _database.query(
      'app_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [_selectedIdKey],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single['value'] as String;
  }

  Future<void> select(String id) async {
    if (await _byId(id) == null) {
      throw StateError('找不到要切换的网关');
    }
    await _database.insert('app_settings', {
      'key': _selectedIdKey,
      'value': id,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> remove(String id) async {
    final current = await _byId(id);
    if (current == null) {
      return;
    }
    await _database.transaction((transaction) async {
      await transaction.delete(
        'remote_instances',
        where: 'id = ?',
        whereArgs: [id],
      );
      await transaction.delete(
        'remote_cache',
        where: 'instance_id = ?',
        whereArgs: [id],
      );
      await transaction.delete(
        'usage_rows',
        where: 'instance_id = ?',
        whereArgs: [id],
      );
      await transaction.delete(
        'usage_sync',
        where: 'instance_id = ?',
        whereArgs: [id],
      );

      if (await _selectedIdIn(transaction) == id) {
        final remaining = await transaction.query(
          'remote_instances',
          columns: ['id'],
          orderBy: 'position ASC, name COLLATE NOCASE ASC',
          limit: 1,
        );
        if (remaining.isEmpty) {
          await transaction.delete(
            'app_settings',
            where: 'key = ?',
            whereArgs: [_selectedIdKey],
          );
        } else {
          await transaction.insert('app_settings', {
            'key': _selectedIdKey,
            'value': remaining.single['id'],
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
    });
    await _secrets.delete(current.secretReference);
    await _invalidateCache?.call(id);
  }

  Future<String?> _selectedIdIn(Transaction transaction) async {
    final rows = await transaction.query(
      'app_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [_selectedIdKey],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single['value'] as String;
  }

  Future<RemoteInstance?> _byId(String id) async {
    final rows = await _database.query(
      'remote_instances',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : _fromRow(rows.single);
  }

  RemoteInstance _fromRow(Map<String, Object?> row) {
    return RemoteInstance.fromJson(row);
  }

  void _validate(String name, String address, String secret) {
    if (name.isEmpty) {
      throw ArgumentError.value(name, 'name', '网关名称不能为空');
    }
    gatewayBase(address);
    if (secret.isEmpty) {
      throw ArgumentError.value(secret, 'secret', '请输入网关密钥');
    }
  }

  String _newId() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    return 'gw_${base64Url.encode(bytes).replaceAll('=', '')}';
  }

  String _secretReference(String id, int version) => 'gateway:$id:$version';
}
