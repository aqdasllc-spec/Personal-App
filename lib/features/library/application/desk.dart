import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../data/local/app_database.dart';
import '../domain_desk.dart';
import 'covers.dart';
import 'library_controller.dart';

const deskKey = 'desk';

class DeskController extends Notifier<DeskState> {
  @override
  DeskState build() {
    Future.microtask(() async {
      try {
        final s = DeskState.decode(await ref.read(syncedStoreProvider).state(deskKey));
        if (ref.mounted) state = s;
      } catch (_) {}
    });
    return const DeskState();
  }

  void _set(DeskState s) {
    state = s;
    try {
      ref.read(syncedStoreProvider).setState(deskKey, s.encode());
    } catch (_) {}
  }

  /// At the end of the line.
  void put(Iterable<String> ids) => _set(DeskState(queue: [...state.queue.where((q) => !ids.contains(q)), ...ids], off: {...state.off}..removeWhere((k, _) => ids.contains(k))));

  void takeOff(BookRow b) => _set(DeskState(queue: [...state.queue]..remove(b.id), off: {...state.off, b.id: b.lastOpenedAt ?? 0}));

  /// The line in a new order.
  void arrange(List<String> ids) => _set(DeskState(queue: ids, off: state.off));
}

final deskProvider = NotifierProvider<DeskController, DeskState>(DeskController.new);

final deskViewProvider = Provider<Desk>((ref) => deskOf(ref.watch(booksProvider).value ?? const [], ref.watch(deskProvider)));

/// A page of a book as a picture, for the open book on the desk. Null when it cannot be drawn.
final deskPageProvider = FutureProvider.autoDispose.family<Uint8List?, (String, int)>((ref, key) async {
  final repo = ref.read(libraryRepositoryProvider);
  final book = await repo.book(key.$1);
  if (book == null || key.$2 < 1 || key.$2 > book.pageCount) return null;
  final file = repo.fileOf(book);
  if (!await file.exists()) return null;
  return ref.read(coverRendererProvider).renderPage(file, key.$2, width: 640);
});
