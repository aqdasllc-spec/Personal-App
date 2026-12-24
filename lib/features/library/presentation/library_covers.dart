import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/local/app_database.dart';
import '../../../design_system/tokens.dart';
import '../application/covers.dart';
import '../application/library_controller.dart';
import 'book_peek.dart';
import 'book_visuals.dart';

/// A book's cover: its real first page, or a plain cloth cover with its title until there is one.
class BookFace extends ConsumerWidget {
  const BookFace({super.key, required this.book, required this.width});
  final BookRow book;
  final double width;

  static const ratio = 1.42;
  static const _shape = BorderRadius.horizontal(left: Radius.circular(3), right: Radius.circular(8));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = ref.watch(coverBytesProvider(book.id)).value;
    final cloth = bookColor(book), ink = onBookColor(cloth), h = width * ratio;
    // small enough that the longest word stays whole
    final longest = book.title.split(RegExp(r'\s+')).fold(1, (m, w) => w.length > m ? w.length : m);
    final type = (width * .72 / (longest * .62)).clamp(width * .07, width * .125);
    return Container(
      width: width,
      height: h,
      decoration: BoxDecoration(
        borderRadius: _shape,
        color: cloth,
        boxShadow: const [BoxShadow(color: Color(0x2E000000), blurRadius: 14, offset: Offset(0, 6)), BoxShadow(color: Color(0x1F000000), blurRadius: 3, offset: Offset(0, 1))],
      ),
      child: ClipRRect(
        borderRadius: _shape,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (bytes != null)
              Image.memory(bytes, key: Key('cover-${book.id}'), fit: BoxFit.cover, alignment: Alignment.topCenter, cacheWidth: (width * 2.5).round(), gaplessPlayback: true)
            else
              Padding(
                padding: EdgeInsets.fromLTRB(width * .16, width * .16, width * .1, width * .1),
                child: ExcludeSemantics(
                  child: Text(
                    book.title,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    // part of the picture: the title under the cover is the one that grows with the text size
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(fontFamily: 'Fraunces', color: ink, fontSize: type, height: 1.2, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            // the fold beside the spine
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: width * .075,
                decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0x33000000), Color(0x14FFFFFF), Color(0x22000000), Color(0x00000000)], stops: [0, .5, .8, 1])),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What a screen reader says for a book.
String bookLabel(BookRow b) {
  final p = readingProgress(b), done = p >= .98;
  return '${b.title}${b.author.isEmpty ? '' : ' by ${b.author}'}${done ? ', finished' : (p > 0 ? ', ${(p * 100).round()}% read' : '')}${b.favorite == 1 ? ', favourite' : ''}';
}

/// The book being read: the last one opened that is not finished.
BookRow? readingNow(Iterable<BookRow> books) {
  BookRow? best;
  for (final b in books) {
    final p = readingProgress(b);
    if (b.lastOpenedAt == null || p <= 0 || p >= .98) continue;
    if (best == null || b.lastOpenedAt! > best.lastOpenedAt!) best = b;
  }
  return best;
}

/// "Continue": the open book at the top of the Library.
class ContinueCard extends StatelessWidget {
  const ContinueCard({super.key, required this.book, required this.onOpen});
  final BookRow book;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.s16, Space.s8, Space.s16, Space.s8),
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sheet), side: BorderSide(color: c.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('library-continue'),
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(Space.s16),
            child: Row(
              children: [
                BookFace(book: book, width: 76),
                const SizedBox(width: Space.s16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(book.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.titleMedium?.copyWith(fontFamily: 'Fraunces')),
                      const SizedBox(height: Space.s4),
                      Text('Page ${book.lastPage} of ${book.pageCount}', style: t.bodySmall?.copyWith(color: c.textMuted)),
                      const SizedBox(height: Space.s12),
                      ClipRRect(borderRadius: BorderRadius.circular(Radii.pill), child: LinearProgressIndicator(value: readingProgress(book), minHeight: 4, backgroundColor: c.surface2)),
                      const SizedBox(height: Space.s12),
                      Text('Continue', style: t.labelLarge?.copyWith(color: c.accent)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The books as covers: two or three beside each other on a phone, more on a wide screen.
class CoversView extends StatelessWidget {
  const CoversView({super.key, required this.books, required this.head, required this.onOpen, required this.onMenu, required this.dotOf, required this.selection});
  final List<BookRow> books;

  /// Scrolls away with the books: the open book and the count.
  final List<Widget> head;
  final void Function(BookRow) onOpen, onMenu;
  final Widget? Function(BookRow) dotOf;
  final Set<String>? selection;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scaler = MediaQuery.textScalerOf(context), big = scaler.scale(14) / 14;
      final avail = box.maxWidth - Space.s32;
      // about 104 a cover, wider when the text is large so that titles still fit
      final n = (avail / (big > 1.4 ? 160 : 118)).floor().clamp(2, 8);
      final w = (avail - (n - 1) * Space.s16) / n;
      return CustomScrollView(
        key: const Key('library-covers'),
        slivers: [
          for (final h in head) SliverToBoxAdapter(child: h),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(Space.s16, Space.s8, Space.s16, Space.s32),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: n, mainAxisExtent: w * BookFace.ratio + Space.s8 + scaler.scale(13) * 1.35 * 2 + 16, crossAxisSpacing: Space.s16, mainAxisSpacing: Space.s16),
              itemCount: books.length,
              itemBuilder: (context, i) {
                final b = books[i];
                return BookPeekTarget(book: b, onOpen: () => onOpen(b), onMore: () => onMenu(b), selected: selection?.contains(b.id), child: _Tile(book: b, width: w, onOpen: () => onOpen(b), dot: dotOf(b)));
              },
            ),
          ),
        ],
      );
    },
  );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.book, required this.width, required this.onOpen, this.dot});
  final BookRow book;
  final double width;
  final VoidCallback onOpen;
  final Widget? dot;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, t = Theme.of(context).textTheme;
    final p = readingProgress(book), done = p >= .98;
    return Semantics(
      button: true,
      label: bookLabel(book),
      excludeSemantics: dot == null,
      child: InkWell(
        key: Key('book-${book.id}'),
        borderRadius: BorderRadius.circular(Radii.input),
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                BookFace(book: book, width: width),
                if (dot != null) Positioned(top: 0, left: 0, right: 0, child: dot!),
                if (book.favorite == 1)
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(color: c.surface, shape: BoxShape.circle),
                      child: Icon(Icons.star, size: 14, color: c.brass),
                    ),
                  ),
              ],
            ),
            // how far you have read: a hair line as wide as the cover, only once a book is begun
            SizedBox(
              height: Space.s8,
              child: p <= 0
                  ? null
                  : Align(
                      alignment: Alignment.bottomCenter,
                      child: ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: done ? 1 : p, minHeight: 3, color: done ? c.brass : c.accent, backgroundColor: c.border)),
                    ),
            ),
            const SizedBox(height: Space.s4),
            Expanded(child: Text(book.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodySmall?.copyWith(fontSize: 13, height: 1.35, color: c.text, fontWeight: FontWeight.w500))),
          ],
        ),
      ),
    );
  }
}
