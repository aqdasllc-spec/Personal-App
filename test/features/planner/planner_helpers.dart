import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:auraaq/data/local/app_database.dart';
import 'package:auraaq/data/local/database_opener.dart';
import 'package:auraaq/data/sync/synced_store.dart';
import 'package:auraaq/features/planner/data/planner_repository.dart';

class PEnv {
  PEnv._(this.db, this.store, this.repo);
  final AppDatabase db;
  final SyncedStore store;
  final PlannerRepository repo;

  /// Every field written so far: (row, field).
  final writes = <(String, String)>[];

  static int clock = 1700000000000;

  static Future<PEnv> create() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = openInMemory();
    final store = await SyncedStore.open(db, now: () => clock += 7);
    final env = PEnv._(db, store, PlannerRepository(store));
    store.onWrite = (_, row, field) => env.writes.add((row, field));
    return env;
  }

  Future<void> close() => db.close();
}

DateTime d(int y, int m, int day, [int h = 0, int mi = 0]) => DateTime(y, m, day, h, mi);
