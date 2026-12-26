import 'package:flutter/material.dart';

import '../../../data/local/app_database.dart';
import '../../../design_system/tokens.dart';
import '../application/library_controller.dart';
import 'book_edit.dart';
import 'book_peek.dart';
import 'library_covers.dart';

/// One category of books: a shelf the user made, or the books that are on none ([shelf] null).
typedef ShelfOfBooks = ({ShelfRow? shelf, List<BookRow> books});

/// The books sorted onto their shelves, in the order given. Empty shelves are kept only when [keepEmpty].
List<ShelfOfBooks> groupByShelf(List<BookRow> books, List<ShelfRow> shelves, {required bool keepEmpty}) {
  final ids = {for (final s in shelves) s.id};
  final loose = [for (final b in books) if (!ids.contains(b.shelfId)) b];
  return [
    for (final s in shelves)
      if ([for (final b in books) if (b.shelfId == s.id) b] case final on when keepEmpty || on.isNotEmpty) (shelf: s, books: on),
    if (loose.isNotEmpty) (shelf: null, books: loose),
  ];
}

/// The Library as a bookcase: a wooden shelf for each category, its books standing on it.
class ShelvesView extends StatelessWidget {
  const ShelvesView({
    super.key,
    required this.rows,
    required this.noShelves,
    required this.head,
    required this.onOpen,
    required this.onMenu,
    required this.dotOf,
    required this.selection,
    required this.onShelf,
    required this.onShelfMenu,
    required this.onFill,
    required this.onNewShelf,
    required this.onDropBook,
  });
  final List<ShelfOfBooks> rows;

  /// No shelf was made yet.
  final bool noShelves;
  final List<Widget> head;
  final void Function(BookRow) onOpen, onMenu;
  final Widget? Function(BookRow) dotOf;
  final Set<String>? selection;

  /// Null: the books on no shelf.
  final void Function(ShelfRow?) onShelf;
  final void Function(ShelfRow) onShelfMenu, onFill;
  final VoidCallback onNewShelf;
  final void Function(String bookId, String? shelfId) onDropBook;

  @override
  Widget build(BuildContext context) => ListView.builder(
    key: const Key('library-shelves'),
    padding: const EdgeInsets.only(bottom: Space.s32),
    itemCount: head.length + rows.length + 1,
    itemBuilder: (context, i) {
      if (i < head.length) return head[i];
      i -= head.length;
      if (i < rows.length) return _shelf(context, rows[i]);
      final c = context.colors, t = Theme.of(context).textTheme;
      return Padding(
        padding: const EdgeInsets.fromLTRB(Space.s16, Space.s8, Space.s16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (noShelves) Padding(padding: const EdgeInsets.only(bottom: Space.s8), child: Text('Make a shelf for each kind of book, for example Islamic, Work or Novels.', style: t.bodyMedium?.copyWith(color: c.textMuted))),
            OutlinedButton.icon(key: const Key('shelves-new'), onPressed: onNewShelf, icon: const Icon(Icons.add, size: 18), label: const Text('New shelf')),
          ],
        ),
      );
    },
  );

  Widget _shelf(BuildContext context, ShelfOfBooks row) {
    final s = row.shelf, id = s?.id ?? 'none';
    final editing = EditScope.maybeOf(context)?.editing ?? false;
    final body = Padding(
      padding: const EdgeInsets.only(bottom: Space.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [_title(context, s, row.books.length), row.books.isEmpty ? _empty(context, s!) : _books(context, id, row.books)],
      ),
    );
    if (!editing) return body;
    // while rearranging, a book can be dropped anywhere on a shelf
    return DragTarget<String>(
      key: Key('shelf-drop-$id'),
      onWillAcceptWithDetails: (d) => row.books.every((b) => b.id != d.data),
      onAcceptWithDetails: (d) => onDropBook(d.data, s?.id),
      builder: (context, over, _) => ColoredBox(color: over.isEmpty ? Colors.transparent : context.colors.accentSoft, child: body),
    );
  }

  Widget _title(BuildContext context, ShelfRow? s, int count) {
    final c = context.colors, t = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: InkWell(
            key: Key('shelf-title-${s?.id ?? 'none'}'),
            onTap: () => onShelf(s),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.s16, Space.s12, Space.s8, Space.s12),
              child: Row(
                children: [
                  Flexible(child: Semantics(header: true, child: Text(s?.name ?? 'Not on a shelf', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium?.copyWith(fontFamily: 'Fraunces', color: s == null ? c.textMuted : null)))),
                  const SizedBox(width: Space.s8),
                  Text('$count', semanticsLabel: '$count ${count == 1 ? 'book' : 'books'}', style: t.bodySmall?.copyWith(color: c.textMuted)),
                  Icon(Icons.chevron_right, size: 20, color: c.textMuted),
                ],
              ),
            ),
          ),
        ),
        if (s != null) IconButton(key: Key('shelf-more-${s.id}'), tooltip: 'Shelf menu', icon: Icon(Icons.more_vert, size: 20, color: c.textMuted), onPressed: () => onShelfMenu(s)),
        const SizedBox(width: Space.s4),
      ],
    );
  }

  Widget _empty(BuildContext context, ShelfRow s) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.s16, Space.s8, Space.s16, Space.s12),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(key: Key('shelf-fill-${s.id}'), onPressed: () => onFill(s), icon: const Icon(Icons.library_add_outlined, size: 18), label: const Text('Choose books for this shelf')),
        ),
      ),
      const _Plank(),
    ],
  );

  static const _w = 92.0, _h = _w * BookFace.ratio;

  Widget _books(BuildContext context, String id, List<BookRow> books) {
    final scaler = MediaQuery.textScalerOf(context);
    // wide enough for the title below when the text is large
    final cell = scaler.scale(14) / 14 > 1.4 ? 132.0 : _w;
    return SizedBox(
      height: Space.s8 + _h + _Plank.height + Space.s8 + scaler.scale(12) * 1.35 * 2 + 4,
      child: Stack(
        children: [
          const Positioned(left: 0, right: 0, top: Space.s8 + _h, child: _Plank()),
          ListView.separated(
            key: Key('shelf-$id'),
            scrollDirection: Axis.horizontal,
            primary: false,
            padding: const EdgeInsets.fromLTRB(Space.s16, Space.s8, Space.s16, 0),
            itemCount: books.length,
            separatorBuilder: (_, _) => const SizedBox(width: Space.s16),
            itemBuilder: (context, i) {
              final b = books[i];
              return SizedBox(
                width: cell,
                child: BookPeekTarget(
                  book: b,
                  onOpen: () => onOpen(b),
                  onMore: () => onMenu(b),
                  selected: selection?.contains(b.id),
                  child: _Standing(book: b, width: _w, onOpen: () => onOpen(b), dot: dotOf(b)),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// A book standing on its shelf, its title on the edge below.
class _Standing extends StatelessWidget {
  const _Standing({required this.book, required this.width, required this.onOpen, this.dot});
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
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                BookFace(book: book, width: width),
                if (dot != null) Positioned(top: 0, left: 0, right: 0, child: dot!),
                if (p > 0) Positioned(left: 0, right: 0, bottom: 0, child: LinearProgressIndicator(value: done ? 1 : p, minHeight: 4, color: done ? c.brass : c.accent, backgroundColor: c.surface)),
                if (book.favorite == 1)
                  Positioned(
                    right: 5,
                    bottom: 9,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(color: c.surface, shape: BoxShape.circle),
                      child: Icon(Icons.star, size: 13, color: c.brass),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: _Plank.height + Space.s8),
            Text(book.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodySmall?.copyWith(fontSize: 12, height: 1.35, color: c.text)),
          ],
        ),
      ),
    );
  }
}

/// The wooden board, with its front edge and the shadow under it.
class _Plank extends StatelessWidget {
  const _Plank();
  static const height = 12.0;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, .3, .3, 1],
          colors: AppPalette.blueWood
              ? dark
                    ? const [Color(0xFF3A5580), Color(0xFF2B4369), Color(0xFF213656), Color(0xFF172743)]
                    : const [Color(0xFFB9C8E2), Color(0xFFA5B7D6), Color(0xFF8BA0C6), Color(0xFF7389B2)]
              : dark
              ? const [Color(0xFF6A4B30), Color(0xFF5A3E27), Color(0xFF4A321E), Color(0xFF3A2616)]
              : const [Color(0xFFD9B78C), Color(0xFFC9A273), Color(0xFFAF8354), Color(0xFF966C42)],
        ),
        boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 6, offset: Offset(0, 4))],
      ),
    );
  }
}

/// Which books stand on [shelf]? Returns the ids that should, or null when cancelled.
class ShelfPicker extends StatefulWidget {
  const ShelfPicker({super.key, required this.shelf, required this.books, required this.shelves});
  final ShelfRow shelf;
  final List<BookRow> books;
  final List<ShelfRow> shelves;
  @override
  State<ShelfPicker> createState() => _ShelfPickerState();
}

class _ShelfPickerState extends State<ShelfPicker> {
  late final _on = {for (final b in widget.books) if (b.shelfId == widget.shelf.id) b.id};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final names = {for (final s in widget.shelves) s.id: s.name};
    final q = _query.trim().toLowerCase();
    final books = [for (final b in widget.books) if (q.isEmpty || '${b.title} ${b.author}'.toLowerCase().contains(q)) b];
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
        title: Text('Books on ${widget.shelf.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(key: const Key('shelf-pick-save'), onPressed: () => Navigator.pop(context, _on), child: const Text('Save')),
          const SizedBox(width: Space.s8),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.s16, Space.s4, Space.s16, Space.s8),
            child: TextField(
              key: const Key('shelf-pick-search'),
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(isDense: true, hintText: 'Search title or author', prefixIcon: Icon(Icons.search, size: 20)),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: books.length,
              itemBuilder: (_, i) {
                final b = books[i], other = b.shelfId == widget.shelf.id ? null : names[b.shelfId];
                return CheckboxListTile(
                  key: Key('shelf-pick-${b.id}'),
                  value: _on.contains(b.id),
                  onChanged: (v) => setState(() => v == true ? _on.add(b.id) : _on.remove(b.id)),
                  title: Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: other == null ? null : Text('Now on $other'),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
