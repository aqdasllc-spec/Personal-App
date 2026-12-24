import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:drift/drift.dart' show Value;
import 'package:path/path.dart' as p;

import '../../../data/local/app_database.dart';
import 'vault_service.dart';

class VaultBackupException implements Exception {
  const VaultBackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The vault as one file. Papers go out exactly as they are stored: encrypted. The file opens with the vault passphrase
/// (or recovery code) that was in use when it was made, so it needs no password of its own.
class VaultBackup {
  VaultBackup(this._db, this._service);
  final AppDatabase _db;
  final VaultService _service;
  static const _magic = 'auraaq-vault-backup', _oldMagic = 'folio-vault-backup'; // the old one can still be restored

  Future<File> create(Directory out, DateTime now) async {
    final header = await _service.header();
    if (header == null) throw const VaultBackupException('There is no vault yet.');
    final rows = await _db.select(_db.vaultPapers).get();
    await out.create(recursive: true);
    final day = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final file = File(p.join(out.path, 'Auraaq-vault-$day.auraaqvault'));
    if (await file.exists()) await file.delete();
    final zip = ZipFileEncoder()..create(file.path);
    try {
      final j = utf8.encode(jsonEncode({
        'format': _magic,
        'version': 1,
        'header': header,
        'papers': [for (final r in rows) {'id': r.id, 'sealed': base64Encode(r.sealed)}],
      }));
      zip.addArchiveFile(ArchiveFile('vault.json', j.length, j));
      if (await _service.dir.exists()) {
        await for (final f in _service.dir.list()) {
          if (f is File && f.path.endsWith('.fv')) await zip.addFile(f, 'files/${p.basename(f.path)}', ZipFileEncoder.store);
        }
      }
    } finally {
      await zip.close();
    }
    return file;
  }

  /// Adds what is missing here. On a phone without a vault, this brings the whole vault back (still locked).
  /// Returns how many papers were added.
  Future<int> restore(File file) async {
    final input = InputFileStream(file.path);
    try {
      final Archive zip;
      final Map<String, dynamic> j;
      try {
        zip = ZipDecoder().decodeStream(input);
        j = jsonDecode(utf8.decode(zip.findFile('vault.json')!.content as List<int>)) as Map<String, dynamic>;
        if (j['format'] != _magic && j['format'] != _oldMagic) throw const FormatException();
      } catch (_) {
        throw const VaultBackupException('This is not an Auraaq vault backup.');
      }
      if (j['version'] != 1) throw const VaultBackupException('This backup was made by a newer Auraaq. Update the app first.');
      final header = j['header'] as Map<String, dynamic>, mine = await _service.header();
      if (mine != null && mine['id'] != header['id']) {
        throw const VaultBackupException('This backup belongs to another vault, so it cannot be added to this one.');
      }
      final papers = (j['papers'] as List).cast<Map<String, dynamic>>();
      final idOk = RegExp(r'^[A-Za-z0-9-]{1,64}$');
      await _service.dir.create(recursive: true);
      for (final f in zip.files) {
        final name = p.posix.basename(f.name);
        // only our own file names, so an odd archive cannot write anywhere else
        if (!f.isFile || !f.name.startsWith('files/') || !RegExp(r'^[A-Za-z0-9-]{1,64}\.fv$').hasMatch(name)) continue;
        final to = File(p.join(_service.dir.path, name));
        if (!await to.exists()) await to.writeAsBytes(f.content as List<int>, flush: true);
      }
      final have = {for (final r in await _db.select(_db.vaultPapers).get()) r.id};
      var added = 0;
      await _db.transaction(() async {
        for (final x in papers) {
          final id = x['id'] as String;
          if (have.contains(id) || !idOk.hasMatch(id)) continue;
          await _db.into(_db.vaultPapers).insert(
            VaultPapersCompanion.insert(id: id, sealed: Uint8List.fromList(base64Decode(x['sealed'] as String)), leadDays: const Value('?'), changedAt: DateTime.now().millisecondsSinceEpoch),
          );
          added++;
        }
      });
      if (mine == null) await _service.adoptHeader(header);
      return added;
    } finally {
      await input.close();
    }
  }
}
