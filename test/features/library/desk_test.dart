import 'package:auraaq/app/router.dart';
import 'package:auraaq/data/local/app_database.dart';
import 'package:auraaq/features/library/application/desk.dart';
import 'package:auraaq/features/library/domain_desk.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'library_look_test.dart' show close, openLibrary;
import 'library_ui_test.dart' show io;

BookRow _b(String id, {int page = 0, int? opened, int pages = 100}) => BookRow(id: id, title: id, author: '', fileName: '', pageCount: pages, sizeBytes: 0, sha256: '', favorite: 0, cloudState: 'local', textState: 'unknown', sortPos: 0, tags: '[]', lastPage: page, lastOpenedAt: opened, addedAt: 0);
List<String> _ids(List<BookRow> l) => [for (final b in l) b.id];

ProviderContainer _of(WidgetTester t) => ProviderScope.containerOf(t.element(find.byType(Scaffold).first), listen: false);

Future<void> _desk(WidgetTester t) async {
  _of(t).read(routerProvider).go(Routes.library);
  await io(t);
}

void main() {
  test('the book opened last lies open, the others wait in line, finished ones stand apart', () {
    final books = [_b('new'), _b('a', page: 10, opened: 5), _b('b', page: 20, opened: 9), _b('done', page: 100, opened: 20)];
    var d = deskOf(books, const DeskState());
    expect(d.open?.id, 'b');
    expect(_ids(d.next), ['a']);
    expect(_ids(d.finished), ['done']);
    d = deskOf(books, const DeskState(queue: ['new', 'done', 'gone', 'b']));
    expect(d.open?.id, 'b');
    expect(_ids(d.next), ['new', 'a'], reason: 'finished and removed books leave the line');
    // nothing begun: the first in line is offered
    expect(deskOf([_b('x'), _b('y')], const DeskState(queue: ['y', 'x'])).open?.id, 'y');
    expect(deskOf([_b('x')], const DeskState()).open, isNull);
  });

  test('a book taken off the desk stays off until it is opened again', () {
    const off = DeskState(off: {'a': 5});
    expect(deskOf([_b('a', page: 3, opened: 5)], off).open, isNull);
    expect(deskOf([_b('a', page: 4, opened: 6)], off).open?.id, 'a');
    final back = DeskState.decode(const DeskState(queue: ['q'], off: {'a': 5}).encode());
    expect(back.queue, ['q']);
    expect(back.off, {'a': 5});
    expect(DeskState.decode('nonsense').queue, isEmpty);
  });

  testWidgets('read on opens the book at its page; its two pages lie open', (t) async {
    await openLibrary(t);
    await _desk(t);
    expect(find.text('Open at page 50 of 200'), findsOneWidget);
    expect(find.byKey(const ValueKey('page-50')), findsOneWidget);
    expect(find.byKey(const ValueKey('page-51')), findsOneWidget);
    await t.tap(find.byKey(const Key('desk-read')));
    await io(t);
    expect(find.text('PDF view page 50'), findsOneWidget);
    await close(t);
  });

  testWidgets('put books on the desk from all books, arrange them, take one off; it is remembered', (t) async {
    final (env, rows) = await openLibrary(t, books: const {'Alpha': (10, 0), 'Beta': (200, 50), 'Gamma': (90, 0), 'Delta': (100, 100)});
    final a = rows['Alpha']!.id, g = rows['Gamma']!.id;
    expect(find.byKey(Key('desk-${rows['Delta']!.id}')), findsNothing, reason: 'finished');
    await t.tap(find.byKey(Key('desk-$a')));
    await io(t);
    await t.tap(find.byKey(Key('desk-$g')));
    await io(t);
    await t.tap(find.byKey(const Key('books-back')));
    await io(t);
    expect(_ids(_of(t).read(deskViewProvider).next), [a, g]);
    expect(find.text('1 book'), findsOneWidget, reason: 'finished');

    await t.ensureVisible(find.byKey(const Key('desk-arrange')));
    await t.tap(find.byKey(const Key('desk-arrange')));
    await io(t);
    final handles = find.descendant(of: find.byKey(const Key('desk-arrange-list')), matching: find.byIcon(Icons.drag_handle));
    final gesture = await t.startGesture(t.getCenter(handles.at(1)));
    await t.pump(const Duration(milliseconds: 50));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(0, -18));
      await t.pump(const Duration(milliseconds: 60));
    }
    await gesture.up();
    await io(t);
    expect(_ids(_of(t).read(deskViewProvider).next), [g, a]);
    await t.tap(find.byKey(Key('desk-off-$a')));
    await io(t);
    expect(_ids(_of(t).read(deskViewProvider).next), [g]);
    expect(DeskState.decode(await t.runAsync<String?>(() => env.store.state(deskKey))).queue, [g]);
    await close(t);
  });

  testWidgets('new books land on the desk; search is one tap away and is cleared on the way back', (t) async {
    final (env, _) = await openLibrary(t, books: const {});
    await _desk(t);
    expect(find.text('Your library is empty'), findsOneWidget);
    env.picked = [(await t.runAsync<String>(() => env.writePdf('Fresh.pdf', 12)))!];
    await t.tap(find.byKey(const Key('library-add')));
    await io(t);
    expect(find.text('Fresh'), findsWidgets);
    expect(find.text('12 pages, not started'), findsOneWidget);
    await t.tap(find.byKey(const Key('desk-search')));
    await io(t);
    await t.enterText(find.byKey(const Key('library-search')), 'zzz');
    await io(t);
    expect(find.text('Nothing here'), findsOneWidget);
    await t.tap(find.byKey(const Key('books-back')));
    await io(t);
    await t.tap(find.byKey(const Key('desk-all')));
    await io(t);
    expect(find.text('1 book'), findsOneWidget);
    await close(t);
  });

  for (final (size, scale) in [(const Size(360, 740), 2.0), (const Size(740, 340), 1.3), (const Size(1200, 800), 1.0)]) {
    testWidgets('the desk fits ${size.width.round()} wide at $scale text', (t) async {
      await openLibrary(t, size: size, scale: scale, books: {'A_very_long_title_about_fire_safety_engineering_in_tall_buildings': (300, 20), 'اوراق_کی_کتاب': (90, 3), for (var i = 1; i < 7; i++) 'Book_$i': (40, i.isEven ? 40 : 5)});
      await _desk(t);
      expect(t.takeException(), isNull);
      await t.drag(find.byKey(const Key('desk')), const Offset(0, -1500));
      await io(t);
      expect(find.byKey(const Key('desk-finished')), findsOneWidget);
      expect(t.takeException(), isNull);
      await close(t);
    });
  }
}
