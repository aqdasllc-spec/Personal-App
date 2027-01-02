import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'features/library/application/library_controller.dart';
import 'features/library/data/library_repository.dart';
import 'features/library/data/pdf_inspector.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/appearance.dart';
import 'app/book_show.dart';
import 'app/calm.dart';
import 'app/providers.dart';
import 'app/startup.dart';
import 'data/local/app_database.dart';
import 'data/local/database_opener.dart';
import 'data/sync/synced_store.dart';
import 'features/reminders/reminder_providers.dart';
import 'features/reminders/local_notifications_scheduler.dart';
import 'features/security/app_lock.dart';
import 'features/security/key_service.dart';
import 'features/quran/quran_licenses.dart';
import 'features/settings/rotation.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerQuranLicenses();
  await untilSeen();
  await startWithCare(_start);
}

AppDatabase? _opened;

Future<void> _start(void Function(String step) at) async {
  at('key');
  final file = await defaultDatabaseFile();
  final key = await DatabaseKeyService(SecureStorageKeyStore()).getOrCreate(mayCreate: !await _holdsData(file));
  at('database');
  await _opened?.close(); // tried again
  final db = _opened = openEncrypted(file, key);
  final store = await SyncedStore.open(db);

  final authenticator = LocalAuthAuthenticator();
  // If the user enabled app lock but this device can no longer authenticate (biometrics removed,
  // no passcode), starting locked would lock them out of their own data: start unlocked and off.
  var lockEnabled = (await store.state('app_lock_enabled')) == '1';
  final savedPassword = await store.state('app_password');
  final password = (savedPassword ?? '').isEmpty ? null : savedPassword;
  if (lockEnabled && password == null && !await authenticator.isAvailable().timeout(const Duration(seconds: 5), onTimeout: () => true)) {
    lockEnabled = false;
    await store.setState('app_lock_enabled', '0');
  }

  at('settings');
  final look = parseAppearance(await store.state(appearanceKey));
  final calm = (await store.state(calmKey)) == '1';
  final showBook = (await store.state(bookShowKey)) != '0';
  final rotation = await loadRotationMode(store.state);
  // never waited for: without a screen Android does not answer
  unawaited(SystemOrientationLock().apply(rotation).catchError((Object _) {}));

  at('library');
  final libraryDir = await resolveLibraryDirectory();
  // Books stay in the bin (Settings -> Storage) for 30 days, then are deleted for good.
  try {
    await LibraryRepository(db, directory: libraryDir, inspector: PdfrxInspector()).purge(keep: binRetention).timeout(const Duration(seconds: 5));
  } catch (e) {
    debugPrint('Emptying the bin: $e'); // next time
  }

  at('screen');
  final scheduler = createReminderScheduler();
  unawaited(scheduler.clearPlannerReminders()); // the planner is gone, so nothing may ring for it

  runApp(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        syncedStoreProvider.overrideWithValue(store),
        authenticatorProvider.overrideWithValue(authenticator),
        appearanceProvider.overrideWith(() => AppearanceController(look)),
        calmProvider.overrideWith(() => CalmLook(calm)),
        bookShowProvider.overrideWith(() => BookShowController(enabled: showBook, atStart: true)),
        appLockProvider.overrideWith(
          () => AppLockController(
            authenticator: authenticator,
            startEnabled: lockEnabled,
            persistEnabled: (v) =>
                store.setState('app_lock_enabled', v ? '1' : '0'),
            password: password,
            persistPassword: (v) => store.setState('app_password', v ?? ''),
          ),
        ),
        rotationProvider.overrideWith(() => RotationController(rotation)),
        reminderSchedulerProvider.overrideWithValue(scheduler),
        libraryDirectoryProvider.overrideWithValue(libraryDir),
      ],
      child: const AuraaqApp(),
    ),
  );
}

Future<bool> _holdsData(File file) async => await file.exists() && await file.length() > 0;
