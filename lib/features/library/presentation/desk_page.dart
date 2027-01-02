import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../data/local/app_database.dart';
import '../../../design_system/tokens.dart';
import '../application/desk.dart';
import '../application/library_controller.dart';
import 'book_importer.dart';
import 'book_peek.dart';
import 'book_visuals.dart';
import 'library_covers.dart';
import 'library_page.dart' show showBookSheet;

/// The desk's own colours: light oak by day, dark walnut by night; night blue in the night theme.
class _Wood {
  const _Wood(this.light, this.mid, this.deep, this.ink, this.muted, this.edge);
  final Color light, mid, deep, ink, muted, edge;
  static _Wood of(BuildContext c) => AppPalette.isCalm
      ? const _Wood(Color(0xFF151517), Color(0xFF0B0B0C), Color(0xFF000000), Color(0xFFF4F4F2), Color(0xFF9B9BA0), Color(0xFF2C2C30))
      : AppPalette.active == AppPalette.midnight
      ? Theme.of(c).brightness == Brightness.dark
            ? const _Wood(Color(0xFF1C3252), Color(0xFF13233E), Color(0xFF0A1122), Color(0xFFF6F8FF), Color(0xFFB9C5DB), Color(0xFF35507A))
            : const _Wood(Color(0xFFE6EDF8), Color(0xFFD6E0F0), Color(0xFFC5D1E6), Color(0xFF111B2E), Color(0xFF3F4C66), Color(0xFF6F87B0))
      : Theme.of(c).brightness == Brightness.dark
      ? const _Wood(Color(0xFF46311F), Color(0xFF33231A), Color(0xFF241811), Color(0xFFF6EBD8), Color(0xFFD9C6A6), Color(0xFF6A4B30))
      : const _Wood(Color(0xFFE8CDA3), Color(0xFFD9B98A), Color(0xFFC9A472), Color(0xFF1E2A22), Color(0xFF4A3820), Color(0xFF8B5A28));
}

/// The Library: a desk. The book being read lies open at its page, the next ones are in line beside it, the finished
/// ones stand at the back.
class DeskPage extends ConsumerStatefulWidget {
  const DeskPage({super.key});
  @override
  ConsumerState<DeskPage> createState() => _DeskPageState();
}

class _DeskPageState extends ConsumerState<DeskPage> with BookImporter {
  @override
  void onImported(List<String> ids) => ref.read(deskProvider.notifier).put(ids.take(6)); // so that they are seen where they were added

  void _open(BookRow b) => context.push('${Routes.library}/read/${b.id}');
  void _all({bool find = false}) => context.go('${Routes.library}/all${find ? '?find=1' : ''}');

  @override
  Widget build(BuildContext context) {
    final w = _Wood.of(context), c = context.colors, t = Theme.of(context).textTheme;
    final books = ref.watch(booksProvider), desk = ref.watch(deskViewProvider);
    final empty = books.hasValue && books.value!.isEmpty;
    Widget heading(String s, [Widget? end]) => Padding(
      padding: const EdgeInsets.fromLTRB(20, Space.s12, Space.s12, 0),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(child: Semantics(header: true, child: Text(s, style: t.titleLarge?.copyWith(fontFamily: Faces.title, color: w.ink)))),
            ?end,
          ],
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(begin: const Alignment(-.6, -1), end: const Alignment(.6, 1), stops: const [0, .55, 1], colors: [w.light, w.mid, w.deep])),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                key: const Key('desk'),
                padding: const EdgeInsets.only(top: Space.s16, bottom: Space.s32),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, Space.s16, Space.s12),
                    child: Row(
                      children: [
                        Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text('Library', style: t.displaySmall?.copyWith(color: w.ink)))),
                        // in words where they fit: this is the way to everything that is not on the desk
                        if (MediaQuery.textScalerOf(context).scale(10) > 12.5 || MediaQuery.sizeOf(context).width < 350)
                          IconButton(key: const Key('desk-all'), tooltip: 'All books', color: w.ink, onPressed: _all, icon: const Icon(Icons.menu_book_outlined))
                        else
                          TextButton(key: const Key('desk-all'), style: TextButton.styleFrom(foregroundColor: w.ink), onPressed: _all, child: const Text('All books')),
                        IconButton(key: const Key('desk-search'), tooltip: 'Search', color: w.ink, onPressed: () => _all(find: true), icon: const Icon(Icons.search)),
                        importing
                            ? Padding(padding: const EdgeInsets.all(Space.s12), child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2, color: w.ink, semanticsLabel: 'Adding books')))
                            : IconButton.filled(key: const Key('library-add'), tooltip: 'Add PDFs', onPressed: importFiles, icon: const Icon(Icons.add)),
                      ],
                    ),
                  ),
                  if (books.hasError)
                    Padding(padding: const EdgeInsets.all(20), child: Text('Your books could not be loaded: ${books.error}', style: t.bodyLarge?.copyWith(color: w.ink)))
                  else if (books.hasValue) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Space.s16),
                      child: _OpenBook(book: desk.open, onOpen: desk.open == null ? null : () => _open(desk.open!), onMore: desk.open == null ? null : () => showBookSheet(context, desk.open!, onOpen: () => _open(desk.open!))),
                    ),
                    if (desk.open case final b?)
                      _Under(book: b, wood: w, onOpen: () => _open(b))
                    else
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, Space.s16, 20, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(empty ? 'Your library is empty' : 'Nothing open on your desk', style: t.titleLarge?.copyWith(fontFamily: Faces.title, color: w.ink)),
                            const SizedBox(height: Space.s4),
                            Text(
                              empty ? 'Add PDFs from your phone. Auraaq keeps its own copy; your files are never changed.' : 'Choose a book to read. It will lie here, open at your page.',
                              style: t.bodyMedium?.copyWith(color: w.muted),
                            ),
                            const SizedBox(height: Space.s12),
                            FilledButton(key: const Key('desk-start'), onPressed: empty ? importFiles : _all, child: Text(empty ? 'Add PDFs' : 'Choose a book')),
                          ],
                        ),
                      ),
                    if (!empty && (desk.open != null || desk.next.isNotEmpty)) ...[
                      heading(
                        'Read next',
                        desk.next.length < 2 ? null : TextButton(key: const Key('desk-arrange'), style: TextButton.styleFrom(foregroundColor: w.ink), onPressed: _arrange, child: const Text('Arrange')),
                      ),
                      _line(desk.next, w),
                    ],
                    if (desk.finished.isNotEmpty) ...[
                      heading('Finished', Padding(padding: const EdgeInsets.only(right: Space.s8), child: Text('${desk.finished.length} ${desk.finished.length == 1 ? 'book' : 'books'}', style: t.bodyMedium?.copyWith(color: w.muted)))),
                      _Spines(books: desk.finished, edge: w.edge, onOpen: _open),
                    ],
                  ] else
                    Padding(padding: const EdgeInsets.all(Space.s48), child: Center(child: CircularProgressIndicator(color: c.accent))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const _coverW = 104.0;

  /// The next books, numbered; press and drag one to another place.
  Widget _line(List<BookRow> next, _Wood w) => SizedBox(
    height: _coverW * BookFace.ratio + 32,
    child: ReorderableListView.builder(
      key: const Key('desk-next'),
      scrollDirection: Axis.horizontal,
      primary: false,
      padding: const EdgeInsets.fromLTRB(20, Space.s8, 20, Space.s8),
      buildDefaultDragHandles: false,
      proxyDecorator: (child, _, _) => Material(color: Colors.transparent, child: Transform.scale(scale: 1.05, child: child)),
      onReorderItem: _move,
      itemCount: next.length,
      footer: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Align(
          alignment: Alignment.topLeft,
          child: Semantics(
            button: true,
            label: 'Put a book on your desk',
            excludeSemantics: true,
            child: InkWell(
              key: const Key('desk-add'),
              borderRadius: BorderRadius.circular(8),
              onTap: _all,
              child: Container(
                width: _coverW * .8,
                height: _coverW * BookFace.ratio,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: w.muted.withValues(alpha: .55), width: 1.5)),
                child: Icon(Icons.add, color: w.ink),
              ),
            ),
          ),
        ),
      ),
      itemBuilder: (context, i) {
        final b = next[i];
        return ReorderableDelayedDragStartListener(
          key: ValueKey(b.id),
          index: i,
          child: Padding(
            padding: const EdgeInsets.only(right: Space.s16),
            child: Semantics(
              button: true,
              label: '${i + 1}. ${bookLabel(b)}',
              excludeSemantics: true,
              onTap: () => _open(b),
              child: GestureDetector(
                key: Key('book-${b.id}'),
                onTap: () => _open(b),
                child: SizedBox(
                  width: _coverW + 8,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(top: 6, left: 0, child: Transform.rotate(angle: const [-.035, .02, .045, -.015][i % 4], child: BookFace(book: b, width: _coverW))),
                      Positioned(
                        top: -2,
                        right: -2,
                        child: Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(color: Color(0xFFFFFDF6), shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 4, offset: Offset(0, 1))]),
                          child: Text('${i + 1}', textScaler: TextScaler.noScaling, style: const TextStyle(color: Color(0xFF1E2A22), fontSize: 13, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );

  void _move(int from, int to) {
    final ids = [for (final b in ref.read(deskViewProvider).next) b.id];
    ids.insert(to, ids.removeAt(from));
    ref.read(deskProvider.notifier).arrange(ids);
  }

  Future<void> _arrange() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => Consumer(
      builder: (context, ref, _) {
        final next = ref.watch(deskViewProvider).next, c = context.colors, t = Theme.of(context).textTheme;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .7),
            child: ReorderableListView.builder(
              key: const Key('desk-arrange-list'),
              shrinkWrap: true,
              buildDefaultDragHandles: false,
              onReorderItem: _move,
              header: Padding(padding: const EdgeInsets.fromLTRB(Space.s16, 0, Space.s16, Space.s8), child: Text('Read next', style: t.titleLarge?.copyWith(fontFamily: Faces.title))),
              itemCount: next.length,
              itemBuilder: (context, i) => ListTile(
                key: ValueKey(next[i].id),
                contentPadding: const EdgeInsets.fromLTRB(Space.s16, Space.s4, Space.s4, Space.s4),
                leading: CoverTile(book: next[i], size: 48),
                title: Text(next[i].title, maxLines: 2, overflow: TextOverflow.ellipsis),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(key: Key('desk-off-${next[i].id}'), tooltip: 'Take ${next[i].title} off the desk', onPressed: () => ref.read(deskProvider.notifier).takeOff(next[i]), icon: Icon(Icons.close, color: c.textMuted)),
                    ReorderableDragStartListener(index: i, child: Padding(padding: const EdgeInsets.all(Space.s12), child: Icon(Icons.drag_handle, color: c.textMuted, semanticLabel: 'Drag to another place'))),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// The title and page of the open book, and the way in.
class _Under extends StatelessWidget {
  const _Under({required this.book, required this.wood, required this.onOpen});
  final BookRow book;
  final _Wood wood;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, begun = book.lastPage > 0;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(book.title, key: const Key('desk-title'), maxLines: 2, overflow: TextOverflow.ellipsis, style: t.titleLarge?.copyWith(fontFamily: Faces.title, fontSize: 19, height: 1.25, color: wood.ink)),
        Text(begun ? 'Open at page ${book.lastPage} of ${book.pageCount}' : '${book.pageCount} pages, not started', style: t.bodyMedium?.copyWith(color: wood.muted)),
      ],
    );
    final button = FilledButton(
      key: const Key('desk-read'),
      style: FilledButton.styleFrom(minimumSize: const Size(0, 48), padding: const EdgeInsets.symmetric(horizontal: 22)),
      onPressed: onOpen,
      child: Text(begun ? 'Read on' : 'Start reading'),
    );
    final big = MediaQuery.textScalerOf(context).scale(10) > 13.5;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, Space.s16, 20, 0),
      child: big
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [words, const SizedBox(height: Space.s12), button])
          : Row(children: [Expanded(child: words), const SizedBox(width: Space.s12), button]),
    );
  }
}

/// A book lying open: its real pages when they can be drawn. An Urdu or Arabic book opens from the right.
class _OpenBook extends ConsumerWidget {
  const _OpenBook({this.book, this.onOpen, this.onMore});
  final BookRow? book;
  final VoidCallback? onOpen, onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = book, cloth = b == null ? const Color(0xFF7A5230) : bookColor(b);
    final rtl = b != null && RegExp(r'[\u0600-\u06FF]').hasMatch(b.title);
    // not started: the first page alone on the reading side
    final first = b == null ? 0 : b.lastPage, a = (b, first), z = (b, first + 1);
    final (left, right) = rtl ? (z, a) : (a, z);
    final short = MediaQuery.sizeOf(context).height < 480;
    final face = LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth.clamp(0.0, short ? 340.0 : 560.0), pageW = (wide - 12) / 2, pageH = pageW * 1.42;
        return Center(
          child: SizedBox(
            width: wide,
            height: pageH + 34,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 6,
                  height: pageH + 8,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: cloth,
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 22, offset: Offset(0, 12))],
                    ),
                  ),
                ),
                for (final (i, p) in [left, right].indexed)
                  Positioned(
                    left: 6 + i * pageW,
                    top: 0,
                    width: pageW,
                    height: pageH + 6,
                    child: ClipRRect(
                      borderRadius: BorderRadius.horizontal(left: Radius.circular(i == 0 ? 6 : 0), right: Radius.circular(i == 1 ? 6 : 0)),
                      child: _Page(book: p.$1, page: p.$2, leftSide: i == 0),
                    ),
                  ),
                Positioned(left: wide / 2 - 8, top: pageH - 8, child: CustomPaint(size: const Size(16, 40), painter: _Ribbon(cloth))),
              ],
            ),
          ),
        );
      },
    );
    if (b == null) return ExcludeSemantics(child: face);
    return BookPeekTarget(
      book: b,
      onOpen: onOpen!,
      onMore: onMore,
      child: Semantics(
        button: true,
        label: 'Open ${bookLabel(b)}',
        excludeSemantics: true,
        onTap: onOpen,
        child: GestureDetector(key: Key('book-${b.id}'), onTap: onOpen, child: face),
      ),
    );
  }
}

class _Page extends ConsumerWidget {
  const _Page({required this.book, required this.page, required this.leftSide});
  final BookRow? book;
  final int page;
  final bool leftSide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = book, real = b != null && page >= 1 && page <= b.pageCount;
    final bytes = real ? ref.watch(deskPageProvider((b.id, page))).value : null;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Color(0xFFFFFCF3)),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          layoutBuilder: (now, old) => Stack(fit: StackFit.expand, children: [...old, ?now]),
          child: bytes != null
              ? Image.memory(bytes, key: ValueKey('page-$page'), fit: BoxFit.contain, alignment: Alignment.topCenter, gaplessPlayback: true)
              : (real ? const CustomPaint(key: ValueKey('lines'), painter: _Lines()) : const SizedBox.expand()),
        ),
        // the pages bend down into the fold
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: leftSide ? Alignment.centerRight : Alignment.centerLeft,
              end: leftSide ? Alignment.centerLeft : Alignment.centerRight,
              stops: const [0, .06, .2, 1],
              colors: const [Color(0x5C5A3E1C), Color(0x265A3E1C), Color(0x005A3E1C), Color(0x0A5A3E1C)],
            ),
          ),
        ),
        if (dark) const ColoredBox(color: Color(0x24000000)),
      ],
    );
  }
}

/// Lines of writing, until the page itself is drawn.
class _Lines extends CustomPainter {
  const _Lines();
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()..color = const Color(0x1F3A2A14);
    final m = s.width * .13, step = s.height * .055;
    for (var i = 0; i < 14; i++) {
      final w = (s.width - 2 * m) * (i % 5 == 4 ? .55 : 1);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(m, s.height * .11 + i * step, w, step * .34), const Radius.circular(2)), p);
    }
  }

  @override
  bool shouldRepaint(_Lines old) => false;
}

class _Ribbon extends CustomPainter {
  const _Ribbon(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size s) => canvas.drawPath(
    Path()
      ..lineTo(s.width, 0)
      ..lineTo(s.width, s.height)
      ..lineTo(s.width / 2, s.height - 8)
      ..lineTo(0, s.height)
      ..close(),
    Paint()..color = Color.lerp(color, const Color(0xFFFFFFFF), .22)!,
  );
  @override
  bool shouldRepaint(_Ribbon old) => old.color != color;
}

/// Finished books, standing with their spines out on a board.
class _Spines extends StatelessWidget {
  const _Spines({required this.books, required this.edge, required this.onOpen});
  final List<BookRow> books;
  final Color edge;
  final void Function(BookRow) onOpen;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 150,
          child: ListView.builder(
            key: const Key('desk-finished'),
            scrollDirection: Axis.horizontal,
            primary: false,
            padding: const EdgeInsets.symmetric(horizontal: Space.s8),
            itemCount: books.length,
            itemBuilder: (context, i) {
              final b = books[i], cloth = bookColor(b);
              return Align(
                alignment: Alignment.bottomLeft,
                child: BookPeekTarget(
                  book: b,
                  onOpen: () => onOpen(b),
                  onMore: () => showBookSheet(context, b, onOpen: () => onOpen(b)),
                  child: Semantics(
                    button: true,
                    label: bookLabel(b),
                    excludeSemantics: true,
                    onTap: () => onOpen(b),
                    child: GestureDetector(
                      key: Key('book-${b.id}'),
                      onTap: () => onOpen(b),
                      child: Container(
                        width: 48,
                        height: 122 + (b.pageCount * 7 + b.title.length * 5) % 26,
                        margin: const EdgeInsets.only(right: 2),
                        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 5),
                        decoration: BoxDecoration(
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                          gradient: LinearGradient(colors: [Color.lerp(cloth, Colors.black, .28)!, cloth, Color.lerp(cloth, Colors.white, .14)!, cloth, Color.lerp(cloth, Colors.black, .24)!], stops: const [0, .22, .45, .75, 1]),
                        ),
                        child: RotatedBox(
                          quarterTurns: 3,
                          child: Center(
                            child: Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, textScaler: TextScaler.noScaling, style: TextStyle(fontFamily: Faces.title, fontSize: 12.5, height: 1.2, color: onBookColor(cloth))),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Container(height: 10, decoration: BoxDecoration(color: edge, borderRadius: BorderRadius.circular(2), boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 6, offset: Offset(0, 4))])),
      ],
    ),
  );
}
