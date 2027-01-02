import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../../app/providers.dart';
import '../../reminders/reminder_providers.dart' show reminderSchedulerProvider;
import '../../security/key_service.dart';
import '../data/copy_maker.dart';
import '../data/vault_backup.dart';
import '../data/vault_crypto.dart';
import '../data/vault_ports.dart';
import '../data/vault_service.dart';
import '../domain/paper.dart';
import '../domain/paper_reading.dart';
import '../domain/vault_reminders.dart';

final vaultClockProvider = Provider<DateTime Function()>((_) => DateTime.now);
final vaultCryptoProvider = Provider<VaultCrypto>((_) => const VaultCrypto());
final vaultKeyStoreProvider = Provider<KeyStore>((_) => SecureStorageKeyStore());
final paperSourceProvider = Provider<PaperSource>((_) => PhonePaperSource());
final paperReaderProvider = Provider<PaperReader>((_) => PhonePaperReader());
final pageDrawerProvider = Provider<PageDrawer>((_) => RealPageDrawer());
final screenGuardProvider = Provider<ScreenGuard>((_) => PhoneScreenGuard());

/// The vault's own folder, away from the library (never synced, not in the normal backup).
final vaultDirProvider = Provider<Future<Directory> Function()>((_) => () async => Directory(p.join((await getApplicationSupportDirectory()).path, 'vault')));

/// Where a copy waits while it is being shared.
final vaultShareDirProvider = Provider<Future<Directory> Function()>((_) => () async => Directory(p.join((await getTemporaryDirectory()).path, 'vault_share')));

final vaultServiceProvider = FutureProvider<VaultService>((ref) async {
  final store = ref.watch(syncedStoreProvider);
  return VaultService(
    ref.watch(databaseProvider),
    ref.watch(vaultKeyStoreProvider),
    dir: await ref.watch(vaultDirProvider)(),
    readState: store.state,
    writeState: store.setState,
    crypto: ref.watch(vaultCryptoProvider),
    now: ref.watch(vaultClockProvider),
  );
});

enum VaultPhase { loading, none, locked, open }

class VaultState {
  const VaultState({
    this.phase = VaultPhase.loading,
    this.papers = const [],
    this.damaged = 0,
    this.lockAfter = 60,
    this.showNames = false,
    this.blockScreenshots = true,
    this.fingerprint = false,
    this.lastBackup,
    this.drawer,
    this.renewSecrets = false,
  });
  final VaultPhase phase;

  /// Every paper, also archived and deleted ones. Empty unless [phase] is open.
  final List<Paper> papers;
  final int damaged;

  /// Seconds after leaving the vault before it locks.
  final int lockAfter;
  final bool showNames, blockScreenshots, fingerprint;
  final DateTime? lastBackup;

  /// The drawer that was open last; 'all' for all papers.
  final String? drawer;

  /// Opened with the recovery code: a new passphrase and code must be chosen before anything else.
  final bool renewSecrets;

  List<Paper> get active => [for (final x in papers) if (x.active) x];
  Paper? paper(String id) => papers.where((x) => x.id == id).firstOrNull;

  VaultState copyWith({
    VaultPhase? phase,
    List<Paper>? papers,
    int? damaged,
    int? lockAfter,
    bool? showNames,
    bool? blockScreenshots,
    bool? fingerprint,
    DateTime? lastBackup,
    String? Function()? drawer,
    bool? renewSecrets,
  }) => VaultState(
    phase: phase ?? this.phase,
    papers: papers ?? this.papers,
    damaged: damaged ?? this.damaged,
    lockAfter: lockAfter ?? this.lockAfter,
    showNames: showNames ?? this.showNames,
    blockScreenshots: blockScreenshots ?? this.blockScreenshots,
    fingerprint: fingerprint ?? this.fingerprint,
    lastBackup: lastBackup ?? this.lastBackup,
    drawer: drawer == null ? this.drawer : drawer(),
    renewSecrets: renewSecrets ?? this.renewSecrets,
  );
}

final vaultProvider = NotifierProvider<VaultController, VaultState>(VaultController.new);

/// A paper about to be saved: its pages, and what was read from them.
class PaperDraft {
  const PaperDraft({required this.pages, required this.lines, required this.facts, required this.suggestedName});

  /// Each kept file, with its page count.
  final List<({Uint8List bytes, bool isPdf, int pages})> pages;
  final List<PaperLine> lines;
  final PaperFacts facts;
  final String suggestedName;
  int get pageCount => pages.fold(0, (a, x) => a + x.pages);
}

class VaultController extends Notifier<VaultState> {
  Timer? _timer;
  DateTime? _leftAt;
  bool _visible = false, _background = false;
  int _busyOutside = 0;
  bool? _guarded;

  DateTime _now() => ref.read(vaultClockProvider)();
  Future<VaultService> get _svc => ref.read(vaultServiceProvider.future);

  @override
  VaultState build() {
    ref.onDispose(() => _timer?.cancel());
    Future.microtask(_start);
    return const VaultState();
  }

  Future<void> _start() async {
    try {
      final s = await _svc, store = ref.read(syncedStoreProvider);
      final exists = await s.exists();
      final after = int.tryParse(await store.state('vault_lock_after') ?? '');
      final names = await store.state('vault_show_names') == '1';
      final shots = await store.state('vault_block_shots') != '0';
      final backup = int.tryParse(await store.state('vault_last_backup') ?? '');
      final drawer = await store.state('vault_drawer');
      final finger = exists && await s.hasFingerprintKey();
      if (!ref.mounted || state.phase != VaultPhase.loading) return;
      state = VaultState(
        phase: exists ? VaultPhase.locked : VaultPhase.none,
        lockAfter: after ?? 60,
        showNames: names,
        blockScreenshots: shots,
        fingerprint: finger,
        lastBackup: backup == null ? null : DateTime.fromMillisecondsSinceEpoch(backup),
        drawer: drawer == null || drawer.isEmpty ? null : drawer,
      );
      _guard();
      unawaited(ref.read(vaultShareDirProvider)().then(clearShareCopies).catchError((Object _) {}));
      if (exists) await resyncReminders();
    } catch (_) {
      // Home must work even when the vault's folder cannot be reached
    }
  }

  // ---- locking

  /// The vault is on the screen, or no longer.
  void setVisible(bool v) {
    if (v == _visible) return;
    _visible = v;
    _guard();
    v ? _back() : _left();
  }

  void onBackgrounded() {
    if (_background) return;
    _background = true;
    if (_visible) _left();
  }

  void onResumed() {
    if (!_background) return;
    _background = false;
    ref.invalidate(vaultAlertsProvider); // a day may have passed
    if (_visible) _back();
  }

  /// Runs something that leaves the app for a moment (camera, file picker, share sheet) without the vault closing at once.
  /// It still locks when that takes longer than five minutes.
  Future<T> outside<T>(Future<T> Function() f) async {
    _busyOutside++;
    try {
      return await f();
    } finally {
      _busyOutside--;
    }
  }

  Duration get _grace => Duration(seconds: _busyOutside > 0 && state.lockAfter < 300 ? 300 : state.lockAfter);

  void _left() {
    if (state.phase != VaultPhase.open) return;
    _leftAt ??= _now();
    _timer?.cancel();
    if (_grace == Duration.zero) {
      lock();
    } else {
      _timer = Timer(_grace, lock);
    }
  }

  void _back() {
    final at = _leftAt;
    _leftAt = null;
    _timer?.cancel();
    // timers may sleep with the phone, so the clock decides too
    if (at != null && !_now().difference(at).isNegative && _now().difference(at) < _grace) return;
    if (at != null) lock();
  }

  void lock() {
    _timer?.cancel();
    _leftAt = null;
    ref.read(vaultServiceProvider).value?.lock();
    if (state.phase == VaultPhase.open) state = state.copyWith(phase: VaultPhase.locked, papers: const [], damaged: 0, renewSecrets: false);
  }

  void _guard() {
    final on = _visible && state.blockScreenshots;
    if (on == _guarded || (!on && _guarded == null)) return;
    _guarded = on;
    unawaited(ref.read(screenGuardProvider).set(on));
  }

  // ---- setting up and opening

  Future<VaultDraft> prepare(String passphrase) async => (await _svc).prepare(passphrase);

  Future<void> create(VaultDraft d) async {
    final finger = await ref.read(authenticatorProvider).isAvailable();
    await (await _svc).commit(d, fingerprint: finger);
    await _opened(fingerprint: finger);
  }

  Future<void> _opened({bool? fingerprint, bool renew = false}) async {
    final (papers, damaged) = await (await _svc).load();
    if (!ref.mounted) return;
    state = state.copyWith(phase: VaultPhase.open, papers: papers, damaged: damaged, fingerprint: fingerprint ?? await (await _svc).hasFingerprintKey(), renewSecrets: renew);
    if (!_visible || _background) _left();
    await _emptyOldBin();
    await resyncReminders();
  }

  /// True when it opened. False: the check failed or was cancelled.
  Future<bool> openWithFingerprint() async {
    final ok = await outside(() => ref.read(authenticatorProvider).authenticate('Open your vault'));
    if (!ok || !await (await _svc).openWithDeviceKey()) return false;
    await _opened();
    return true;
  }

  /// Throws [WrongSecretException] or [VaultWaitException].
  Future<void> openWithPassphrase(String pass) async {
    await (await _svc).openWithPassphrase(pass);
    await _opened();
  }

  Future<void> openWithCode(String code) async {
    await (await _svc).openWithRecoveryCode(code);
    await _opened(renew: true);
  }

  Future<DateTime?> waitingUntil() async => (await _svc).waitingUntil();
  Future<bool> checkPassphrase(String pass) async => (await _svc).checkPassphrase(pass);
  Future<void> changePassphrase(String next) async => (await _svc).changePassphrase(next);
  Future<(String, Map<String, Object>)> newRecovery() async => (await _svc).newRecovery();
  Future<void> saveRecovery(Map<String, Object> wrap) async {
    await (await _svc).saveRecovery(wrap);
    state = state.copyWith(renewSecrets: false);
  }

  // ---- settings

  Future<void> _set(String key, String v) => ref.read(syncedStoreProvider).setState(key, v);

  Future<void> setLockAfter(int seconds) async {
    state = state.copyWith(lockAfter: seconds);
    await _set('vault_lock_after', '$seconds');
  }

  Future<void> setBlockScreenshots(bool on) async {
    state = state.copyWith(blockScreenshots: on);
    _guard();
    await _set('vault_block_shots', on ? '1' : '0');
  }

  Future<void> setShowNames(bool on) async {
    state = state.copyWith(showNames: on);
    await _set('vault_show_names', on ? '1' : '0');
    final s = await _svc;
    for (final x in state.papers) {
      await s.save(x, shownName: on);
    }
    await resyncReminders();
  }

  Future<bool> setFingerprint(bool on) async {
    if (on && !await outside(() => ref.read(authenticatorProvider).authenticate('Use your fingerprint for the vault'))) return false;
    await (await _svc).setFingerprint(on);
    state = state.copyWith(fingerprint: on);
    return true;
  }

  void setDrawer(String? d) {
    state = state.copyWith(drawer: () => d);
    unawaited(_set('vault_drawer', d ?? ''));
  }

  // ---- papers

  /// Cleans and reads what was scanned or picked. Null when nothing in it can be kept.
  Future<PaperDraft?> read(List<Incoming> incoming) async {
    final drawer = ref.read(pageDrawerProvider), reader = ref.read(paperReaderProvider);
    final pages = <({Uint8List bytes, bool isPdf, int pages})>[];
    final lines = <PaperLine>[];
    var first = 0;
    for (final f in incoming) {
      final Uint8List bytes;
      int count = 1;
      if (f.isPdf) {
        final n = await drawer.pdfPages(f.bytes);
        if (n == null) continue;
        bytes = f.bytes;
        count = n;
      } else {
        final pic = await drawer.cleanPhoto(f.bytes);
        if (pic == null) continue;
        bytes = pic.jpeg;
      }
      pages.add((bytes: bytes, isPdf: f.isPdf, pages: count));
      lines.addAll(await reader.read(bytes, isPdf: f.isPdf, pages: count, firstPage: first, picture: (i) async => f.isPdf ? (await drawer.draw(bytes, isPdf: true, index: i, width: 1800))?.jpeg : bytes));
      first += count;
    }
    if (pages.isEmpty) return null;
    final base = incoming.length == 1 ? p.basenameWithoutExtension(incoming.first.name).replaceAll(RegExp(r'[_\-]+'), ' ').trim() : '';
    // names made by cameras and scanners say nothing
    final junk = base.isEmpty || RegExp(r'^(img|dsc|scan|image|photo|document|picture|cunning|mlkit|screenshot|pxl|whatsapp|\d)', caseSensitive: false).hasMatch(base);
    final text = lines.map((l) => l.text).toList();
    var name = junk ? '' : base;
    if (name.isEmpty) {
      final kind = PaperKind.guess(text.take(12).join(' '));
      if (kind != PaperKind.other) name = kind.label;
    }
    return PaperDraft(pages: pages, lines: lines, facts: readFacts(text, _now()), suggestedName: name);
  }

  Future<Paper> add(PaperDraft d, {required String name, required PaperKind kind, required VaultSection section, required DateTime? expires, required String number, String? replaces}) async {
    final s = await _svc;
    final files = <PaperFile>[];
    final Paper x;
    try {
      for (final f in d.pages) {
        files.add(await s.addFile(f.bytes, isPdf: f.isPdf, pages: f.pages));
      }
      x = Paper(id: const Uuid().v4(), name: name, kind: kind, section: section, expires: expires, number: number, files: files, lines: d.lines, addedAt: _now());
      await s.save(x, shownName: state.showNames);
    } catch (_) {
      await s.deleteFiles(files);
      rethrow;
    }
    if (!ref.mounted) return x;
    if (state.phase == VaultPhase.open) state = state.copyWith(papers: [...state.papers, x]);
    final old = replaces == null ? null : state.paper(replaces);
    if (old != null) await update(old.copyWith(archivedAt: _now));
    await resyncReminders();
    return x;
  }

  Future<void> update(Paper x) async {
    await (await _svc).save(x, shownName: state.showNames);
    if (state.phase == VaultPhase.open) state = state.copyWith(papers: [for (final y in state.papers) y.id == x.id ? x : y]);
    await resyncReminders();
  }

  Future<void> toBin(Paper x) => update(x.copyWith(deletedAt: _now));
  Future<void> bringBack(Paper x) => update(x.copyWith(deletedAt: () => null, archivedAt: () => null));

  Future<void> deleteForever(Paper x) async {
    await (await _svc).deleteForever(x);
    state = state.copyWith(papers: [for (final y in state.papers) if (y.id != x.id) y]);
  }

  Future<void> _emptyOldBin() async {
    for (final x in state.papers) {
      final d = x.deletedAt;
      if (d != null && daysBetween(d, _now()) >= VaultService.binDays) await deleteForever(x);
    }
  }

  /// Page [index] of the whole paper as a picture, or null when it cannot be drawn.
  Future<PagePicture?> page(Paper x, int index, {int width = 1100, List<Cover> covers = const [], String words = ''}) async {
    var first = 0;
    for (final f in x.files) {
      if (index < first + f.pages) {
        final bytes = await (await _svc).readFile(f);
        return ref.read(pageDrawerProvider).draw(bytes, isPdf: f.isPdf, index: index - first, width: width, covers: [for (final c in covers) if (c.page == index) c], words: words);
      }
      first += f.pages;
    }
    return null;
  }

  // ---- sharing

  /// Writes the copy to share. With nothing written across, covered or locked, a single file goes out as it is.
  Future<File> makeCopy(List<Paper> papers, {String words = '', Map<String, List<Cover>> covers = const {}, String password = '', void Function(int done, int total)? onProgress}) async {
    final dir = await ref.read(vaultShareDirProvider)();
    await clearShareCopies(dir);
    await dir.create(recursive: true);
    final base = papers.length == 1 ? papers.single.name : '${papers.length} papers';
    final safe = base.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    final name = safe.isEmpty ? 'Paper' : safe;
    final hidden = covers.values.any((c) => c.isNotEmpty);
    if (papers.length == 1 && papers.single.files.length == 1 && words.trim().isEmpty && !hidden && password.isEmpty) {
      final f = papers.single.files.single;
      final out = File(p.join(dir.path, '$name.${f.isPdf ? 'pdf' : 'jpg'}'));
      return out.writeAsBytes(await (await _svc).readFile(f), flush: true);
    }
    final total = papers.fold(0, (a, x) => a + x.pageCount);
    final pics = <PagePicture>[];
    for (final x in papers) {
      for (var i = 0; i < x.pageCount; i++) {
        final pic = await page(x, i, width: 1500, covers: covers[x.id] ?? const [], words: words);
        if (pic == null) throw StateError('A page of ${x.name} could not be read, so no copy was made.');
        pics.add(pic);
        onProgress?.call(pics.length, total);
      }
    }
    return File(p.join(dir.path, '$name.pdf')).writeAsBytes(await picturesToPdf(pics, password: password), flush: true);
  }

  Future<void> noteShared(List<Paper> papers, String purpose) async {
    for (final x in papers) {
      final now = state.paper(x.id);
      if (now != null) await update(now.copyWith(shares: [...now.shares, ShareNote(_now(), purpose)]));
    }
  }

  // ---- backup

  Future<File> backupFile() async => VaultBackup(ref.read(databaseProvider), await _svc).create(await ref.read(vaultShareDirProvider)(), _now());

  Future<void> noteBackup() async {
    final t = _now();
    state = state.copyWith(lastBackup: t);
    await _set('vault_last_backup', '${t.millisecondsSinceEpoch}');
  }

  /// Returns how many papers were added. A restored vault opens with its own passphrase.
  Future<int> restore(File f) async {
    final n = await VaultBackup(ref.read(databaseProvider), await _svc).restore(f);
    if (state.phase == VaultPhase.open) {
      await _opened();
    } else {
      state = state.copyWith(phase: VaultPhase.locked, fingerprint: await (await _svc).hasFingerprintKey());
    }
    return n;
  }

  // ---- reminders

  Future<void> resyncReminders() async {
    try {
      final list = await (await _svc).lockedView();
      if (!ref.mounted) return;
      ref.invalidate(vaultAlertsProvider);
      await ref.read(reminderSchedulerProvider).replaceVaultReminders(vaultReminders(list, _now()));
    } catch (_) {}
  }
}

/// How many papers have ended or end soon, for the icon in the bar. Works while the vault is locked.
final vaultAlertsProvider = FutureProvider<VaultAlerts>((ref) async {
  final s = await ref.watch(vaultServiceProvider.future);
  return VaultAlerts.of(await s.lockedView(), ref.read(vaultClockProvider)());
});

/// How many papers there are to lose (also while locked).
final vaultPaperCountProvider = FutureProvider<int>((ref) async {
  ref.watch(vaultAlertsProvider); // recounted whenever the papers change
  return (await (await ref.watch(vaultServiceProvider.future)).lockedView()).length;
});

/// One paper with the day it ended: a paper renewed and ended again is news again.
String endedKey(LockedPaper p) => '${p.id}:${p.expires!.year}-${p.expires!.month}-${p.expires!.day}';

/// The ended papers the person has already seen in the open vault; null until it is known.
class VaultSeen extends Notifier<Set<String>?> {
  static const key = 'vault_seen_ended';
  @override
  Set<String>? build() {
    Future.microtask(() async {
      try {
        final v = await ref.read(syncedStoreProvider).state(key);
        if (ref.mounted && state == null) state = {...?v?.split(',')};
      } catch (_) {}
    });
    return null;
  }

  Future<void> look() async {
    try {
      final now = {for (final p in (await ref.read(vaultAlertsProvider.future)).expired) endedKey(p)};
      if (!ref.mounted || (state != null && state!.length == now.length && state!.containsAll(now))) return;
      state = now;
      await ref.read(syncedStoreProvider).setState(key, now.join(','));
    } catch (_) {}
  }
}

final vaultSeenProvider = NotifierProvider<VaultSeen, Set<String>?>(VaultSeen.new);
