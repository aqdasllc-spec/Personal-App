import 'package:auraaq/data/local/app_database.dart';
import 'package:auraaq/features/library/data/library_repository.dart';
import 'package:auraaq/app/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import 'reader_settings_test.dart' show io;

Future<(TestEnv, Map<String, BookRow>)> openLibrary(WidgetTester t, {Size size = const Size(390, 844), double scale = 1, String? savedView, bool noCloud = false, Map<String, (int, int)> books = const {'Alpha': (10, 0), 'Beta_Guide': (200, 50), 'Gamma': (100, 100)}}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  final env = await TestEnv.create();
  addTearDown(env.db.close);
  if (noCloud) env.auth.cloudAvailable = false;
  if (noCloud) env.covers.bytes = null;
  final rows = <String, BookRow>{};
  await t.runAsync(() async {
    if (savedView != null) await env.store.setState('library_view', savedView);
    final lib = LibraryRepository(env.db, directory: env.libraryDir, inspector: FakePdfInspector());
    for (final e in books.entries) {
      final b = (await lib.importPdf(await env.writePdf('${e.key}.pdf', e.value.$1))).book!;
      if (e.value.$2 > 0) await lib.saveProgress(b.id, e.value.$2);
      rows[e.key] = b;
    }
  });
  await t.pumpWidget(env.app);
  await io(t);
  ProviderScope.containerOf(t.element(find.byType(Scaffold).first), listen: false).read(routerProvider).go(Routes.library);
  await io(t);
  return (env, rows);
}

Future<void> close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 5));
}

void main() {
  testWidgets('the book being read leads; it goes away while something narrows the list', (t) async {
    final (_, rows) = await openLibrary(t);
    expect(find.text('Page 50 of 200'), findsOneWidget, reason: 'the finished book and the unread one are not offered');
    expect(find.text('3 books'), findsOneWidget);
    await t.enterText(find.byKey(const Key('library-search')), 'gam');
    await io(t);
    expect(find.byKey(const Key('library-continue')), findsNothing);
    expect(find.text('1 book'), findsOneWidget);
    await t.tap(find.byTooltip('Clear search'));
    await io(t);
    await t.tap(find.byKey(const Key('library-continue')));
    await io(t);
    expect(find.text('PDF view page 50'), findsOneWidget);
    expect(rows.length, 3);
    await close(t);
  });

  testWidgets('covers or a list, each one tap away', (t) async {
    await openLibrary(t);
    expect(find.byKey(const Key('library-covers')), findsOneWidget);
    await t.tap(find.byTooltip('List'));
    await io(t);
    expect(find.byKey(const Key('library-covers')), findsNothing);
    expect(find.byKey(const Key('library-continue')), findsOneWidget);
    await close(t);
  });

  testWidgets('shelves: make one for a category, tick its books, open it, drag a book to another', (t) async {
    final (env, rows) = await openLibrary(t, savedView: 'shelf', noCloud: true, size: const Size(390, 1100));
    expect(find.text('Not on a shelf'), findsOneWidget);
    expect(find.textContaining('Make a shelf for each kind'), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('shelves-new')));
    await t.tap(find.byKey(const Key('shelves-new')));
    await io(t);
    await t.enterText(find.byType(TextField).last, 'Work');
    await t.tap(find.text('Create'));
    await io(t);
    expect(find.text('Books on Work'), findsOneWidget);
    await t.tap(find.byKey(Key('shelf-pick-${rows['Alpha']!.id}')));
    await t.tap(find.byKey(Key('shelf-pick-${rows['Gamma']!.id}')));
    await t.pump();
    await t.tap(find.byKey(const Key('shelf-pick-save')));
    await io(t);
    final work = (await t.runAsync(() => env.db.select(env.db.shelves).get()))!.single;
    Finder on(String shelf, String book) => find.descendant(of: find.byKey(Key('shelf-$shelf')), matching: find.byKey(Key('book-${rows[book]!.id}')));
    expect(on(work.id, 'Alpha'), findsOneWidget);
    expect(on(work.id, 'Gamma'), findsOneWidget);
    expect(on('none', 'Beta_Guide'), findsOneWidget);

    // drop Alpha on the other shelf
    await tapLibraryMenu(t, 'library-edit');
    await io(t);
    final from = t.getCenter(find.byKey(Key('drag-book-${rows['Alpha']!.id}'))), to = t.getCenter(find.byKey(const Key('shelf-title-none')));
    final g = await t.startGesture(from);
    await t.pump(const Duration(milliseconds: 50));
    await g.moveTo(Offset.lerp(from, to, .5)!);
    await t.pump(const Duration(milliseconds: 50));
    await g.moveTo(to);
    await t.pump(const Duration(milliseconds: 50));
    await g.up();
    await io(t);
    await t.tap(find.byKey(const Key('edit-done')));
    await io(t);
    expect(on('none', 'Alpha'), findsOneWidget);

    await t.tap(find.byKey(Key('shelf-title-${work.id}')));
    await io(t);
    expect(find.text('1 book'), findsOneWidget);
    expect(find.byKey(const Key('library-covers')), findsOneWidget);
    await close(t);
  });

  for (final (size, scale) in [(const Size(360, 740), 2.0), (const Size(390, 844), 1.5), (const Size(740, 360), 1.0), (const Size(1200, 800), 1.0)]) {
    testWidgets('fits ${size.width.round()} wide at $scale text, as covers and as a list', (t) async {
      await openLibrary(t, size: size, scale: scale, books: {'A_very_long_title_about_fire_safety_engineering_in_tall_buildings': (300, 20), for (var i = 0; i < 9; i++) 'Book_$i': (40 + i, i * 5)});
      expect(t.takeException(), isNull);
      await t.scrollUntilVisible(find.byTooltip('List'), 80, scrollable: find.descendant(of: find.byKey(const Key('library-covers')), matching: find.byType(Scrollable)).first);
      await io(t);
      await t.tap(find.byTooltip('List'));
      await io(t);
      expect(t.takeException(), isNull);
      await t.tap(find.byTooltip('Shelves'));
      await io(t);
      expect(find.byKey(const Key('library-shelves')), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.byKey(const Key('library-more')));
      await io(t);
      expect(t.takeException(), isNull);
      await close(t);
    });
  }
}
