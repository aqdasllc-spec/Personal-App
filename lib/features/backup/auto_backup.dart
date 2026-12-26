import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../vault/application/vault_controller.dart' show vaultKeyStoreProvider;
import 'backup_controller.dart';

/// The folder on the phone the weekly backup goes to.
abstract class BackupFolderPort {
  bool get available;

  /// Its name; null when none is chosen or it may no longer be written to.
  Future<String?> folder();

  /// Lets the owner choose one. Null when they went back.
  Future<String?> pick();

  /// Copies [file] into it and keeps the newest [keep] of those saved this way.
  Future<void> save(File file, {required int keep});
}

class AndroidBackupFolder implements BackupFolderPort {
  static const _ch = MethodChannel('auraaq/backup');
  @override
  bool get available => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  @override
  Future<String?> folder() => _ch.invokeMethod<String>('folder');
  @override
  Future<String?> pick() => _ch.invokeMethod<String>('pick');
  @override
  Future<void> save(File file, {required int keep}) => _ch.invokeMethod<void>('save', {'path': file.path, 'name': file.uri.pathSegments.last, 'keep': keep});
}

final backupFolderProvider = Provider<BackupFolderPort>((_) => AndroidBackupFolder());

/// How often, and how many are kept.
const autoBackupEvery = Duration(days: 7), autoBackupKeep = 2;

class AutoBackup {
  const AutoBackup({this.on = false, this.folder, this.at, this.problem, this.busy = false});
  final bool on, busy;
  final String? folder;

  /// When the last one was saved.
  final DateTime? at;

  /// Why the last try failed.
  final String? problem;

  bool due(DateTime now) => on && (at == null || now.difference(at!) >= autoBackupEvery || at!.isAfter(now));
}

/// The weekly backup: when Auraaq is open and the last one is a week old, a new one is written into the chosen folder.
class AutoBackupController extends Notifier<AutoBackup> {
  static const key = 'auto_backup', passwordKey = 'auto_backup_password';
  late Future<void> ready;

  @override
  AutoBackup build() {
    ready = Future.microtask(() async {
      if (!ref.read(backupFolderProvider).available) return;
      try {
        final raw = await ref.read(syncedStoreProvider).state(key);
        if (raw == null || !ref.mounted) return;
        final j = jsonDecode(raw) as Map<String, dynamic>, at = j['at'];
        state = AutoBackup(on: j['on'] == true, folder: j['folder'] as String?, at: at is int ? DateTime.fromMillisecondsSinceEpoch(at) : null, problem: j['problem'] as String?);
      } catch (_) {}
    });
    return const AutoBackup();
  }

  Future<void> _keep(AutoBackup v) async {
    if (!ref.mounted) return;
    state = v;
    await ref.read(syncedStoreProvider).setState(key, jsonEncode({'on': v.on, 'folder': v.folder, 'at': v.at?.millisecondsSinceEpoch, 'problem': v.problem}));
  }

  /// Chooses the folder and makes the first one now. [password] is kept in the phone's own safe store. False when no
  /// folder was chosen.
  Future<bool> turnOn(String? password) async {
    await ready;
    final folder = await ref.read(backupFolderProvider).pick();
    if (folder == null || !ref.mounted) return false;
    final keys = ref.read(vaultKeyStoreProvider);
    password == null || password.isEmpty ? await keys.delete(passwordKey) : await keys.write(passwordKey, password);
    await _keep(AutoBackup(on: true, folder: folder));
    await run();
    return true;
  }

  Future<void> turnOff() async {
    await ready;
    await ref.read(vaultKeyStoreProvider).delete(passwordKey);
    await _keep(AutoBackup(folder: state.folder, at: state.at));
  }

  /// Called when the app opens or comes back.
  Future<void> runIfDue({DateTime? now}) async {
    await ready;
    if (ref.mounted && state.due(now ?? DateTime.now())) await run();
  }

  Future<void> run() async {
    if (state.busy || !state.on) return;
    final was = state;
    state = AutoBackup(on: true, folder: was.folder, at: was.at, busy: true);
    File? file;
    try {
      final port = ref.read(backupFolderProvider), store = ref.read(syncedStoreProvider);
      final folder = await port.folder();
      if (folder == null) throw PlatformException(code: 'folder');
      final password = await ref.read(vaultKeyStoreProvider).read(passwordKey);
      file = await ref.read(backupServiceProvider).create(await ref.read(backupTempDirProvider)(), password: password);
      await port.save(file, keep: autoBackupKeep);
      final at = DateTime.now();
      await store.setState(lastBackupKey, '${at.millisecondsSinceEpoch}');
      if (!ref.mounted) return;
      ref.invalidate(lastBackupProvider);
      await _keep(AutoBackup(on: true, folder: folder, at: at));
    } catch (e) {
      debugPrint('The weekly backup failed: $e');
      final gone = e is PlatformException && e.code == 'folder';
      await _keep(AutoBackup(on: true, folder: was.folder, at: was.at, problem: gone ? 'The folder cannot be reached. Choose it again.' : 'The last try failed. Is there enough free space?'));
    } finally {
      try {
        await file?.delete();
      } catch (_) {}
    }
  }
}

final autoBackupProvider = NotifierProvider<AutoBackupController, AutoBackup>(AutoBackupController.new);
