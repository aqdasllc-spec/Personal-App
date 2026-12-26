import 'dart:async';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../local/app_database.dart';
import 'synced_tables.dart';

/// The one place where tasks, books, marks and settings are written. Everything stays on this phone.
///
/// (The app once synced to a server; the name and the empty tables `sync_outbox` and `field_meta` are from then.)
class SyncedStore {
  SyncedStore._(this.db, this._now);

  final AppDatabase db;
  final int Function() _now;
  final _uuid = const Uuid();

  /// Told of every field that is written (tests check that only what changed is).
  void Function(String table, String rowId, String field)? onWrite;

  static Future<SyncedStore> open(AppDatabase db, {int Function()? now}) async {
    // what was waiting for a server that is no longer there: only copies of what is saved here anyway
    await db.customStatement('DELETE FROM sync_outbox');
    await db.customStatement('DELETE FROM field_meta');
    return SyncedStore._(db, now ?? () => DateTime.now().millisecondsSinceEpoch);
  }

  static Future<String?> _getState(AppDatabase db, String key) async =>
      (await (db.select(
        db.syncState,
      )..where((t) => t.key.equals(key))).getSingleOrNull())?.value;

  static Future<void> _setState(AppDatabase db, String key, String value) => db
      .into(db.syncState)
      .insertOnConflictUpdate(
        SyncStateCompanion.insert(key: key, value: value),
      );

  Future<String?> state(String key) => _getState(db, key);

  /// Saves a setting. The ones in [syncedPrefKeys] are also part of a backup.
  Future<void> setState(String key, String value) =>
      _setState(db, key, value);

  final _remotePrefs = StreamController<String>.broadcast();

  /// The key of each setting that was changed from outside its screen (after it was saved here).
  Stream<String> get remotePrefChanges => _remotePrefs.stream;

  /// Tells the open screens that a setting changed underneath them (e.g. restored from a backup).
  void announcePrefChange(String key) => _remotePrefs.add(key);

  String newId() => _uuid.v7();

  int get nowMs => _now();

  /// Local edit of one or more fields of one row, atomically.
  Future<void> setFields(
    String tbl,
    String rowId,
    Map<String, Object?> fields,
  ) {
    final table =
        syncedTables[tbl] ?? (throw ArgumentError('Table $tbl is not synced'));
    return db.transaction(() async {
      if (table.custom == null) await _ensureRow(table, rowId);
      for (final e in fields.entries) {
        final column =
            table.fieldToColumn[e.key] ??
            (throw ArgumentError('Unknown field ${e.key} on $tbl'));
        await _writeField(table, column, rowId, e.key, e.value, _now());
        onWrite?.call(tbl, rowId, e.key);
      }
    });
  }

  Future<void> _writeField(
    SyncedTable table,
    String column,
    String rowId,
    String field,
    Object? value,
    int wallMs,
  ) async {
    final custom = table.custom;
    if (custom != null) {
      await custom(db, rowId, field, value, wallMs);
    } else {
      await db.customUpdate(
        'UPDATE ${table.name} SET $column = ? WHERE id = ?',
        variables: [_variable(value), Variable.withString(rowId)],
        updates: {_tableInfo(table.name)},
      );
    }
    await table.afterApply?.call(db, rowId, field, value, wallMs);
  }

  Future<void> _ensureRow(SyncedTable t, String rowId) => db.customInsert(
    'INSERT INTO ${t.name} (id, ${t.createdAtColumn}) VALUES (?, ?) ON CONFLICT(id) DO NOTHING',
    variables: [Variable.withString(rowId), Variable.withInt(_now())],
  );

  TableInfo _tableInfo(String tbl) =>
      db.allTables.firstWhere((t) => t.actualTableName == tbl);

  static Variable _variable(Object? v) => switch (v) {
    null => const Variable<Object>(null),
    String s => Variable.withString(s),
    int i => Variable.withInt(i),
    bool b => Variable.withInt(b ? 1 : 0),
    double d => Variable.withReal(d),
    _ => throw ArgumentError(
      'Unsupported scalar ${v.runtimeType}; complex values need a codec',
    ),
  };
}
