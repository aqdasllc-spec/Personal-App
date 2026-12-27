import 'package:auraaq/app/book_show.dart';
import 'package:auraaq/app/router.dart';
import 'package:auraaq/design_system/book_painter.dart';
import 'package:auraaq/design_system/tokens.dart';
import 'package:auraaq/features/library/data/library_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../features/library/reader_settings_test.dart' show io;
import '../helpers.dart';

final _book = find.byKey(const Key('book-show'));

ProviderContainer _of(WidgetTester t) => ProviderScope.containerOf(t.element(find.byType(BookStage)), listen: false);

Future<TestEnv> _env(WidgetTester t, {bool atStart = true}) async {
  t.view.physicalSize = const Size(411, 890);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final env = await TestEnv.create();
  addTearDown(env.db.close);
  env
    ..bookAnimation = true
    ..bookAnimationAtStart = atStart;
  return env;
}

Future<void> _end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 5));
}

void main() {
  testWidgets('the app opens with the book, then the page turns to Home; about two seconds in all', (t) async {
    final env = await _env(t);
    await t.pumpWidget(env.app);
    expect(_book, findsOneWidget, reason: 'from the very first frame');
    await t.pump(const Duration(milliseconds: 1550));
    expect(_of(t).read(bookShowProvider)!.turning, isFalse);
    await t.pump(const Duration(milliseconds: 150));
    await t.pump();
    expect(_of(t).read(bookShowProvider)!.turning, isTrue);
    await t.pump(const Duration(milliseconds: 300));
    expect(_book, findsOneWidget);
    await t.pump(const Duration(milliseconds: 300));
    await t.pump();
    expect(_book, findsNothing);
    expect(find.byKey(const Key('quran-open')).hitTestable(), findsOneWidget);
    await _end(t);
  });

  testWidgets('the seal in the middle of the bar opens the Quran as a book; it rises out of the bar first', (t) async {
    final env = await _env(t, atStart: false);
    await t.pumpWidget(env.app);
    await t.pump(const Duration(milliseconds: 100));
    final bar = t.getRect(find.byType(NavigationBar)), rest = t.getRect(find.byKey(const Key('quran-open')));
    expect(bar.contains(rest.topLeft) && bar.contains(rest.bottomRight), isTrue, reason: 'it rests inside the bar');
    await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Quran'))); // its word does the same
    await t.pump();
    expect(_of(t).read(bookShowProvider), isNull, reason: 'it rises first');
    await t.pump(const Duration(milliseconds: 350));
    await t.pump();
    expect(_of(t).read(bookShowProvider)!.moment, BookMoment.quran);
    for (var i = 0; i < 14; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(_book, findsNothing);
    expect(find.byKey(const Key('quran-title')).hitTestable(), findsOneWidget);
    await _end(t);
  });

  testWidgets('a tap skips it; with animations off in the phone it is not shown', (t) async {
    final env = await _env(t);
    await t.pumpWidget(env.app);
    await t.pump(const Duration(milliseconds: 200));
    await t.tapAt(const Offset(200, 400));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    await t.pump();
    expect(_book, findsNothing);
    await _end(t);

    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    final env2 = await _env(t);
    await t.pumpWidget(env2.app);
    await t.pump();
    expect(_book, findsNothing);
    await _end(t);
  });

  testWidgets('opening a book shows its title; reading its last page closes it, once, and leads Home', (t) async {
    final env = await _env(t, atStart: false);
    late String id;
    await t.runAsync(() async {
      final repo = LibraryRepository(env.db, directory: env.libraryDir, inspector: FakePdfInspector());
      id = (await repo.importPdf(await env.writePdf('Garden notes.pdf', 8))).book!.id;
    });
    await t.pumpWidget(env.app);
    await io(t);
    expect(_book, findsNothing);
    await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Library')));
    await openAllBooks(t);
    await io(t);
    await t.tap(find.byKey(Key('book-$id')));
    await t.pump();
    await t.pump();
    expect(_of(t).read(bookShowProvider)?.moment, BookMoment.book);
    expect(_of(t).read(bookShowProvider)?.title, 'Garden notes');
    await io(t);
    expect(_book, findsNothing);

    Future<void> page(int p) async {
      await t.tap(find.text('go to page $p'));
      await io(t);
    }

    await page(8);
    await t.pump(const Duration(seconds: 5));
    await io(t);
    expect(_book, findsNothing, reason: 'a jump to the end is not reading');
    await page(7);
    await page(8);
    expect(_book, findsNothing, reason: 'the last page is still being read');
    await t.pump(const Duration(seconds: 5));
    await io(t, rounds: 14);
    expect(find.text('Finished'), findsOneWidget);
    expect(find.text('8 pages'), findsOneWidget);
    await t.tap(find.byKey(const Key('finished-home')));
    await io(t);
    expect(_book, findsNothing);
    expect(_of(t).read(routerProvider).routerDelegate.currentConfiguration.uri.path, Routes.home);
    expect(await t.runAsync(() => env.store.state('finished:$id')), '1');
    await _end(t);
  });

  testWidgets('it can be switched off in Settings', (t) async {
    final env = await _env(t, atStart: false);
    await t.pumpWidget(env.app);
    await io(t);
    await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Settings')));
    await io(t);
    await openSettingsPart(t, 'appearance');
    await t.scrollUntilVisible(find.byKey(const Key('book-animation')), 200, scrollable: find.byType(Scrollable).hitTestable().first);
    await t.ensureVisible(find.byKey(const Key('book-animation')));
    await io(t);
    await t.tap(find.byKey(const Key('book-animation')));
    await io(t);
    expect(await t.runAsync(() => env.store.state(bookShowKey)), '0');
    _of(t).read(bookShowProvider.notifier).play(BookMoment.book, title: 'x');
    await t.pump();
    expect(_book, findsNothing);
    await _end(t);
  });

  testWidgets('every scheme, light and dark, draws at every moment and size', (t) async {
    for (final size in const [Size(320, 480), Size(411, 890), Size(1280, 720)]) {
      for (final p in AppPalette.values) {
        for (var i = 0; i <= 10; i++) {
          await t.pumpWidget(Center(child: CustomPaint(size: size, painter: BookPainter(t: i / 10, palette: p, dark: i.isEven, bg: const Color(0xFFF5F6F1), into: i / 10))));
          expect(t.takeException(), isNull);
        }
      }
    }
  });
}
