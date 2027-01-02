import 'package:auraaq/data/local/app_database.dart';
import 'package:auraaq/data/sync/synced_store.dart';
import 'package:uuid/uuid.dart';

/// Writes and reads tasks and events as the planner of earlier versions did: what people saved there stays in the
/// database and in backups, though no page shows it any more.
class OldPlanner {
  OldPlanner(this.store);
  final SyncedStore store;
  AppDatabase get _db => store.db;

  Future<String> saveTask(Map<String, Object?> fields, {String? id}) async {
    final i = id ?? const Uuid().v4();
    await store.setFields('tasks', i, fields);
    return i;
  }

  Future<void> deleteTask(String id) => store.setFields('tasks', id, {'deleted_at': store.nowMs});
  Future<void> saveEvent(Map<String, Object?> fields) => store.setFields('events', const Uuid().v4(), fields);
  Future<List<TaskRow>> tasks() => (_db.select(_db.tasks)..where((t) => t.deletedAt.isNull())).get();
  Future<List<EventRow>> events() => (_db.select(_db.events)..where((t) => t.deletedAt.isNull())).get();
}
