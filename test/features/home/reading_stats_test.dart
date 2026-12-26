import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:auraaq/data/local/app_database.dart';
import 'package:auraaq/features/library/data/library_repository.dart';
import 'package:auraaq/features/library/domain_day.dart';

import '../../helpers.dart';
import '../library/reader_settings_test.dart' show io;

void main() {
  test('dayKey pads', () => expect(dayKey(DateTime(2026, 3, 4)), '2026-03-04'));

  group('repository', () {
    test('a page counts once per day; time adds up', () async {
      var now = DateTime(2026, 11, 8, 9);
      final env = await TestEnv.create();
      addTearDown(env.db.close);
      final repo = LibraryRepository(env.db, directory: env.libraryDir, inspector: FakePdfInspector(), now: () => now);
      await repo.markPageRead('b1', 3);
      await repo.markPageRead('b1', 3);
      await repo.markPageRead('b1', 4);
      await repo.markPageRead('b2', 3);
      await repo.addReadingSeconds(15);
      await repo.addReadingSeconds(30);
      now = DateTime(2026, 11, 9, 23, 59);
      await repo.markPageRead('b1', 3); // same page, next day: counts again
      await repo.addReadingSeconds(0); // nothing
      final pages = [for (final r in await env.db.select(env.db.readPages).get()) r.day];
      expect((pages.where((d) => d == '2026-11-08').length, pages.where((d) => d == '2026-11-09').length), (3, 1));
      expect([for (final r in await env.db.select(env.db.readTime).get()) (r.day, r.seconds)], [('2026-11-08', 45)]);
    });
  });

  group('reader', () {
    testWidgets('a page counts as read after a few seconds on it, not when flipped past; time ticks while open', (t) async {
      t.view.physicalSize = const Size(411, 890);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final env = await TestEnv.create();
      addTearDown(env.db.close);
      late BookRow b;
      await t.runAsync(() async {
        final repo = LibraryRepository(env.db, directory: env.libraryDir, inspector: FakePdfInspector());
        b = (await repo.importPdf(await env.writePdf('x.pdf', 20))).book!;
      });
      await t.pumpWidget(env.app);
      await io(t);
      await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Library')));
      await openAllBooks(t);
      await io(t);
      await t.tap(find.byKey(Key('book-${b.id}')));
      await io(t);
      // quickly through pages 5 and 6, then rest on 7
      await t.tap(find.text('go to page 7'));
      await t.pump(const Duration(seconds: 1));
      await t.tap(find.text('tap right'));
      await t.pump(const Duration(seconds: 1));
      await t.tap(find.text('go to page 7'));
      await t.pump(const Duration(seconds: 5));
      await io(t, rounds: 4);
      final pages = (await t.runAsync(() => env.db.select(env.db.readPages).get()))!.map((r) => r.page).toSet();
      expect(pages, contains(7));
      expect(pages, isNot(contains(8)), reason: 'flipped past too fast');
      await t.pump(const Duration(seconds: 31));
      await io(t, rounds: 4);
      final secs = (await t.runAsync(() => env.db.select(env.db.readTime).get()))!.fold<int>(0, (a, r) => a + r.seconds);
      expect(secs, greaterThanOrEqualTo(30));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  });
}
