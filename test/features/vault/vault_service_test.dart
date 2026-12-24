import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:auraaq/data/local/app_database.dart';
import 'package:auraaq/features/security/key_service.dart';
import 'package:auraaq/features/vault/data/vault_crypto.dart';
import 'package:auraaq/features/vault/data/vault_service.dart';
import 'package:auraaq/features/vault/domain/paper.dart';

const fastKdf = VaultKdf(memoryKiB: 64, iterations: 1, isolate: false);

void main() {
  late AppDatabase db;
  late InMemoryKeyStore keys;
  late Directory dir;
  late Map<String, String> state;
  late DateTime now;
  VaultService make() => VaultService(db, keys, dir: dir, readState: (k) async => state[k], writeState: (k, v) async => state[k] = v, crypto: const VaultCrypto(fastKdf), now: () => now);
  late VaultService v;
  late String code;
  const pass = 'green lamp over water';

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    keys = InMemoryKeyStore();
    dir = Directory.systemTemp.createTempSync('vault');
    state = {};
    now = DateTime(2026, 12, 23, 10);
    v = make();
    final d = await v.prepare(pass);
    expect(await v.exists(), isFalse, reason: 'nothing is kept until the code is confirmed');
    code = d.recoveryCode;
    await v.commit(d, fingerprint: true);
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Paper p(PaperFile f) => Paper(id: 'p1', name: 'Secret passport', kind: PaperKind.passport, section: VaultSection.id, addedAt: now, number: 'AB1234567', expires: DateTime(2027, 5, 14), files: [f]);

  test('nothing readable is stored: not on disk, not in the database, not in the header', () async {
    final f = await v.addFile(Uint8List.fromList(utf8.encode('PAGE-CONTENT' * 9000)), isPdf: false, pages: 1);
    await v.save(p(f), shownName: false);
    final row = await db.select(db.vaultPapers).getSingle();
    final stored = [row.sealed, for (final x in dir.listSync().whereType<File>()) x.readAsBytesSync(), utf8.encode(state.toString())].map((b) => latin1.decode(b)).join();
    for (final secret in ['PAGE-CONTENT', 'Secret passport', 'AB1234567', pass, code]) {
      expect(stored, isNot(contains(secret)));
    }
    expect((row.expiresDay, row.leadDays, row.shownName), (20270514, '183,91,30', null));
    expect(utf8.decode(await v.readFile(f)), startsWith('PAGE-CONTENT'));
  });

  test('locking forgets the key; passphrase, code (typed loosely) and fingerprint key each open it', () async {
    final f = await v.addFile(Uint8List(10), isPdf: false, pages: 1);
    await v.save(p(f), shownName: false);
    v.lock();
    expect(v.isOpen, isFalse);
    await expectLater(v.load(), throwsA(isA<VaultLockedException>()));
    await expectLater(v.readFile(f), throwsA(isA<VaultLockedException>()));
    await v.openWithPassphrase(pass);
    expect((await v.load()).$1.single.name, 'Secret passport');
    v.lock();
    await v.openWithRecoveryCode(RecoveryCode.groups(code).join(' - ').toLowerCase());
    expect((await v.load()).$1, hasLength(1));
    v.lock();
    expect(await v.openWithDeviceKey(), isTrue);
    expect((await v.load()).$1, hasLength(1));
  });

  test('five wrong tries mean a wait of 30 minutes, also after restarting the app; papers stay', () async {
    v.lock();
    for (var i = 0; i < 5; i++) {
      await expectLater(v.openWithPassphrase('wrong $i'), throwsA(isA<WrongSecretException>()));
    }
    v = make();
    await expectLater(v.openWithPassphrase(pass), throwsA(isA<VaultWaitException>()));
    await expectLater(v.openWithRecoveryCode(code), throwsA(isA<VaultWaitException>()));
    now = now.add(const Duration(minutes: 31));
    await expectLater(v.openWithPassphrase('wrong again'), throwsA(isA<WrongSecretException>()), reason: 'fresh tries after the wait');
    await v.openWithPassphrase(pass);
    expect(await v.waitingUntil(), isNull);
  });

  test('a new passphrase replaces the old one; a new code replaces the old code', () async {
    await v.changePassphrase('another long phrase here');
    final (next, wrap) = await v.newRecovery();
    await v.saveRecovery(wrap);
    v.lock();
    await expectLater(v.openWithPassphrase(pass), throwsA(isA<WrongSecretException>()));
    await expectLater(v.openWithRecoveryCode(code), throwsA(isA<WrongSecretException>()));
    await v.openWithPassphrase('another long phrase here');
    v.lock();
    await v.openWithRecoveryCode(next);
    expect(v.isOpen, isTrue);
  });

  test('a changed or swapped page is refused, and a damaged paper is counted, not hidden', () async {
    final a = await v.addFile(Uint8List.fromList([1, 2, 3]), isPdf: false, pages: 1), b = await v.addFile(Uint8List.fromList([4, 5, 6]), isPdf: false, pages: 1);
    File('${dir.path}/${a.id}.fv').copySync('${dir.path}/${b.id}.fv');
    await expectLater(v.readFile(b), throwsA(isA<DamagedVaultException>()));
    await v.save(p(a), shownName: false);
    await db.customStatement("UPDATE vault_papers SET sealed = x'0102'");
    final (papers, damaged) = await v.load();
    expect((papers.length, damaged), (0, 1));
  });

  test('a fingerprint key from another vault is not used', () async {
    keys.map[VaultService.deviceKey] = base64Encode(List.filled(32, 7));
    v.lock();
    expect(await v.openWithDeviceKey(), isFalse);
    expect(v.isOpen, isFalse);
  });

  test('deleting for good removes the row and the pages', () async {
    final f = await v.addFile(Uint8List(5), isPdf: false, pages: 1);
    await v.save(p(f), shownName: false);
    await v.deleteForever(p(f));
    expect(dir.listSync(), isEmpty);
    expect(await v.count(), 0);
  });

  test('recovery codes have no look-alikes; passphrase advice', () {
    expect(code, matches(RegExp(r'^[0-9A-HJKMNP-TV-Z]{24}$')));
    expect(RecoveryCode.normalise('o0il-1'), '00111');
    expect(strengthOf('short'), PassStrength.short);
    expect(strengthOf('12345678901234'), PassStrength.weak);
    expect(strengthOf('password123'), PassStrength.weak);
    expect(strengthOf(pass).ok, isTrue);
  });
}
