import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:auraaq/features/vault/data/vault_crypto.dart';
import 'package:auraaq/features/vault/data/vault_ports.dart';
import 'package:auraaq/features/vault/data/vault_service.dart';
import 'package:auraaq/features/vault/domain/paper.dart';

import '../../helpers.dart';
import '../library/reader_settings_test.dart' show io;

const vaultPass = 'green lamp over water';
final vaultToday = DateTime(2026, 12, 23, 10);

Incoming pdfPages(int n, [String name = 'scan.pdf']) => Incoming(name, Uint8List.fromList('%PDF-fake pages=$n'.codeUnits));
Incoming picture([String name = 'IMG_1.jpg']) => Incoming(name, Uint8List.fromList('photo'.codeUnits));

/// (name, kind, end date, pages, words inside)
typedef Sample = (String, PaperKind, DateTime?, int, String);
final samplePapers = <Sample>[
  ('Passport', PaperKind.passport, DateTime(2027, 5, 14), 1, 'Passport No SAMPLE736'),
  ('National ID card', PaperKind.nationalId, DateTime(2031, 7, 25), 2, ''),
  ('Driving licence', PaperKind.licence, DateTime(2027, 10, 12), 1, ''),
  ('Domicile certificate', PaperKind.domicile, null, 1, ''),
  ('English test result', PaperKind.languageTest, DateTime(2026, 11, 3), 1, ''),
  ('Fire safety training', PaperKind.training, DateTime(2027, 1, 20), 1, ''),
  ('Engineer registration', PaperKind.registration, DateTime(2027, 6, 30), 1, ''),
  ('Degree certificate', PaperKind.degree, null, 2, 'Bachelor of Engineering'),
  ('Transcript', PaperKind.transcript, null, 3, 'Engineering drawing'),
  ('CV, site engineer', PaperKind.cv, null, 2, ''),
  ('Cover letter', PaperKind.coverLetter, null, 1, ''),
  ('Experience letter', PaperKind.experience, null, 1, 'worked as site engineer'),
  ('Vehicle insurance', PaperKind.insurance, DateTime(2027, 1, 5), 1, ''),
];

/// An environment whose vault exists (locked), optionally with papers.
Future<TestEnv> vaultEnv(WidgetTester t, {List<Sample> papers = const [], bool fingerprint = false}) async => (await t.runAsync(() => _vaultEnv(papers, fingerprint)))!;

Future<TestEnv> _vaultEnv(List<Sample> papers, bool fingerprint) async {
  final env = await TestEnv.create();
  env.vaultNow = () => vaultToday;
  final s = vaultServiceOf(env);
  await s.commit(await s.prepare(vaultPass), fingerprint: fingerprint);
  for (final (i, (name, kind, ends, pages, words)) in papers.indexed) {
    final f = await s.addFile(Uint8List.fromList('%PDF-fake pages=$pages'.codeUnits), isPdf: true, pages: pages);
    await s.save(
      Paper(
        id: 'p$i',
        name: name,
        kind: kind,
        section: kind.section,
        addedAt: vaultToday,
        expires: ends,
        number: kind == PaperKind.passport ? 'SAMPLE736' : '',
        files: [f],
        lines: [if (words.isNotEmpty) PaperLine(0, words, const [.1, .7, .6, .8])],
      ),
      shownName: false,
    );
  }
  return env;
}

VaultService vaultServiceOf(TestEnv env) => VaultService(
  env.db,
  env.vaultKeys,
  dir: env.vaultDir,
  readState: env.store.state,
  writeState: env.store.setState,
  crypto: const VaultCrypto(VaultKdf(memoryKiB: 64, iterations: 1, isolate: false)),
  now: () => env.vaultNow(),
);

Future<void> openTab(WidgetTester t, String tab) async {
  await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)));
  await io(t);
}

Future<void> startVault(WidgetTester t, TestEnv env, {Size size = const Size(411, 890), Widget? app}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  addTearDown(env.db.close);
  await t.pumpWidget(app ?? env.app);
  await io(t);
  await openTab(t, 'Vault');
}

Future<void> unlock(WidgetTester t, [String pass = vaultPass]) async {
  await t.enterText(find.byKey(const Key('vault-pass-field')), pass);
  await tapKey(t, 'vault-open');
}

Future<void> tapKey(WidgetTester t, String key) async {
  final f = find.byKey(Key(key));
  if (f.evaluate().isEmpty) {
    // further down a long page
    await t.scrollUntilVisible(f, 300, scrollable: find.byType(Scrollable).hitTestable().first);
  }
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await io(t);
}

Future<void> endApp(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(minutes: 6));
}

/// Leaves the app or comes back, through the steps the phone goes through.
void away(WidgetTester t) {
  for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
    t.binding.handleAppLifecycleStateChanged(s);
  }
}

void backAgain(WidgetTester t) {
  for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
    t.binding.handleAppLifecycleStateChanged(s);
  }
}

/// To the top of the vault, where the counts are.
Future<void> toTop(WidgetTester t) async {
  // a slow computer may still be saving
  for (var i = 0; i < 40 && find.byKey(const Key('vault-list')).evaluate().isEmpty; i++) {
    await io(t);
  }
  await t.drag(find.byKey(const Key('vault-list')), const Offset(0, 20000));
  await io(t);
}

/// Waits (up to about 4 seconds) for work done on another thread, such as making a PDF.
Future<void> until(WidgetTester t, bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await io(t, rounds: 2);
  }
}
