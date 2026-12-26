import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local/app_database.dart';
import '../data/sync/synced_store.dart';
import '../features/security/app_lock.dart';

/// Overridden in `main()` / tests. Reading them un-overridden is a programming error.
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('databaseProvider must be overridden'),
);
final syncedStoreProvider = Provider<SyncedStore>(
  (ref) => throw UnimplementedError('syncedStoreProvider must be overridden'),
);

final authenticatorProvider = Provider<Authenticator>(
  (ref) => LocalAuthAuthenticator(),
);

final appLockProvider = NotifierProvider<AppLockController, LockState>(
  () => throw UnimplementedError('appLockProvider must be overridden'),
);

/// Calls [reload] whenever the setting [key] changed from outside its screen (a restored backup).
void reloadOnRemote(Ref ref, String key, void Function() reload) {
  try {
    final sub = ref.read(syncedStoreProvider).remotePrefChanges.where((k) => k == key).listen((_) => reload());
    ref.onDispose(sub.cancel);
  } catch (_) {}
}
