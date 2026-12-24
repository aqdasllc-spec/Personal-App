import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderMetaData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../data/local/app_database.dart';
import '../../../design_system/components.dart';
import '../../../design_system/tokens.dart';
import '../application/book_sync.dart';
import '../application/export_notes.dart';
import '../application/library_controller.dart';
import '../application/desk.dart';
import 'book_importer.dart';
import '../domain_tags.dart';
import '../domain_tag_colors.dart';
import 'tag_dot.dart';
import 'book_edit.dart';
import 'book_peek.dart';
import 'book_visuals.dart';
import 'library_covers.dart';
import 'library_shelves.dart';

/// Every book: a list by category, covers or shelves; search, filters, tags, and work on several books at once.
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key, this.find = false});

  /// Opened by the search button: ready to type.
  final bool find;
  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> with BookImporter {
  late final _search = TextEditingController(text: ref.read(libraryUiProvider).query);

  @override
  String? get importShelf => switch (ref.read(libraryUiProvider).filter) { ShelfFilter f => f.shelfId, _ => null };

  /// Back to the desk: what was being done to several books ends here.
  void _leave() {
    final selection = ref.read(selectionProvider.notifier), move = ref.read(moveSelectionProvider.notifier);
    final edit = ref.read(shelfEditProvider.notifier), ui = ref.read(libraryUiProvider.notifier);
    // after this frame: the page can be on its way out while the router is still building
    WidgetsBinding.instance.addPostFrameCallback((_) {
      selection.clear();
      move.clear();
      edit.set(false);
      ui.setQuery('');
    });
  }

  bool _headerShown = true;

  /// Scrolling down the books hides the header; scrolling up (or reaching the top) brings it back.
  bool _onScroll(ScrollUpdateNotification n) {
    if (n.metrics.axis != Axis.vertical || n.dragDetails == null) return false; // only the reader's own scrolling
    final d = n.scrollDelta ?? 0;
    if (d > 2 && n.metrics.pixels > 48 && _headerShown) setState(() => _headerShown = false);
    if ((d < -2 || n.metrics.pixels <= n.metrics.minScrollExtent + 8) && !_headerShown) setState(() => _headerShown = true);
    return false;
  }

  Future<void> _newShelf() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _NameDialog(
        title: 'New shelf',
        label: 'Shelf name',
        action: 'Create',
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    final s = await ref.read(libraryRepositoryProvider).createShelf(name);
    if (!mounted) return;
    if (ref.read(libraryUiProvider).view == LibraryView.shelf && (ref.read(booksProvider).value ?? const []).isNotEmpty) return _fillShelf(s);
    ref.read(libraryUiProvider.notifier).setFilter(ShelfFilter(s.id));
  }

  /// Tick the books that belong on a shelf, all at once.
  Future<void> _fillShelf(ShelfRow s) async {
    final books = ref.read(booksProvider).value ?? const <BookRow>[];
    final on = await Navigator.of(context, rootNavigator: true).push<Set<String>>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => ShelfPicker(shelf: s, books: sortBooks(books, LibrarySort.title), shelves: ref.read(shelvesProvider).value ?? const [])),
    );
    if (on == null) return;
    final was = {for (final b in books) if (b.shelfId == s.id) b.id};
    final repo = ref.read(libraryRepositoryProvider);
    await repo.moveBooksToShelf(on.difference(was), s.id);
    await repo.moveBooksToShelf(was.difference(on), null);
  }

  Future<void> _cloudTap(BookRow b) async {
    final ctl = ref.read(bookSyncProvider.notifier);
    if (!ref.read(canCloudSyncProvider)) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Sign in to sync'),
          content: const Text(
            'Cloud sync needs an account. Go to Settings → Account → Sign in to sync.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }
    final synced = b.cloudState == 'synced';
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: Key(synced ? 'unsync-dialog' : 'sync-dialog'),
        title: Text(synced ? 'Remove from cloud?' : 'Sync to cloud?'),
        content: Text(
          synced
              ? '"${b.title}" is saved in your cloud. Unsync deletes the cloud copy to free space. The book stays on this phone.'
              : 'Upload "${b.title}" (${_size(b.sizeBytes)}) to your private cloud so it is backed up and available on your other devices.',
        ),
        actions: [
          TextButton(
            key: const Key('cloud-cancel'),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('cloud-confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(synced ? 'Unsync' : 'Sync'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    final ok = synced ? await ctl.unsync(b) : await ctl.sync(b);
    if (!mounted) return;
    final err = ref.read(bookSyncProvider).message;
    if (!ok && err != null) {
      say(err);
      ctl.clearMessage();
    }
  }

  void _open(BookRow b) => context.push('${Routes.library}/read/${b.id}');

  Future<void> _details(BookRow b) => showBookSheet(context, b, onOpen: () => _open(b));

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(libraryUiProvider);
    final books = ref.watch(booksProvider);
    final visible = ref.watch(visibleBooksProvider);
    final shelves = ref.watch(shelvesProvider).value ?? const <ShelfRow>[];
    final c = context.colors;
    final editing = ref.watch(shelfEditProvider);
    final moveId = ref.watch(moveSelectionProvider);
    final canReorder = ui.query.trim().isEmpty && ui.activeFilters == 0;
    final selection = ref.watch(selectionProvider);
    final selCtl = ref.read(selectionProvider.notifier);
    void openBook(BookRow b) =>
        selection == null ? _open(b) : selCtl.toggle(b.id);
    void bookMenu(BookRow b) =>
        selection == null ? _details(b) : selCtl.toggle(b.id);
    final cloudOn = ref.watch(cloudBooksProvider) != null;
    final busyIds = ref.watch(bookSyncProvider).busy;
    // The cloud dot is shown only in builds that have cloud sync at all.
    Widget? dotOf(BookRow b) => cloudOn
        ? CloudDot(
            book: b,
            busy: busyIds.contains(b.id),
            onTap: () => _cloudTap(b),
          )
        : null;

    // a phone on its side: everything in one line, so the books keep the room
    final short = MediaQuery.sizeOf(context).height < 480;
    final search = TextField(
                        key: const Key('library-search'),
                        controller: _search,
                        autofocus: widget.find,
                        onChanged: ref.read(libraryUiProvider.notifier).setQuery,
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: c.surface,
                          hintText: 'Search title or author',
                          prefixIcon: const Icon(Icons.search, size: 20),
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (ui.query.isNotEmpty)
                                IconButton(
                                  tooltip: 'Clear search',
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: () {
                                    _search.clear();
                                    ref.read(libraryUiProvider.notifier).setQuery('');
                                  },
                                ),
                              IconButton(
                                key: const Key('library-filter'),
                                tooltip: 'Sort and filter',
                                icon: Badge(isLabelVisible: ui.activeFilters > 0, label: Text('${ui.activeFilters}'), child: const Icon(Icons.tune)),
                                onPressed: () => showModalBottomSheet<void>(context: context, showDragHandle: true, isScrollControlled: true, builder: (_) => const _FilterSheet()),
                              ),
                            ],
                          ),
                          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.pill), borderSide: BorderSide(color: c.border)),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.pill)),
                        ),
                      );

    return PopScope(
      onPopInvokedWithResult: (popped, _) {
        if (popped) _leave();
      },
      child: Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The title, search and buttons slide away while you scroll down through the books and come back as
            // soon as you scroll up (never while searching, selecting or rearranging).
            ClipRect(
              child: AnimatedAlign(
                key: const Key('library-header'),
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                alignment: Alignment.topCenter,
                heightFactor:
                    _headerShown ||
                        ui.query.isNotEmpty ||
                        editing ||
                        selection != null
                    ? 1
                    : 0,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.s8,
                    Space.s16,
                    Space.s16,
                    Space.s8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          IconButton(key: const Key('books-back'), tooltip: 'Back to the desk', onPressed: () => context.canPop() ? context.pop() : context.go(Routes.library), icon: const Icon(Icons.arrow_back)),
                          if (short) ...[
                            Text('All books', style: Theme.of(context).textTheme.headlineSmall),
                            const SizedBox(width: Space.s16),
                            Expanded(child: search),
                            const SizedBox(width: Space.s8),
                          ] else
                            Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text('All books', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontFamily: 'Fraunces')))),
                          importing
                              ? const Padding(padding: EdgeInsets.all(Space.s12), child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2, semanticsLabel: 'Adding books')))
                              : IconButton.filled(key: const Key('library-add'), tooltip: 'Add PDFs', onPressed: importFiles, icon: const Icon(Icons.add)),
                          PopupMenuButton<VoidCallback>(
                            key: const Key('library-more'),
                            tooltip: 'More',
                            onSelected: (f) => f(),
                            itemBuilder: (_) => [
                              _menuItem('library-search-all', Icons.manage_search, 'Search inside all books', () => context.push('${Routes.library}/search')),
                              _menuItem('library-select', Icons.checklist, selection == null ? 'Select several books' : 'Stop selecting', () {
                                if (selection == null) {
                                  ref.read(shelfEditProvider.notifier).set(false);
                                  selCtl.start();
                                } else {
                                  selCtl.clear();
                                }
                              }),
                              _menuItem('library-edit', Icons.swap_vert, editing ? 'Done rearranging' : 'Rearrange books', _toggleEdit),
                              _menuItem('library-new-shelf', Icons.bookmark_add_outlined, 'New shelf', _newShelf),
                              if (!importing) _menuItem('library-add-folder', Icons.create_new_folder_outlined, 'Add a whole folder', importFolder),
                            ],
                          ),
                        ],
                      ),
                      if (!short) Padding(padding: const EdgeInsets.fromLTRB(Space.s8, Space.s12, 0, 0), child: search),
                    ],
                  ),
                ),
              ),
            ),
            Builder(
              builder: (context) {
                final chipWidgets = <Widget>[
                  _chip(
                    'All',
                    ui.filter is AllBooks,
                    () => ref
                        .read(libraryUiProvider.notifier)
                        .setFilter(const AllBooks()),
                    chipKey: const Key('chip-all'),
                    onDropBook: (id) => _dropOnShelf(id, null),
                  ),
                  _chip(
                    'Favourites',
                    ui.filter is Favorites,
                    () => ref
                        .read(libraryUiProvider.notifier)
                        .setFilter(const Favorites()),
                    icon: Icons.star_outline,
                    chipKey: const Key('chip-favorites'),
                    onDropBook: (id) async {
                      await ref
                          .read(libraryRepositoryProvider)
                          .setFavorite(id, true);
                      if (mounted) say('Added to favourites.');
                    },
                  ),
                  if (ui.filter is NoShelf) _chip('Not on a shelf', true, () => ref.read(libraryUiProvider.notifier).setFilter(const AllBooks()), chipKey: const Key('chip-no-shelf')),
                  for (final s in shelves)
                    _chip(
                      s.name,
                      ui.filter == ShelfFilter(s.id),
                      () => ref
                          .read(libraryUiProvider.notifier)
                          .setFilter(ShelfFilter(s.id)),
                      onLong: () => _shelfMenu(s),
                      chipKey: Key('chip-shelf-${s.id}'),
                      onDropBook: (id) => _dropOnShelf(id, s.id),
                    ),
                ];
                // While rearranging, every shelf is shown at once (wrapped) so each one is a drop target;
                // otherwise a single scrolling row.
                final chipArea = editing
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(
                          Space.s16,
                          0,
                          Space.s8,
                          Space.s8,
                        ),
                        child: Wrap(
                          key: const Key('shelf-drop-zones'),
                          runSpacing: Space.s8,
                          children: chipWidgets,
                        ),
                      )
                    : ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: Space.s16,
                        ),
                        children: chipWidgets,
                      );
                return editing ? chipArea : SizedBox(height: 48, child: chipArea);
              },
            ),
            if (selection != null)
              _SelectionBar(
                selection: selection,
                visible: visible.value ?? const <BookRow>[],
                onTags: _bulkTags,
                onShelf: _bulkShelf,
                onFavorite: _bulkFavorite,
                onRemove: _bulkRemove,
              ),
            if (editing)
              Builder(
                builder: (context) {
                  final ids = [
                    for (final b in visible.value ?? const <BookRow>[]) b.id,
                  ];
                  final i = moveId == null ? -1 : ids.indexOf(moveId);
                  final picked = i < 0
                      ? null
                      : (visible.value ?? const <BookRow>[])[i];
                  return Material(
                    key: const Key('edit-bar'),
                    color: context.colors.accentSoft,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Space.s16,
                        vertical: Space.s4,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: picked != null
                                ? Text(
                                    'Move "${picked.title}"',
                                    key: const Key('edit-picked'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  )
                                : Text(
                                    canReorder
                                        ? 'Drag a book to a new place, or tap one and use the arrows. Drop a book on a shelf name to move it there.'
                                        : 'Clear the search and filters to change the order. You can still drop a book on a shelf name.',
                                    key: const Key('edit-hint'),
                                  ),
                          ),
                          if (picked != null) ...[
                            IconButton(
                              key: const Key('edit-left'),
                              tooltip: 'Move earlier',
                              icon: const Icon(Icons.arrow_back),
                              onPressed: canReorder && i > 0
                                  ? () => _nudgeBook(picked.id, -1)
                                  : null,
                            ),
                            IconButton(
                              key: const Key('edit-right'),
                              tooltip: 'Move later',
                              icon: const Icon(Icons.arrow_forward),
                              onPressed: canReorder && i < ids.length - 1
                                  ? () => _nudgeBook(picked.id, 1)
                                  : null,
                            ),
                          ],
                          FilledButton(
                            key: const Key('edit-done'),
                            onPressed: _toggleEdit,
                            child: const Text('Done'),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            if (ui.activeFilters > 0)
              SizedBox(
                height: 44,
                child: Row(
                  children: [
                    Expanded(
                      child: ListView(
                        key: const Key('active-filters'),
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: Space.s16,
                        ),
                        children: [
                          if (ui.status != ReadStatus.all)
                            _activeChip(
                              ui.status.label,
                              () => ref
                                  .read(libraryUiProvider.notifier)
                                  .setStatus(ReadStatus.all),
                              key: const Key('active-status'),
                            ),
                          for (final t in ui.tags)
                            _activeChip(
                              '#$t',
                              () => ref
                                  .read(libraryUiProvider.notifier)
                                  .toggleTag(t),
                              key: Key('active-tag-$t'),
                              avatar: TagDot(t),
                            ),
                        ],
                      ),
                    ),
                    // always visible, however many chips there are
                    TextButton(
                      key: const Key('clear-filters'),
                      onPressed: ref
                          .read(libraryUiProvider.notifier)
                          .clearFilters,
                      child: const Text('Clear filters'),
                    ),
                    const SizedBox(width: Space.s8),
                  ],
                ),
              ),
            const _CloudBanner(),
            Expanded(
              child: NotificationListener<ScrollUpdateNotification>(
                onNotification: _onScroll,
                child: EditScope(
                  editing: editing,
                  canReorder: canReorder,
                  onDrop: _dropOnBook,
                  onNudge: _nudgeBook,
                  selectedId: moveId,
                  onSelect: ref.read(moveSelectionProvider.notifier).toggle,
                  onDragMove: _edgeScroll,
                  onDragEnd: _edgeScrollEnd,
                  child: PrimaryScrollController(
                    controller: _scroll,
                    child: KeyedSubtree(
                      key: _areaKey,
                      child: SelectDragScope(
                        onStart: _dragSelectStart,
                        onMove: _dragSelectMove,
                        child: books.when(
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
                          error: (e, _) => EmptyState(
                            icon: Icons.error_outline,
                            title: 'Couldn\'t load your library',
                            message: '$e',
                          ),
                          data: (all) {
                            if (all.isEmpty) {
                              return PrimaryScrollController.none(
                                child: EmptyState(
                                  icon: Icons.auto_stories_outlined,
                                  title: 'Your library is empty',
                                  message: 'Add PDFs from your device. Auraaq keeps its own copy; your original files are never changed.',
                                  actionLabel: 'Add PDFs',
                                  onAction: importFiles,
                                ),
                              );
                            }
                            final list = visible.value ?? const <BookRow>[];
                            if (list.isEmpty) {
                              return PrimaryScrollController.none(
                                child: EmptyState(
                                  icon: Icons.search_off,
                                  title: 'Nothing here',
                                  message: ui.query.isNotEmpty
                                      ? 'No book matches "${ui.query}".'
                                      : (ui.activeFilters > 0
                                            ? 'No book matches these filters. Remove one above to see more.'
                                            : (ui.filter is Favorites
                                                  ? 'Star a book to find it here.'
                                                  : 'This shelf is empty. Open a book\'s menu to move it here.')),
                                ),
                              );
                            }
                            final asList = ui.view == LibraryView.list;
                            final head = [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(Space.s16, Space.s4, Space.s4, 0),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text('${list.length} ${list.length == 1 ? 'book' : 'books'}', key: const Key('library-count'), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted)),
                                    ),
                                    for (final v in LibraryView.values)
                                      IconButton(
                                        key: Key('library-view-${v.name}'),
                                        tooltip: v.label,
                                        isSelected: v == ui.view,
                                        icon: Icon(v.icon, size: 20, color: v == ui.view ? c.accent : c.textMuted),
                                        onPressed: () => ref.read(libraryUiProvider.notifier).setView(v),
                                      ),
                                  ],
                                ),
                              ),
                            ];
                            // one shelf by itself is shown as covers
                            if (ui.view == LibraryView.shelf && ui.filter is! ShelfFilter && ui.filter is! NoShelf) {
                              return ShelvesView(
                                rows: groupByShelf(list, shelves, keepEmpty: ui.filter is AllBooks && ui.query.trim().isEmpty && ui.activeFilters == 0),
                                noShelves: shelves.isEmpty,
                                head: head,
                                onOpen: openBook,
                                onMenu: bookMenu,
                                dotOf: dotOf,
                                selection: selection,
                                onShelf: (s) => ref.read(libraryUiProvider.notifier).setFilter(s == null ? const NoShelf() : ShelfFilter(s.id)),
                                onShelfMenu: _shelfMenu,
                                onFill: _fillShelf,
                                onNewShelf: _newShelf,
                                onDropBook: _dropOnShelf,
                              );
                            }
                            return asList
                                ? _ListView(rows: groupByShelf(list, ui.filter is AllBooks || ui.filter is Favorites ? shelves : const [], keepEmpty: false), head: head, onOpen: openBook, onMenu: bookMenu, dotOf: dotOf, selection: selection)
                                : CoversView(books: list, head: head, onOpen: openBook, onMenu: bookMenu, dotOf: dotOf, selection: selection);
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  // ----- rearrange mode (pen button): drag books to a new place or onto a shelf name
  final _scroll = ScrollController();
  final _areaKey = GlobalKey();
  Timer? _edgeTimer;
  double _edgeVelocity = 0;

  @override
  void dispose() {
    _edgeTimer?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _edgeScroll(Offset global) {
    final box = _areaKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !_scroll.hasClients) return;
    final y = box.globalToLocal(global).dy;
    final h = box.size.height;
    const edge = 90.0, top = 18.0;
    _edgeVelocity = y < edge
        ? -(edge - y).clamp(0, edge) / edge * top
        : (y > h - edge ? (y - (h - edge)).clamp(0, edge) / edge * top : 0);
    if (_edgeVelocity != 0) {
      _edgeTimer ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
        if (!_scroll.hasClients || _edgeVelocity == 0) return;
        final p = _scroll.position;
        _scroll.jumpTo(
          (p.pixels + _edgeVelocity).clamp(
            p.minScrollExtent,
            p.maxScrollExtent,
          ),
        );
      });
    }
  }

  void _edgeScrollEnd() {
    _edgeVelocity = 0;
    _edgeTimer?.cancel();
    _edgeTimer = null;
  }

  void _toggleEdit() {
    final on = !ref.read(shelfEditProvider);
    ref.read(shelfEditProvider.notifier).set(on);
    ref.read(moveSelectionProvider.notifier).clear();
    if (on) ref.read(selectionProvider.notifier).clear();
  }

  List<String> _visibleIds() => [
    for (final b in ref.read(visibleBooksProvider).value ?? const <BookRow>[])
      b.id,
  ];

  Future<void> _saveOrder(List<String> ids) async {
    await ref.read(libraryRepositoryProvider).setOrder(ids);
    // the order the user just made is "My order" from now on
    ref.read(libraryUiProvider.notifier).setSort(LibrarySort.manual);
  }

  Future<void> _dropOnBook(String dragged, String target) async {
    final ids = reorderIds(_visibleIds(), dragged, target);
    if (ref.read(libraryUiProvider).view == LibraryView.shelf) {
      // dropped beside a book of another shelf: it moves there
      final by = {for (final b in ref.read(booksProvider).value ?? const <BookRow>[]) b.id: b};
      if (by[dragged]?.shelfId != by[target]?.shelfId) await ref.read(libraryRepositoryProvider).moveToShelf(dragged, by[target]?.shelfId);
    }
    await _saveOrder(ids);
  }

  void _nudgeBook(String id, int delta) =>
      _saveOrder(nudgeId(_visibleIds(), id, delta));

  Future<void> _dropOnShelf(String bookId, String? shelfId) async {
    await ref.read(libraryRepositoryProvider).moveToShelf(bookId, shelfId);
    if (mounted) {
      say(shelfId == null ? 'Taken off its shelf.' : 'Moved to the shelf.');
    }
  }

  // ----- drag-select: press and hold a book in selection mode, then slide over others
  bool _dragAdding = true;

  void _dragSelectStart(String id, Offset global) {
    final sel = ref.read(selectionProvider) ?? const <String>{};
    _dragAdding = !sel.contains(
      id,
    ); // starting on an unselected book selects; on a selected one deselects
    ref.read(selectionProvider.notifier).setSelected(id, _dragAdding);
  }

  void _dragSelectMove(Offset global) {
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      global,
      View.of(context).viewId,
    );
    for (final entry in result.path) {
      final target = entry.target;
      if (target is RenderMetaData && target.metaData is BookTag) {
        ref
            .read(selectionProvider.notifier)
            .setSelected((target.metaData as BookTag).id, _dragAdding);
        return;
      }
    }
  }

  Future<void> _bulkRemove(Set<String> ids) async {
    final books = [
      for (final b in ref.read(booksProvider).value ?? const <BookRow>[])
        if (ids.contains(b.id)) b,
    ];
    if (books.isEmpty) return;
    final synced = books.where((b) => b.cloudState == 'synced').length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('bulk-remove-dialog'),
        title: Text(
          'Remove ${books.length} ${books.length == 1 ? 'book' : 'books'}?',
        ),
        content: Text(
          'They disappear from your library; you can undo right after.'
          '${synced > 0 ? ' $synced of them ${synced == 1 ? 'has' : 'have'} a cloud copy, which is deleted too.' : ''}',
        ),
        actions: [
          TextButton(
            key: const Key('bulk-remove-cancel'),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('bulk-remove-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: context.colors.danger,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final repo = ref.read(libraryRepositoryProvider);
    final r = await ref.read(bookSyncProvider.notifier).removeBooks(books);
    if (!mounted) return;
    ref.read(selectionProvider.notifier).clear();
    final m = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    if (r.removed.isNotEmpty) {
      m.showSnackBar(
        SnackBar(
          content: Text(
            'Removed ${r.removed.length} ${r.removed.length == 1 ? 'book' : 'books'}',
          ),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              for (final b in r.removed) {
                await repo.restore(b.id);
              }
            },
          ),
        ),
      );
    }
    if (r.failed.isNotEmpty && mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('bulk-remove-failed'),
          title: const Text('Some books were kept'),
          content: Text(
            '${r.failed.length} ${r.failed.length == 1 ? 'book' : 'books'} could not be removed because the cloud copy could not be deleted (are you offline?): ${r.failed.map((b) => '"${b.title}"').join(', ')}. Try again when you are connected.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _bulkTags(Set<String> ids) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => const _NameDialog(
        title: 'Add tags',
        label: 'Tags (comma separated)',
        action: 'Add',
      ),
    );
    if (text == null || !mounted) return;
    final repo = ref.read(libraryRepositoryProvider);
    final tags = normalizeTags(text);
    if (tags.isEmpty) return;
    await repo.addTagsToBooks(ids, text);
    ref.read(selectionProvider.notifier).clear();
    say(
      'Added ${tags.map((t) => '#$t').join(' ')} to ${ids.length} ${ids.length == 1 ? 'book' : 'books'}.',
    );
  }

  Future<void> _bulkShelf(Set<String> ids) async {
    final shelves = ref.read(shelvesProvider).value ?? const <ShelfRow>[];
    final choice = await showDialog<(String?,)>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Move to shelf'),
        children: [
          SimpleDialogOption(
            key: const Key('bulk-shelf-none'),
            onPressed: () => Navigator.pop(ctx, (null,)),
            child: const Text('No shelf'),
          ),
          for (final s in shelves)
            SimpleDialogOption(
              key: Key('bulk-shelf-${s.id}'),
              onPressed: () => Navigator.pop(ctx, (s.id,)),
              child: Text(s.name),
            ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    await ref.read(libraryRepositoryProvider).moveBooksToShelf(ids, choice.$1);
    ref.read(selectionProvider.notifier).clear();
    say('Moved ${ids.length} ${ids.length == 1 ? 'book' : 'books'}.');
  }

  Future<void> _bulkFavorite(Set<String> ids, bool fav) async {
    await ref.read(libraryRepositoryProvider).setFavorites(ids, fav);
    ref.read(selectionProvider.notifier).clear();
    say(
      fav
          ? 'Added ${ids.length} to favourites.'
          : 'Removed ${ids.length} from favourites.',
    );
  }

  PopupMenuItem<VoidCallback> _menuItem(String key, IconData icon, String label, VoidCallback onTap) => PopupMenuItem(
    key: Key(key),
    value: onTap,
    child: Row(children: [Icon(icon, size: 20, color: context.colors.textMuted), const SizedBox(width: Space.s12), Flexible(child: Text(label))]),
  );

  Widget _activeChip(
    String label,
    VoidCallback onRemove, {
    Key? key,
    Widget? avatar,
  }) => Padding(
    padding: const EdgeInsets.only(right: Space.s8),
    child: InputChip(
      key: key,
      avatar: avatar,
      label: Text(label),
      onDeleted: onRemove,
      deleteButtonTooltipMessage: 'Remove filter',
    ),
  );

  Widget _chip(
    String label,
    bool selected,
    VoidCallback onTap, {
    IconData? icon,
    VoidCallback? onLong,
    Key? chipKey,
    Future<void> Function(String bookId)? onDropBook,
  }) {
    final chip = ChoiceChip(
      key: chipKey,
      avatar: icon == null ? null : Icon(icon, size: 16),
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
    return Padding(
      padding: const EdgeInsets.only(right: Space.s8),
      child: GestureDetector(
        onLongPress: onLong,
        // while rearranging, a book dropped on the chip is moved there
        child: ref.watch(shelfEditProvider) && onDropBook != null
            ? DragTarget<String>(
                onWillAcceptWithDetails: (_) => true,
                onAcceptWithDetails: (d) => onDropBook(d.data),
                builder: (context, candidates, _) => AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(Radii.pill),
                    border: Border.all(
                      color: candidates.isEmpty
                          ? Colors.transparent
                          : context.colors.accent,
                      width: 3,
                    ),
                  ),
                  child: chip,
                ),
              )
            : chip,
      ),
    );
  }

  Future<void> _shelfMenu(ShelfRow s) async {
    final repo = ref.read(libraryRepositoryProvider);
    final act = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('shelf-menu-books'),
              leading: const Icon(Icons.library_add_check_outlined),
              title: const Text('Choose books'),
              onTap: () => Navigator.pop(ctx, 'books'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Rename shelf'),
              onTap: () => Navigator.pop(ctx, 'rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Delete shelf (keeps the books)'),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || act == null) return;
    if (act == 'books') {
      await _fillShelf(s);
    } else if (act == 'rename') {
      final n = await showDialog<String>(
        context: context,
        builder: (_) => _NameDialog(
          title: 'Rename shelf',
          label: 'Shelf name',
          action: 'Save',
          initial: s.name,
        ),
      );
      if (n != null && n.trim().isNotEmpty) await repo.renameShelf(s.id, n);
    } else {
      if (ref.read(libraryUiProvider).filter == ShelfFilter(s.id)) {
        ref.read(libraryUiProvider.notifier).setFilter(const AllBooks());
      }
      await repo.deleteShelf(s.id);
    }
  }
}

/// The books in rows under their category, each with a button that puts it on the desk.
class _ListView extends ConsumerWidget {
  const _ListView({required this.rows, required this.head, required this.onOpen, required this.onMenu, required this.dotOf, required this.selection});
  final List<ShelfOfBooks> rows;
  final List<Widget> head;
  final void Function(BookRow) onOpen, onMenu;
  final Widget? Function(BookRow) dotOf;
  final Set<String>? selection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors, t = Theme.of(context).textTheme;
    final desk = ref.watch(deskViewProvider), put = ref.read(deskProvider.notifier);
    final on = {?desk.open?.id, for (final b in desk.next) b.id};
    final named = rows.any((r) => r.shelf != null);
    final items = <Object>[...head, for (final r in rows) ...[if (named) r.shelf?.name ?? 'Not on a shelf', ...r.books]];
    return ListView.builder(
      key: const Key('library-list'),
      padding: const EdgeInsets.only(bottom: Space.s32),
      itemCount: items.length,
      itemBuilder: (_, n) {
        final x = items[n];
        if (x is Widget) return x;
        if (x is String) {
          return Padding(padding: const EdgeInsets.fromLTRB(Space.s16, Space.s16, Space.s16, Space.s4), child: Semantics(header: true, child: Text(x, style: t.titleMedium?.copyWith(fontFamily: 'Fraunces', fontSize: 19))));
        }
        final b = x as BookRow, status = statusOf(b), here = on.contains(b.id);
        return BookPeekTarget(
          book: b,
          onOpen: () => onOpen(b),
          onMore: () => onMenu(b),
          selected: selection?.contains(b.id),
          child: ListTile(
            key: Key('book-${b.id}'),
            contentPadding: const EdgeInsets.fromLTRB(Space.s16, Space.s4, Space.s4, Space.s4),
            leading: CoverTile(book: b, size: 56, dot: dotOf(b)),
            title: Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.titleSmall?.copyWith(fontSize: 15)),
            subtitle: Text(
              switch (status) {
                ReadStatus.finished => 'Finished · ${b.pageCount} pages',
                ReadStatus.reading => 'Page ${b.lastPage} of ${b.pageCount}',
                _ => [if (b.author.isNotEmpty) b.author, '${b.pageCount} pages'].join(' · '),
              },
              style: t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (b.favorite == 1) Icon(Icons.star, size: 18, color: c.brass),
                if (status != ReadStatus.finished && selection == null)
                  IconButton(
                    key: Key('desk-${b.id}'),
                    tooltip: here ? 'On your desk. Tap to take it off' : 'Put on your desk',
                    isSelected: here,
                    onPressed: () => here ? put.takeOff(b) : put.put([b.id]),
                    icon: Icon(here ? Icons.check_circle : Icons.add_circle_outline, color: c.accent),
                  ),
                IconButton(tooltip: 'Book menu', icon: Icon(Icons.more_vert, color: c.textMuted), onPressed: () => onMenu(b)),
              ],
            ),
            onTap: () => onOpen(b),
          ),
        );
      },
    );
  }
}

/// Details and actions of one book.
Future<void> showBookSheet(BuildContext context, BookRow b, {required VoidCallback onOpen}) async {
  final m = ScaffoldMessenger.of(context)..hideCurrentSnackBar(); // it would sit on top of the sheet's buttons
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _BookSheet(
      bookId: b.id,
      onOpen: onOpen,
      onSay: (t) => m
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(t))),
    ),
  );
}

/// Bottom sheet with details and actions for one book. Reads the live row so edits show at once.
class _BookSheet extends ConsumerWidget {
  const _BookSheet({
    required this.bookId,
    required this.onOpen,
    required this.onSay,
  });
  final String bookId;
  final VoidCallback onOpen;
  final void Function(String) onSay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(libraryRepositoryProvider);
    final b = ref
        .watch(booksProvider)
        .value
        ?.where((x) => x.id == bookId)
        .firstOrNull;
    final shelves = ref.watch(shelvesProvider).value ?? const <ShelfRow>[];
    if (b == null) return const SizedBox(height: 120);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.s16, 0, Space.s16, Space.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CoverTile(book: b, size: 72),
                const SizedBox(width: Space.s16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        b.title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (b.author.isNotEmpty) Text(b.author),
                      Text(
                        '${b.pageCount} pages · ${_size(b.sizeBytes)}${b.lastPage > 0 ? ' · page ${b.lastPage}' : ''}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.s16),
            Wrap(
              spacing: Space.s8,
              runSpacing: Space.s8,
              children: [
                FilledButton.icon(
                  key: const Key('book-open'),
                  icon: const Icon(Icons.menu_book_outlined),
                  label: Text(b.lastPage > 0 ? 'Continue reading' : 'Read'),
                  onPressed: () {
                    Navigator.pop(context);
                    onOpen();
                  },
                ),
                OutlinedButton.icon(
                  key: const Key('book-favorite'),
                  icon: Icon(b.favorite == 1 ? Icons.star : Icons.star_outline),
                  label: Text(b.favorite == 1 ? 'Unfavourite' : 'Favourite'),
                  onPressed: () => repo.setFavorite(b.id, b.favorite != 1),
                ),
                OutlinedButton.icon(
                  key: const Key('book-edit'),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Edit details'),
                  onPressed: () async {
                    final r = await showDialog<(String, String, String)>(
                      context: context,
                      builder: (_) => _DetailsDialog(
                        title: b.title,
                        author: b.author,
                        tags: tagsToText(decodeTags(b.tags)),
                      ),
                    );
                    if (r != null) {
                      await repo.updateDetails(b.id, title: r.$1, author: r.$2);
                      await repo.setTags(b.id, r.$3);
                    }
                  },
                ),
                OutlinedButton.icon(
                  key: const Key('book-export'),
                  icon: const Icon(Icons.ios_share),
                  label: const Text('Share notes'),
                  onPressed: () async =>
                      onSay(await exportBookNotes(ref, b, copy: false)),
                ),
              ],
            ),
            const SizedBox(height: Space.s16),
            DropdownButtonFormField<String?>(
              key: const Key('book-shelf'),
              initialValue: b.shelfId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Shelf',
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem(value: null, child: Text('No shelf')),
                for (final s in shelves)
                  DropdownMenuItem(value: s.id, child: Text(s.name)),
              ],
              onChanged: (v) => repo.moveToShelf(b.id, v),
            ),
            const SizedBox(height: Space.s8),
            TextButton.icon(
              key: const Key('book-remove'),
              style: TextButton.styleFrom(
                foregroundColor: context.colors.danger,
              ),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Remove from library'),
              onPressed: () async {
                final m = ScaffoldMessenger.maybeOf(context);
                final removed = await ref
                    .read(bookSyncProvider.notifier)
                    .removeBook(b);
                if (!removed) {
                  // the cloud copy could not be deleted, so the book stays (nothing is left behind in the cloud).
                  // A dialog, not a snackbar: a snackbar would cover this sheet's buttons.
                  final err = ref.read(bookSyncProvider).message;
                  ref.read(bookSyncProvider.notifier).clearMessage();
                  if (err != null && context.mounted) {
                    await showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Can\'t remove it yet'),
                        content: Text(err),
                        actions: [
                          FilledButton(
                            key: const Key('remove-error-ok'),
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('OK'),
                          ),
                        ],
                      ),
                    );
                  }
                  return;
                }
                if (context.mounted) Navigator.pop(context);
                m?.hideCurrentSnackBar();
                m?.showSnackBar(
                  SnackBar(
                    content: Text('Removed "${b.title}"'),
                    action: SnackBarAction(
                      label: 'Undo',
                      onPressed: () => repo.restore(b.id),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

String _size(int bytes) => bytes >= 1048576
    ? '${(bytes / 1048576).toStringAsFixed(1)} MB'
    : '${(bytes / 1024).round()} KB';

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.label,
    required this.action,
    this.initial = '',
  });
  final String title, label, action, initial;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _c = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      key: const Key('name-field'),
      controller: _c,
      autofocus: true,
      decoration: InputDecoration(labelText: widget.label),
      onSubmitted: (v) => Navigator.pop(context, v),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const Key('name-ok'),
        onPressed: () => Navigator.pop(context, _c.text),
        child: Text(widget.action),
      ),
    ],
  );
}

class _DetailsDialog extends StatefulWidget {
  const _DetailsDialog({
    required this.title,
    required this.author,
    required this.tags,
  });
  final String title, author, tags;
  @override
  State<_DetailsDialog> createState() => _DetailsDialogState();
}

class _DetailsDialogState extends State<_DetailsDialog> {
  late final _t = TextEditingController(text: widget.title);
  late final _a = TextEditingController(text: widget.author);
  late final _g = TextEditingController(text: widget.tags);
  @override
  void dispose() {
    _t.dispose();
    _a.dispose();
    _g.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit details'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const Key('details-title'),
          controller: _t,
          decoration: const InputDecoration(labelText: 'Title'),
        ),
        TextField(
          key: const Key('details-author'),
          controller: _a,
          decoration: const InputDecoration(labelText: 'Author'),
        ),
        TextField(
          key: const Key('details-tags'),
          controller: _g,
          decoration: const InputDecoration(
            labelText: 'Tags',
            hintText: 'work, to read, safety',
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const Key('details-save'),
        onPressed: _t.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, (_t.text, _a.text, _g.text)),
        child: const Text('Save'),
      ),
    ],
  );
}

/// "N books are in your cloud but not on this phone" with a Download button.
class _CloudBanner extends ConsumerWidget {
  const _CloudBanner();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(cloudOnlyCountProvider).value ?? 0;
    final busy = ref.watch(bookSyncProvider).busy.contains('*download');
    if (n == 0) return const SizedBox.shrink();
    return Container(
      key: const Key('cloud-banner'),
      margin: const EdgeInsets.fromLTRB(
        Space.s16,
        Space.s4,
        Space.s16,
        Space.s8,
      ),
      padding: const EdgeInsets.all(Space.s12),
      decoration: BoxDecoration(
        color: context.colors.accentSoft,
        borderRadius: BorderRadius.circular(Radii.card),
      ),
      child: Row(
        children: [
          const Icon(Icons.cloud_download_outlined),
          const SizedBox(width: Space.s12),
          Expanded(
            child: Text(
              '$n ${n == 1 ? 'book is' : 'books are'} in your cloud but not on this phone.',
            ),
          ),
          TextButton(
            key: const Key('cloud-download'),
            onPressed: busy
                ? null
                : () async {
                    final ctl = ref.read(bookSyncProvider.notifier);
                    await ctl.downloadAll();
                    final m = ref.read(bookSyncProvider).message;
                    if (m != null && context.mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(m)));
                      ctl.clearMessage();
                    }
                  },
            child: Text(busy ? 'Downloading…' : 'Download'),
          ),
        ],
      ),
    );
  }
}

/// Sort order, reading status and tags.
class _FilterSheet extends ConsumerWidget {
  const _FilterSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(libraryUiProvider);
    final ctl = ref.read(libraryUiProvider.notifier);
    final tags = tagCounts(ref.watch(booksProvider).value ?? const <BookRow>[]);
    final t = Theme.of(context).textTheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            Space.s16,
            0,
            Space.s16,
            Space.s16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Sort by', style: t.titleSmall),
              const SizedBox(height: Space.s8),
              Wrap(
                spacing: Space.s8,
                runSpacing: Space.s4,
                children: [
                  for (final s in LibrarySort.values)
                    ChoiceChip(
                      key: Key('sort-${s.name}'),
                      label: Text(s.label),
                      selected: ui.sort == s,
                      onSelected: (_) => ctl.setSort(s),
                    ),
                ],
              ),
              const SizedBox(height: Space.s16),
              Text('Reading status', style: t.titleSmall),
              const SizedBox(height: Space.s8),
              Wrap(
                spacing: Space.s8,
                runSpacing: Space.s4,
                children: [
                  for (final s in ReadStatus.values)
                    ChoiceChip(
                      key: Key('status-${s.name}'),
                      label: Text(s.label),
                      selected: ui.status == s,
                      onSelected: (_) => ctl.setStatus(s),
                    ),
                ],
              ),
              const SizedBox(height: Space.s16),
              Row(
                children: [
                  Expanded(child: Text('Tags', style: t.titleSmall)),
                  if (tags.isNotEmpty)
                    TextButton.icon(
                      key: const Key('manage-tags'),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('Manage'),
                      onPressed: () => showModalBottomSheet<void>(
                        context: context,
                        showDragHandle: true,
                        isScrollControlled: true,
                        builder: (_) => const _TagManager(),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: Space.s8),
              if (tags.isEmpty)
                Text(
                  'No tags yet. Open a book\'s menu → Edit details to add some (for example: work, to read, safety).',
                  style: t.bodySmall,
                )
              else
                Wrap(
                  spacing: Space.s8,
                  runSpacing: Space.s4,
                  children: [
                    for (final (tag, count) in tags)
                      FilterChip(
                        key: Key('tag-filter-$tag'),
                        avatar: TagDot(tag),
                        label: Text('$tag · $count'),
                        selected: ui.tags.any(
                          (x) => x.toLowerCase() == tag.toLowerCase(),
                        ),
                        onSelected: (_) => ctl.toggleTag(tag),
                      ),
                  ],
                ),
              const SizedBox(height: Space.s16),
              Row(
                children: [
                  Expanded(child: Text('Saved views', style: t.titleSmall)),
                  TextButton.icon(
                    key: const Key('save-view'),
                    icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                    label: const Text('Save this view'),
                    onPressed: ui.activeFilters == 0
                        ? null
                        : () async {
                            final name = await showDialog<String>(
                              context: context,
                              builder: (_) => const _NameDialog(
                                title: 'Save this view',
                                label: 'Name (for example: Work to read)',
                                action: 'Save',
                              ),
                            );
                            if (name == null || name.trim().isEmpty) return;
                            ref
                                .read(smartViewsProvider.notifier)
                                .saveCurrent(name, ui);
                          },
                  ),
                ],
              ),
              if (ref.watch(smartViewsProvider).isEmpty)
                Text(
                  'Choose a status and tags above, then save them as a view to come back to in one tap.',
                  style: t.bodySmall,
                )
              else
                Wrap(
                  spacing: Space.s8,
                  runSpacing: Space.s4,
                  children: [
                    for (final v in ref.watch(smartViewsProvider))
                      InputChip(
                        key: Key('view-${v.name}'),
                        label: Text(v.name),
                        onPressed: () => ctl.applyView(v),
                        onDeleted: () => ref
                            .read(smartViewsProvider.notifier)
                            .remove(v.name),
                        deleteButtonTooltipMessage: 'Delete view ${v.name}',
                      ),
                  ],
                ),
              if (ui.activeFilters > 0)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    key: const Key('sheet-clear'),
                    onPressed: ctl.clearFilters,
                    child: const Text('Clear filters'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shown while selecting books: how many, Select all, and what to do with them.
class _SelectionBar extends ConsumerWidget {
  const _SelectionBar({
    required this.selection,
    required this.visible,
    required this.onTags,
    required this.onShelf,
    required this.onFavorite,
    required this.onRemove,
  });
  final Set<String> selection;
  final List<BookRow> visible;
  final Future<void> Function(Set<String>) onTags, onShelf;
  final Future<void> Function(Set<String>, bool) onFavorite;
  final Future<void> Function(Set<String>) onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctl = ref.read(selectionProvider.notifier);
    final all = ref.watch(booksProvider).value ?? const <BookRow>[];
    final chosen = [
      for (final b in all)
        if (selection.contains(b.id)) b,
    ];
    final allFav = chosen.isNotEmpty && chosen.every((b) => b.favorite == 1);
    final n = selection.length;
    final none = n == 0;
    return Material(
      key: const Key('selection-bar'),
      color: context.colors.accentSoft,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.s8,
          vertical: Space.s4,
        ),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Space.s4,
          children: [
            IconButton(
              key: const Key('selection-close'),
              tooltip: 'Done selecting',
              icon: const Icon(Icons.close),
              onPressed: ctl.clear,
            ),
            Text(
              n == 0 ? 'Tap books to select' : '$n selected',
              key: const Key('selection-count'),
            ),
            TextButton(
              key: const Key('selection-all'),
              onPressed: () => ctl.selectAll(visible.map((b) => b.id)),
              child: const Text('Select all'),
            ),
            TextButton.icon(
              key: const Key('bulk-tags'),
              onPressed: none ? null : () => onTags(selection),
              icon: const Icon(Icons.sell_outlined, size: 18),
              label: const Text('Tag'),
            ),
            TextButton.icon(
              key: const Key('bulk-shelf'),
              onPressed: none ? null : () => onShelf(selection),
              icon: const Icon(Icons.shelves, size: 18),
              label: const Text('Shelf'),
            ),
            TextButton.icon(
              key: const Key('bulk-favorite'),
              onPressed: none ? null : () => onFavorite(selection, !allFav),
              icon: Icon(allFav ? Icons.star : Icons.star_outline, size: 18),
              label: Text(allFav ? 'Unfavourite' : 'Favourite'),
            ),
            TextButton.icon(
              key: const Key('bulk-remove'),
              style: TextButton.styleFrom(
                foregroundColor: context.colors.danger,
              ),
              onPressed: none ? null : () => onRemove(selection),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('Remove'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Rename, merge or delete a tag on every book at once.
class _TagManager extends ConsumerWidget {
  const _TagManager();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tags = tagCounts(ref.watch(booksProvider).value ?? const <BookRow>[]);
    final repo = ref.read(libraryRepositoryProvider);
    final ui = ref.read(libraryUiProvider.notifier);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: tags.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(Space.s24),
                child: Text('No tags left.', textAlign: TextAlign.center),
              )
            : ListView(
                shrinkWrap: true,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(
                      Space.s16,
                      0,
                      Space.s16,
                      Space.s8,
                    ),
                    child: Text(
                      'Renaming to a tag that already exists merges the two. Changes apply to every book.',
                    ),
                  ),
                  for (final (tag, count) in tags)
                    ListTile(
                      key: Key('tag-row-$tag'),
                      leading: IconButton(
                        key: Key('tag-color-$tag'),
                        tooltip: 'Choose a colour for #$tag',
                        icon: TagDot(tag, size: 18, outlineIfNone: true),
                        onPressed: () async {
                          final cur = ref.read(tagColorsProvider)[tagKey(tag)];
                          final pick = await pickTagColor(context, tag, cur);
                          if (pick == null) return;
                          ref
                              .read(tagColorsProvider.notifier)
                              .set(tag, pick < 0 ? null : pick);
                        },
                      ),
                      title: Text('#$tag'),
                      subtitle: Text('$count ${count == 1 ? 'book' : 'books'}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            key: Key('tag-rename-$tag'),
                            tooltip: 'Rename or merge',
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () async {
                              final to = await showDialog<String>(
                                context: context,
                                builder: (_) => _NameDialog(
                                  title: 'Rename tag',
                                  label: 'New name',
                                  action: 'Rename',
                                  initial: tag,
                                ),
                              );
                              if (to == null) return;
                              final target = normalizeTags(to).firstOrNull;
                              if (target == null) return;
                              await repo.renameTag(tag, target);
                              ref
                                  .read(tagColorsProvider.notifier)
                                  .rename(tag, target);
                              ref
                                  .read(smartViewsProvider.notifier)
                                  .tagRenamed(tag, target);
                              ui.renameFilterTag(tag, target);
                            },
                          ),
                          IconButton(
                            key: Key('tag-delete-$tag'),
                            tooltip: 'Remove from all books',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: Text('Remove #$tag?'),
                                  content: Text(
                                    'It will be taken off $count ${count == 1 ? 'book' : 'books'}. The books themselves stay.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, false),
                                      child: const Text('Cancel'),
                                    ),
                                    FilledButton(
                                      key: const Key('tag-delete-confirm'),
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text('Remove'),
                                    ),
                                  ],
                                ),
                              );
                              if (ok != true) return;
                              await repo.deleteTag(tag);
                              ui.dropFilterTag(tag);
                              ref
                                  .read(smartViewsProvider.notifier)
                                  .tagDeleted(tag);
                            },
                          ),
                        ],
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
