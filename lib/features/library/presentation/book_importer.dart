import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/library_controller.dart';
import '../data/folder_scan.dart';
import '../data/library_repository.dart';

/// Adding PDFs, shared by the desk and the list of all books.
mixin BookImporter<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool importing = false;

  /// The shelf new books go on, if one is open.
  String? get importShelf => null;
  void onImported(List<String> ids) {}

  void say(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  Future<void> importFiles() async {
    if (importing) return;
    final paths = await ref.read(pdfPickerProvider)();
    await _addFiles(paths);
  }

  /// Adds every PDF in a folder (and its sub-folders), after asking.
  Future<void> importFolder() async {
    if (importing) return;
    final dir = await ref.read(pdfFolderPickerProvider)();
    if (dir == null || !mounted) return;
    final found = await scanPdfFolder(dir);
    if (!mounted) return;
    if (found == null) {
      say(
        'Could not read that folder. Try "Add PDFs" and select the files instead.',
      );
      return;
    }
    if (found.isEmpty) {
      say('No PDF files in that folder.');
      return;
    }
    final name =
        dir.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty).lastOrNull ??
        dir;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add this folder?'),
        content: Text(
          'Found ${found.length} PDF ${found.length == 1 ? 'file' : 'files'} in "$name" and its sub-folders. Copies are added to your library; your files are not changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('folder-add-confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Add ${found.length}'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _addFiles(found);
  }

  Future<void> _addFiles(List<String> paths) async {
    final repo = ref.read(libraryRepositoryProvider);
    if (paths.isEmpty || !mounted) return;
    setState(() => importing = true);
    var added = 0, dup = 0;
    final fresh = <String>[];
    final bad = <String>[];
    try {
      for (final path in paths) {
        final r = await repo.importPdf(
          path,
          shelfId: importShelf,
        );
        switch (r.status) {
          case ImportStatus.added:
            added++;
            if (r.book case final b?) fresh.add(b.id);
          case ImportStatus.duplicate:
            dup++;
          case ImportStatus.unreadable:
          case ImportStatus.missing:
            bad.add(r.fileName);
        }
      }
    } catch (e) {
      if (mounted) say('Import stopped: $e');
    } finally {
      if (mounted) setState(() => importing = false);
    }
    if (!mounted) return;
    if (fresh.isNotEmpty) onImported(fresh);
    final parts = <String>[
      if (added > 0) 'Added $added ${added == 1 ? 'book' : 'books'}',
      if (dup > 0) '$dup already in your library',
      if (bad.isNotEmpty) 'couldn\'t read ${bad.join(', ')}',
    ];
    if (parts.isNotEmpty) say(parts.join(' · '));
  }
}
