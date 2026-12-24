import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../data/local/app_database.dart';
import '../../security/key_service.dart';
import '../domain/paper.dart';
import 'vault_crypto.dart';

class VaultLockedException implements Exception {
  const VaultLockedException();
  @override
  String toString() => 'The vault is locked.';
}

/// Too many wrong tries: wait until [until] (the fingerprint still works).
class VaultWaitException implements Exception {
  const VaultWaitException(this.until);
  final DateTime until;
}

/// A new vault whose recovery code has not been confirmed yet. Nothing is saved until [VaultService.commit].
class VaultDraft {
  const VaultDraft(this._key, this._passWrap, this.recoveryCode, this._recWrap);
  final Uint8List _key;
  final Map<String, Object> _passWrap, _recWrap;
  final String recoveryCode;
}

/// What the app may know while the vault is locked: when papers end, not what they are.
class LockedPaper {
  const LockedPaper({required this.id, required this.expires, required this.leadDays, this.name});
  final String id;
  final DateTime? expires;
  final List<int> leadDays;

  /// Only when the person chose "Show paper names on Home".
  final String? name;
}

/// Keeps the papers. Everything readable is encrypted with the vault key, which is in memory only while the vault is open.
class VaultService {
  VaultService(this._db, this._keys, {required this.dir, required this.readState, required this.writeState, this.crypto = const VaultCrypto(), DateTime Function()? now})
    : _now = now ?? DateTime.now;

  static const headerKey = 'vault_header', _failKey = 'vault_fails', deviceKey = 'auraaq.vault.key.v1';
  static const maxTries = 5, waitAfterTries = Duration(minutes: 30), binDays = 30;

  final AppDatabase _db;
  final KeyStore _keys;

  /// Where the encrypted page files are.
  final Directory dir;
  final Future<String?> Function(String key) readState;
  final Future<void> Function(String key, String value) writeState;
  final VaultCrypto crypto;
  final DateTime Function() _now;
  Uint8List? _key;

  bool get isOpen => _key != null;

  /// A copy, so that locking (which wipes the key) cannot spoil a save that is still running.
  Uint8List get _k => Uint8List.fromList(_key ?? (throw const VaultLockedException()));

  Future<Map<String, dynamic>?> header() async {
    final h = await readState(headerKey);
    return h == null || h.isEmpty ? null : jsonDecode(h) as Map<String, dynamic>;
  }

  Future<bool> exists() async => await header() != null;

  // ---- setting up

  Future<VaultDraft> prepare(String passphrase) async {
    final key = VaultCrypto.random(32), code = RecoveryCode.create();
    return VaultDraft(key, await crypto.wrap(key, passphrase, 'pass'), code, await crypto.wrap(key, code, 'recovery'));
  }

  Future<void> commit(VaultDraft d, {required bool fingerprint}) async {
    if (await exists()) throw StateError('A vault already exists.');
    await _saveHeader({'v': 1, 'id': const Uuid().v4(), 'pass': d._passWrap, 'recovery': d._recWrap, 'check': base64Encode(await crypto.seal(d._key, utf8.encode('auraaq'), 'check')), 'passAt': _now().millisecondsSinceEpoch});
    _key = d._key;
    await setFingerprint(fingerprint);
  }

  Future<void> _saveHeader(Map<String, dynamic> h) => writeState(headerKey, jsonEncode(h));

  /// Takes over the vault of a backup (only where there is none).
  Future<void> adoptHeader(Map<String, dynamic> h) async {
    if (await exists()) throw StateError('A vault already exists.');
    if (h['pass'] is! Map || h['recovery'] is! Map || h['check'] is! String) throw const DamagedVaultException();
    await _keys.delete(deviceKey);
    await _saveHeader(h);
  }

  // ---- opening and locking

  Future<bool> hasFingerprintKey() async => await _keys.read(deviceKey) != null;

  /// Keeps (or removes) a copy of the vault key in the phone's secure storage, used after a fingerprint check.
  Future<void> setFingerprint(bool on) async {
    if (on) {
      await _keys.write(deviceKey, base64Encode(_k));
    } else {
      await _keys.delete(deviceKey);
    }
  }

  /// Call only after the phone has checked the fingerprint.
  Future<bool> openWithDeviceKey() async {
    final k = await _keys.read(deviceKey);
    if (k == null) return false;
    final key = Uint8List.fromList(base64Decode(k));
    if (key.length != 32 || !await _fits(key)) return false;
    _key = key;
    await writeState(_failKey, '');
    return true;
  }

  /// A key left over from another vault (say, after restoring a backup) must not be used.
  Future<bool> _fits(Uint8List key) async {
    final check = (await header())?['check'];
    if (check is! String) return false;
    try {
      await crypto.open(key, base64Decode(check), 'check');
      return true;
    } on DamagedVaultException {
      return false;
    }
  }

  Future<void> openWithPassphrase(String passphrase) => _openWith('pass', passphrase);

  /// Opens with the recovery code. The caller then asks for a new passphrase and shows a new code.
  Future<void> openWithRecoveryCode(String typed) => _openWith('recovery', RecoveryCode.normalise(typed));

  Future<(int, DateTime?)> _fails() async {
    final s = await readState(_failKey);
    if (s == null || s.isEmpty) return (0, null);
    final a = s.split('|');
    return (int.tryParse(a[0]) ?? 0, a.length > 1 && a[1].isNotEmpty ? DateTime.fromMillisecondsSinceEpoch(int.parse(a[1])) : null);
  }

  /// Until when tries are refused, or null.
  Future<DateTime?> waitingUntil() async {
    final (_, until) = await _fails();
    return until != null && until.isAfter(_now()) ? until : null;
  }

  Future<Uint8List> _unwrap(String which, String secret) async {
    final h = await header();
    if (h == null) throw StateError('No vault yet.');
    final wait = await waitingUntil();
    if (wait != null) throw VaultWaitException(wait);
    var (n, until) = await _fails();
    if (until != null) n = 0; // the wait is over: a fresh set of tries
    // counted before the check, so closing the app during it does not give a free try
    await writeState(_failKey, '${n + 1}|${n + 1 >= maxTries ? _now().add(waitAfterTries).millisecondsSinceEpoch : ''}');
    final key = await crypto.unwrap(h[which] as Map<String, dynamic>, secret, which);
    await writeState(_failKey, '');
    return key;
  }

  Future<void> _openWith(String which, String secret) async => _key = await _unwrap(which, secret);

  /// True when [passphrase] is the right one (asked again before important changes).
  Future<bool> checkPassphrase(String passphrase) async {
    try {
      await _unwrap('pass', passphrase);
      return true;
    } on WrongSecretException {
      return false;
    }
  }

  void lock() {
    _key?.fillRange(0, 32, 0);
    _key = null;
  }

  Future<void> changePassphrase(String next) async {
    final w = await crypto.wrap(_k, next, 'pass');
    await _saveHeader({...(await header())!, 'pass': w, 'passAt': _now().millisecondsSinceEpoch});
  }

  /// Makes a new code; the old one stops working once [saveRecovery] is called with the result.
  Future<(String, Map<String, Object>)> newRecovery() async {
    final code = RecoveryCode.create();
    return (code, await crypto.wrap(_k, code, 'recovery'));
  }

  Future<void> saveRecovery(Map<String, Object> wrap) async => _saveHeader({...(await header())!, 'recovery': wrap});

  // ---- papers

  Future<List<LockedPaper>> lockedView() async => [
    for (final r in await (_db.select(_db.vaultPapers)..where((t) => t.state.equals(0))).get())
      LockedPaper(
        id: r.id,
        expires: dayFromKey(r.expiresDay),
        leadDays: [for (final x in r.leadDays.split(',')) ?int.tryParse(x)],
        name: r.shownName,
      ),
  ];

  /// Every paper; ones that cannot be opened are counted, never dropped silently.
  Future<(List<Paper>, int)> load() async {
    final out = <Paper>[];
    var damaged = 0;
    final key = _k;
    for (final r in await _db.select(_db.vaultPapers).get()) {
      try {
        final j = utf8.decode(await crypto.open(key, r.sealed, 'paper:${r.id}'));
        final paper = Paper.fromJson(r.id, jsonDecode(j) as Map<String, dynamic>);
        out.add(paper);
        // rows restored from a backup carry nothing readable: fill in what reminders need
        if (r.expiresDay != _dayOf(paper) || r.state != _stateOf(paper) || r.leadDays != _leadOf(paper)) await save(paper, shownName: r.shownName != null);
      } on VaultLockedException {
        rethrow;
      } catch (_) {
        damaged++;
      }
    }
    return (out, damaged);
  }

  static int? _dayOf(Paper x) => x.expires == null ? null : dayKeyOf(x.expires!);
  static int _stateOf(Paper x) => x.deletedAt != null ? 2 : (x.archivedAt != null ? 1 : 0);
  static String _leadOf(Paper x) => x.kind.leadDays.join(',');

  Future<void> save(Paper x, {required bool shownName}) async {
    final sealed = await crypto.seal(_k, Uint8List.fromList(utf8.encode(jsonEncode(x.toJson()))), 'paper:${x.id}');
    await _db.into(_db.vaultPapers).insertOnConflictUpdate(
      VaultPapersCompanion.insert(
        id: x.id,
        sealed: sealed,
        expiresDay: Value(_dayOf(x)),
        leadDays: Value(_leadOf(x)),
        state: Value(_stateOf(x)),
        shownName: Value(shownName ? x.name : null),
        changedAt: _now().millisecondsSinceEpoch,
      ),
    );
  }

  File _file(String id) => File(p.join(dir.path, '$id.fv'));

  Future<PaperFile> addFile(Uint8List bytes, {required bool isPdf, required int pages}) async {
    final id = const Uuid().v4();
    final sealed = await crypto.seal(_k, bytes, 'file:$id');
    await dir.create(recursive: true);
    final part = File('${_file(id).path}.part');
    await part.writeAsBytes(sealed, flush: true);
    await part.rename(_file(id).path);
    return PaperFile(id: id, isPdf: isPdf, pages: pages, bytes: bytes.length);
  }

  Future<Uint8List> readFile(PaperFile f) async {
    final file = _file(f.id);
    if (!await file.exists()) throw const DamagedVaultException();
    return crypto.open(_k, await file.readAsBytes(), 'file:${f.id}');
  }

  Future<void> deleteFiles(Iterable<PaperFile> files) async {
    for (final f in files) {
      final x = _file(f.id);
      if (await x.exists()) await x.delete();
    }
  }

  Future<void> deleteForever(Paper x) async {
    await (_db.delete(_db.vaultPapers)..where((t) => t.id.equals(x.id))).go();
    await deleteFiles(x.files);
  }

  Future<int> count() async => (await _db.select(_db.vaultPapers).get()).length;
}
