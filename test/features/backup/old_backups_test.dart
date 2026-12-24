import 'dart:convert';
import 'dart:io';

import 'package:auraaq/data/local/app_database.dart';
import 'package:auraaq/features/backup/backup_service.dart';
import 'package:auraaq/features/security/key_service.dart';
import 'package:auraaq/features/vault/data/vault_backup.dart';
import 'package:auraaq/features/vault/data/vault_crypto.dart';
import 'package:auraaq/features/vault/data/vault_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'backup_service_test.dart' show Device;

/// The files in test/fixtures were written by the last version that was called Folio inside (1.2.1).
void main() {
  for (final (name, password) in [('old-plain.folio', null), ('old-encrypted.folio', 'hunter22!')]) {
    test('a backup made before the new name still restores: $name', () async {
      final d = await Device.create();
      addTearDown(d.close);
      final svc = BackupService(d.env.db, d.env.store, libraryDir: d.libDir, scratch: Directory.systemTemp.createTempSync('oldbk'));
      final r = await svc.restore('test/fixtures/$name', password: password);
      expect((r.tasks, r.books), (1, 1));
      expect((await d.planner.tasks()).single.title, 'From the old app');
    });
  }

  test('a vault backup made before the new name restores and opens with its passphrase', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final state = <String, String>{};
    final v = VaultService(
      db,
      InMemoryKeyStore(),
      dir: Directory.systemTemp.createTempSync('oldvault'),
      readState: (k) async => state[k],
      writeState: (k, x) async => state[k] = x,
      crypto: const VaultCrypto(VaultKdf(memoryKiB: 64, iterations: 1, isolate: false)),
      now: () => DateTime(2026, 12, 24),
    );
    expect(await VaultBackup(db, v).restore(File('test/fixtures/old-vault.foliovault')), 1);
    await expectLater(v.openWithPassphrase('something else entirely'), throwsA(isA<WrongSecretException>()));
    await v.openWithPassphrase('green lamp over water');
    final paper = (await v.load()).$1.single;
    expect(paper.name, 'Old sample paper');
    expect(utf8.decode(await v.readFile(paper.files.single)), 'OLD PAGE');
  });
}
