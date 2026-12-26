import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../library/application/covers.dart';
import '../library/application/library_controller.dart';
import '../library/data/library_repository.dart';
import '../library/domain_format.dart';
import 'removed_books_sheet.dart';


final storageReportProvider = FutureProvider.autoDispose<StorageReport>((
  ref,
) async {
  // recompute whenever books change (added, removed, synced...)
  ref.watch(booksProvider);
  return ref.watch(libraryRepositoryProvider).storageReport();
});

/// Settings -> Storage: what the library uses on this phone, and ways to free space.
class StorageTiles extends ConsumerWidget {
  const StorageTiles({super.key});

  void _say(BuildContext context, String m) => ScaffoldMessenger.of(context)
      .showSnackBar(
        SnackBar(content: Text(m), behavior: SnackBarBehavior.floating),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(storageReportProvider);
    final t = Theme.of(context).textTheme;
    return report.when(
      // plain text, not a spinner: it resolves in a blink and nothing should animate forever while waiting
      loading: () => const ListTile(
        key: Key('storage-loading'),
        leading: Icon(Icons.storage_outlined),
        title: Text('Reading storage use…'),
      ),
      error: (e, _) => ListTile(
        title: const Text('Couldn\'t read the storage use'),
        subtitle: Text('$e'),
      ),
      data: (r) {
        return Column(
          children: [
            ListTile(
              key: const Key('storage-device'),
              leading: const Icon(Icons.phone_android),
              title: const Text('On this phone'),
              subtitle: Text(
                '${r.bookCount} ${r.bookCount == 1 ? 'book' : 'books'} · ${formatBytes(r.bookBytes)}',
              ),
            ),
            ListTile(
              key: const Key('storage-covers'),
              leading: const Icon(Icons.image_outlined),
              title: const Text('Cover previews'),
              subtitle: Text(
                '${formatBytes(r.coverBytes)} · first pages kept so previews open fast; they are rebuilt when needed',
              ),
              trailing: TextButton(
                key: const Key('storage-clear-covers'),
                onPressed: r.coverBytes == 0
                    ? null
                    : () async {
                        final freed = await ref
                            .read(libraryRepositoryProvider)
                            .clearCovers();
                        ref.invalidate(coverBytesProvider);
                        ref.invalidate(storageReportProvider);
                        if (context.mounted) {
                          _say(context, 'Freed ${formatBytes(freed)}.');
                        }
                      },
                child: const Text('Clear'),
              ),
            ),
            if (r.removedCount > 0)
              ListTile(
                key: const Key('storage-removed'),
                leading: const Icon(Icons.delete_sweep_outlined),
                title: const Text('Recently removed'),
                subtitle: Text(
                  '${r.removedCount} ${r.removedCount == 1 ? 'book' : 'books'} · ${formatBytes(r.removedBytes)} · kept ${binRetention.inDays} days, then deleted for good',
                ),
                trailing: TextButton(
                  key: const Key('storage-review'),
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    showDragHandle: true,
                    isScrollControlled: true,
                    builder: (_) => const RemovedBooksSheet(),
                  ).whenComplete(() => ref.invalidate(storageReportProvider)),
                  child: const Text('Review'),
                ),
              ),
            if (r.largest.isNotEmpty)
              ExpansionTile(
                key: const Key('storage-largest'),
                leading: const Icon(Icons.bar_chart),
                title: const Text('Largest books'),
                children: [
                  for (final b in r.largest)
                    ListTile(
                      key: Key('storage-book-${b.id}'),
                      dense: true,
                      title: Text(
                        b.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Text(formatBytes(b.sizeBytes), style: t.bodySmall),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}
