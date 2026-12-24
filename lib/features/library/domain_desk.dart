import 'dart:convert';

import '../../data/local/app_database.dart';
import 'application/library_controller.dart' show ReadStatus, statusOf;

/// What the user put on the desk: books to read next, in order, and books taken off it (with when each had last been
/// opened: opening it again brings it back).
class DeskState {
  const DeskState({this.queue = const [], this.off = const {}});
  final List<String> queue;
  final Map<String, int> off;

  String encode() => jsonEncode({'queue': queue, 'off': off});

  static DeskState decode(String? raw) {
    try {
      final j = jsonDecode(raw ?? '') as Map<String, dynamic>;
      return DeskState(
        queue: [for (final id in j['queue'] as List? ?? const []) if (id is String) id],
        off: {for (final e in (j['off'] as Map? ?? const {}).entries) if (e.value is int) '${e.key}': e.value as int},
      );
    } catch (_) {
      return const DeskState();
    }
  }
}

/// The desk as it is shown. [open] is the book lying open: the unfinished one opened last, or else the first in line.
typedef Desk = ({BookRow? open, List<BookRow> next, List<BookRow> finished});

/// Books that were begun and left stay in line by themselves, this many at most.
const _begunShown = 6;

Desk deskOf(List<BookRow> books, DeskState s) {
  final by = {for (final b in books) b.id: b};
  bool off(BookRow b) => (s.off[b.id] ?? -1) >= (b.lastOpenedAt ?? 0);
  final begun = [for (final b in books) if (statusOf(b) == ReadStatus.reading && !off(b)) b]..sort((a, b) => (b.lastOpenedAt ?? 0).compareTo(a.lastOpenedAt ?? 0));
  final line = [
    for (final id in s.queue) if (by[id] case final b? when statusOf(b) != ReadStatus.finished) b,
    ...begun.where((b) => !s.queue.contains(b.id)).take(_begunShown),
  ];
  final open = begun.firstOrNull ?? line.firstOrNull;
  return (
    open: open,
    next: [for (final b in line) if (b.id != open?.id) b],
    finished: [for (final b in books) if (statusOf(b) == ReadStatus.finished) b]..sort((a, b) => (b.lastOpenedAt ?? 0).compareTo(a.lastOpenedAt ?? 0)),
  );
}
