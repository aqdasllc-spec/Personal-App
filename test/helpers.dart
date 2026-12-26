import 'dart:async';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:auraaq/features/quran/prayer/qibla_page.dart' show Heading, headingStreamProvider;
import 'package:auraaq/features/security/key_service.dart';
import 'package:auraaq/features/vault/application/vault_controller.dart';
import 'package:auraaq/features/vault/data/copy_maker.dart';
import 'package:auraaq/features/vault/data/vault_crypto.dart';
import 'package:auraaq/features/vault/data/vault_ports.dart';
import 'package:auraaq/features/vault/domain/paper.dart';
import 'package:image/image.dart' as img;
import 'package:auraaq/features/library/application/covers.dart';
import 'package:auraaq/features/library/data/cover_renderer.dart';
import 'package:auraaq/features/backup/backup_service.dart';
import 'package:flutter/material.dart';
import 'package:auraaq/features/library/application/book_sync.dart';
import 'package:auraaq/features/library/application/library_controller.dart';
import 'package:auraaq/features/library/application/reader_prefs.dart';
import 'package:auraaq/features/library/application/ocr_controller.dart';
import 'package:auraaq/features/library/data/ocr.dart';
import 'package:auraaq/features/library/presentation/page_thumbs.dart';
import 'package:auraaq/features/library/application/export_ink.dart';
import 'package:auraaq/features/library/data/ink_export.dart';
import 'package:auraaq/features/library/data/media_controls.dart';
import 'package:auraaq/features/library/application/export_notes.dart' show shareFileProvider;
import 'package:auraaq/features/backup/backup_controller.dart' show backupTempDirProvider;
import 'package:auraaq/features/library/data/speech.dart';
import 'package:auraaq/features/library/application/read_aloud.dart';
import 'package:auraaq/features/library/domain_highlights.dart';
import 'package:auraaq/features/library/domain_ink.dart';
import 'package:auraaq/features/library/data/cloud_books.dart';
import 'package:auraaq/features/library/data/library_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:auraaq/app/router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:auraaq/app/book_show.dart';
import 'package:auraaq/app/app.dart';
import 'package:auraaq/app/quick_actions.dart';
import 'package:auraaq/app/providers.dart';
import 'package:auraaq/app/sync_controller.dart';
import 'package:auraaq/data/local/app_database.dart';
import 'package:auraaq/data/local/database_opener.dart';
import 'package:auraaq/data/sync/in_memory_transport.dart';
import 'package:auraaq/data/sync/synced_store.dart';
import 'package:auraaq/data/sync/sync_service.dart';
import 'package:auraaq/features/auth/auth_repository.dart';
import 'package:auraaq/features/security/app_lock.dart';
import 'package:auraaq/features/quran/application/quran_audio.dart';
import 'package:auraaq/features/quran/prayer/masjid_bank.dart';
import 'package:auraaq/features/quran/prayer/masjid_quiet.dart';
import 'package:auraaq/features/quran/prayer/always_on.dart';
import 'package:auraaq/features/quran/prayer/battery.dart';
import 'package:auraaq/features/quran/prayer/prayer_voice.dart';
import 'package:auraaq/features/quran/presentation/quran_style.dart' show QuranTranslation;
import 'package:auraaq/features/library/application/open_with.dart';
import 'package:auraaq/features/library/data/pdf_outline.dart';
import 'package:auraaq/features/library/application/search_all.dart' show BookTextCache, bookTextCacheProvider;
import 'package:auraaq/features/quran/prayer/prayer_ringer.dart';
import 'package:auraaq/features/quran/prayer/occasion.dart';
import 'package:auraaq/features/quran/prayer/prayer_providers.dart' show notificationAnswersProvider;
import 'package:auraaq/features/planner/domain/reminders.dart';
import 'package:sync_engine/sync_engine.dart';

/// Reads "pages=N" from the file's text instead of running a PDF engine.
class FakePdfInspector implements PdfInspector {
  @override
  Future<PdfInfo?> inspect(String path) async {
    final text = await File(path).readAsString();
    final m = RegExp(r'pages=(\d+)').firstMatch(text);
    return m == null ? null : PdfInfo(pageCount: int.parse(m.group(1)!));
  }
}

/// In-memory cloud shelf. Hold uploads with [gate]; make the next call fail with [failWith].
class FakeCloudBooks implements CloudBooks {
  final files = <String, List<int>>{};
  final meta = <String, CloudBook>{};
  Completer<void>? gate;
  String? failWith;
  int uploads = 0, removes = 0;

  Future<void> _maybeFail() async {
    final g = gate;
    if (g != null) await g.future;
    final f = failWith;
    if (f != null) {
      failWith = null;
      throw CloudException(f);
    }
  }

  @override
  Future<void> upload(CloudBook book, File file) async {
    await _maybeFail();
    uploads++;
    files[book.id] = await file.readAsBytes();
    meta[book.id] = book;
  }

  @override
  Future<void> remove(String bookId) async {
    await _maybeFail();
    removes++;
    files.remove(bookId);
    meta.remove(bookId);
  }

  @override
  Future<List<CloudBook>> list() async => meta.values.toList();

  @override
  Future<void> download(String bookId, File destination) async {
    await _maybeFail();
    await destination.writeAsBytes(files[bookId]!);
  }
}

/// A real 1x1 PNG so Image.memory has something valid to decode.
final fakePng = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

class FakeCoverRenderer extends CoverRenderer {
  int calls = 0;
  Uint8List? bytes = fakePng;
  @override
  Future<Uint8List?> renderPage(File pdf, int number, {int width = 420}) async {
    calls++;
    return bytes;
  }
}

/// Records what the reader asked of the phone (orientation lock, full screen, screen-on).
class FakeReaderSystem implements ReaderSystem {
  final orientations = <ReaderOrientation>[];
  final immersive = <bool>[];
  int restores = 0;
  @override
  void setOrientation(ReaderOrientation o) => orientations.add(o);
  @override
  void setImmersive(bool on) => immersive.add(on);
  @override
  void restore() => restores++;
}

const fastPasswordCheck = AppPasswordCheck(VaultCrypto(VaultKdf(memoryKiB: 64, iterations: 1, isolate: false)));

class FakeAuthenticator implements Authenticator {
  bool available = true;
  bool succeed = true;
  int calls = 0;
  @override
  Future<bool> isAvailable() async => available;
  @override
  Future<bool> authenticate(String reason) async {
    calls++;
    return succeed;
  }
}

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository([AppSession initial = const SignedOutSession()]) : _current = initial;
  AppSession _current;
  Object? failWith;
  bool confirmationRequired = false;
  final calls = <String>[];
  final _c = StreamController<AppSession>.broadcast();
  @override
  AppSession get current => _current;
  @override
  Stream<AppSession> get changes => _c.stream;
  void _set(AppSession s) {
    _current = s;
    _c.add(s);
  }

  @override
  Future<void> signIn(String email, String password) async {
    calls.add('signIn:$email');
    if (failWith != null) throw failWith!;
    _set(SignedInSession(userId: 'u1', email: email));
  }

  @override
  Future<bool> signUp(String email, String password) async {
    calls.add('signUp:$email');
    if (failWith != null) throw failWith!;
    if (confirmationRequired) return false;
    _set(SignedInSession(userId: 'u1', email: email));
    return true;
  }

  @override
  Future<void> signOut() async => _set(const SignedOutSession());
  @override
  Future<void> continueLocalOnly() async => _set(const LocalOnlySession());
  @override
  bool cloudAvailable = true;
  @override
  Future<void> leaveLocalOnly() async {
    calls.add('leaveLocalOnly');
    _set(const SignedOutSession());
  }
}

/// Tests intentionally create several in-memory databases.
void quietDrift() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

/// Reads "pages" from a table instead of a picture.
class FakeRecognizer implements PageRecognizer {
  FakeRecognizer(this.pages);
  final Map<int, List<OcrLine>> pages;
  final asked = <int>[];
  Completer<void>? gate; // set to hold recognition until completed
  @override
  Future<RecognizedPage?> recognize(File pdf, int page) async {
    asked.add(page);
    if (gate != null) await gate!.future;
    final l = pages[page];
    return l == null ? null : RecognizedPage(l);
  }

  @override
  Future<void> close() async {}
}

class FakeSpeechEngine implements SpeechEngine {
  final spoken = <String>[];
  final rates = <double>[];
  int stops = 0;
  @override
  Future<void> speak(String text) async {
    spoken.add(text);
    await Future<void>.delayed(Duration.zero);
  }

  @override
  Future<void> stop() async => stops++;
  @override
  Future<void> setRate(double f) async => rates.add(f);
  @override
  Future<void> dispose() async {}

  /// Voices the "phone" offers, and the ones chosen (null = default).
  List<VoiceInfo> installed = const [
    VoiceInfo('en-us-x-aaa-local', 'en-US'),
    VoiceInfo('en-gb-x-bbb-local', 'en-GB'),
    VoiceInfo('hi-in-x-ccc-local', 'hi-IN'),
  ];
  final chosen = <VoiceInfo?>[];
  @override
  Future<List<VoiceInfo>> voices() async => installed;
  @override
  Future<void> setVoice(VoiceInfo? voice) async => chosen.add(voice);
}

/// Quran recitation without sound: remembers the queue and lets a test move through it.
class FakeAyahPlayer implements AyahPlayer {
  List<Uri> queue = const [];
  int current = 0;
  bool playing = false;
  @override
  double progress = 0;
  final _index = StreamController<int?>.broadcast();
  final _phase = StreamController<PlayerPhase>.broadcast();

  @override
  Future<void> setQueue(List<Uri> urls, {int start = 0}) async {
    queue = urls;
    current = start;
    _index.add(start);
  }

  @override
  Future<void> play() async {
    playing = true;
    _phase.add(PlayerPhase.playing);
  }

  @override
  Future<void> pause() async {
    playing = false;
    _phase.add(PlayerPhase.paused);
  }

  @override
  Future<void> stop() async {
    playing = false;
    _phase.add(PlayerPhase.idle);
  }

  @override
  Future<void> seekToIndex(int i) async {
    current = i;
    _index.add(i);
  }

  /// The current file finished: the next one starts (or, after the last, playback ends).
  void finishCurrent() {
    if (current + 1 < queue.length) {
      current++;
      _index.add(current);
    } else {
      playing = false;
      _phase.add(PlayerPhase.finished);
    }
  }

  @override
  Stream<int?> get index => _index.stream;
  @override
  Stream<PlayerPhase> get phase => _phase.stream;
  @override
  Future<void> dispose() async {}
}

class FakeMediaControls implements MediaControls {
  /// One entry per update: "title|subtitle|playing"; "hide" when removed.
  final log = <String>[];
  Future<void> Function()? onPlay, onPause, onStop, onNext, onPrevious;
  @override
  Future<void> show({
    required String title,
    required String subtitle,
    required bool playing,
    required Future<void> Function() onPlay,
    required Future<void> Function() onPause,
    required Future<void> Function() onStop,
    required Future<void> Function() onNext,
    required Future<void> Function() onPrevious,
  }) async {
    log.add('$title|$subtitle|${playing ? 'playing' : 'paused'}');
    this.onPlay = onPlay;
    this.onPause = onPause;
    this.onStop = onStop;
    this.onNext = onNext;
    this.onPrevious = onPrevious;
  }

  @override
  Future<void> hide() async => log.add('hide');
}

/// "Draws" every page as the same tiny picture (a 1x1 PNG); pages in [missing] cannot be drawn.
class FakePageImager implements PageImager {
  FakePageImager({this.missing = const {}});
  final Set<int> missing;
  final asked = <int>[];
  static final Uint8List onePixel = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');
  @override
  Future<Uint8List?> png(File pdf, int page, {int width = 1100}) async {
    asked.add(page);
    return missing.contains(page) ? null : onePixel;
  }

  @override
  Future<void> close() async {}
}

class FakePageTexts implements PageTextReader {
  FakePageTexts(this.pages, {this.byBook = const {}});
  final Map<int, String> pages;

  /// Texts for particular books (by book id, the file is named `<id>.pdf`); other books use [pages].
  final Map<String, Map<int, String>> byBook;
  int reads = 0;
  @override
  Future<String?> textOf(File pdf, int page) async {
    reads++;
    final id = pdf.uri.pathSegments.last.replaceAll('.pdf', '');
    return byBook.containsKey(id) ? byBook[id]![page] : pages[page];
  }
}

class FakeQuickActions implements QuickActionsPort {
  List<QuickAction> items = const [];
  void Function(String)? tap;
  @override
  void start(List<QuickAction> items, void Function(String type) onAction) {
    this.items = items;
    tap = onAction;
  }
}

class FakeProbe implements TextProbe {
  FakeProbe(this.result);
  bool? result;
  @override
  Future<bool?> hasText(File pdf) async => result;
}

/// Gives the pages a test puts in [next]; `pdf:3` in the bytes means a PDF of 3 pages.
class FakePaperSource implements PaperSource {
  List<Incoming> next = const [];
  @override
  bool get canScan => true;
  @override
  Future<List<Incoming>> scan() async => next;
  @override
  Future<List<Incoming>> files() async => next;
  @override
  Future<List<Incoming>> photos() async => next;
}

class FakePaperReader implements PaperReader {
  List<PaperLine> lines = const [];
  @override
  Future<List<PaperLine>> read(Uint8List file, {required bool isPdf, required int pages, required int firstPage, required Future<Uint8List?> Function(int index) picture}) async => lines;
}

class FakePageDrawer implements PageDrawer {
  /// What was asked of each drawn page: covers and words.
  final drawn = <({int index, List<Cover> covers, String words})>[];
  static final _pic = PagePicture(img.encodeJpg(img.fill(img.Image(width: 140, height: 100), color: img.ColorRgb8(238, 232, 214))), 140, 100);
  @override
  Future<int?> pdfPages(Uint8List pdf) async => int.tryParse(String.fromCharCodes(pdf).split('pages=').last);
  @override
  Future<PagePicture?> cleanPhoto(Uint8List photo) async => String.fromCharCodes(photo) == 'broken' ? null : _pic;
  @override
  Future<PagePicture?> draw(Uint8List file, {required bool isPdf, required int index, int width = 1500, List<Cover> covers = const [], String words = ''}) async {
    drawn.add((index: index, covers: covers, words: words));
    return _pic;
  }
}

class FakeScreenGuard implements ScreenGuard {
  final log = <bool>[];
  @override
  bool get supported => true;
  @override
  Future<void> set(bool on) async => log.add(on);
}

class TestEnv {
  TestEnv._(this.db, this.store, this.authenticator, this.auth, this.sync, this.transport, this.server);
  final AppDatabase db;
  final SyncedStore store;
  final FakeAuthenticator authenticator;
  final FakeAuthRepository auth;
  final SyncService? sync;
  final InMemoryTransport? transport;
  final FakeServer? server;

  static Future<TestEnv> create({AppSession session = const LocalOnlySession(), bool lockEnabled = false, bool withSync = false, bool showWelcome = false, String? lockPassword}) async {
    quietDrift();
    final db = openInMemory();
    final store = await SyncedStore.open(db, deviceId: 'test-device');
    if (!showWelcome) await store.setState('welcome_done', '1'); // the first-run tour would cover every other test
    final server = withSync ? FakeServer() : null;
    final transport = withSync ? InMemoryTransport(server!) : null;
    return TestEnv._(db, store, FakeAuthenticator(), FakeAuthRepository(session), withSync ? SyncService(store, transport!) : null, transport, server)
      .._lockEnabled = lockEnabled || lockPassword != null
      .._lockPassword = lockPassword == null ? null : await fastPasswordCheck.make(lockPassword);
  }

  String? bankFile;

  bool _lockEnabled = false;
  String? _lockPassword;

  /// Library test doubles: a temp folder, a fake page counter, a fake picker and a stub reader.
  late final Directory libraryDir = Directory.systemTemp.createTempSync('auraaq_lib');
  List<String> picked = [];
  String? pickedFolder;

  /// Set to a [FakeCloudBooks] to give the build a cloud shelf (null = build without cloud sync).
  FakeCloudBooks? cloud;
  final readerSystem = FakeReaderSystem();

  /// Scanned-PDF doubles: what the probe says (true = real text) and what the recogniser "reads" (null = none on this device).
  bool? probeResult = true;
  FakeRecognizer? recognizer;
  final quick = FakeQuickActions();
  final speech = FakeSpeechEngine();
  final media = FakeMediaControls();
  final opened = <Uri>[];
  final imager = FakePageImager();

  /// Files handed to the share sheet: (file name, subject, first bytes).
  final sharedFiles = <(String, String, String)>[];
  late final Directory shareDir = Directory.systemTemp.createTempSync('auraaq_share');

  /// What the voice finds on each page of a book that has real text.
  final pageTextsByBook = <String, Map<int, String>>{};
  final pageTexts = <int, String>{1: 'First page text.', 2: 'Second page text.', 3: 'Third page text.'};
  final awake = <bool>[];

  /// The vault's doubles.
  final paperSource = FakePaperSource();
  final paperReader = FakePaperReader();
  final pageDrawer = FakePageDrawer();
  final screenGuard = FakeScreenGuard();
  final vaultKeys = InMemoryKeyStore();
  DateTime Function() vaultNow = DateTime.now;
  late final Directory vaultDir = Directory.systemTemp.createTempSync('auraaq_vault');

  /// Pages the reader was asked to jump to (bookmarks).
  final jumps = <int>[];
  final searches = <String>[];
  int searchCursor = -1;
  final covers = FakeCoverRenderer();

  /// Writes a fake PDF (the fake inspector reads the page count from its text).
  Future<String> writePdf(String name, int pages) async {
    final dir = await Directory.systemTemp.createTemp('pdf');
    final f = File('${dir.path}/$name');
    await f.writeAsString('pages=$pages');
    return f.path;
  }

  /// The Quran recitation player (no sound in tests).
  final ayahPlayer = FakeAyahPlayer();
  late final pageTextReader = FakePageTexts(pageTexts, byBook: pageTextsByBook);
  final textCache = MemoryTextCache();
  final ringer = FakeRinger();
  final openWith = FakeOpenWith();

  /// Answers given with notification buttons, as (button, payload), waiting for the app.
  final answers = <(String, String)>[];

  /// The table of contents every PDF has in tests (none unless a test sets it).
  List<PdfChapter> chapters = const [];
  final battery = FakeBattery();
  final masjids = FakeMasjids();
  final voice = FakeVoice();
  final always = FakeAlwaysOn();
  final safar = FakeSafar();

  /// Replace the sync controller (e.g. to add sign-in gating).
  SyncController Function()? syncControllerFactory;

  /// The book animation (off in most tests, which are about what is below it).
  bool bookAnimation = false, bookAnimationAtStart = false;

  /// The phone's compass; none unless a test brings one.
  Stream<Heading>? compass;

  List<Override> get overrides => [
        headingStreamProvider.overrideWithValue(compass),
        databaseProvider.overrideWithValue(db),
        syncedStoreProvider.overrideWithValue(store),
        authRepositoryProvider.overrideWithValue(auth),
        syncServiceProvider.overrideWithValue(sync),
        authenticatorProvider.overrideWithValue(authenticator),
        bookShowProvider.overrideWith(() => BookShowController(enabled: bookAnimation, atStart: bookAnimationAtStart)),
        appLockProvider.overrideWith(() => AppLockController(authenticator: authenticator, startEnabled: _lockEnabled, password: _lockPassword, check: fastPasswordCheck)),
        syncControllerProvider.overrideWith(syncControllerFactory ?? () => SyncController(sync, interval: const Duration(days: 1))),
        libraryDirectoryProvider.overrideWithValue(libraryDir),
        cloudBooksProvider.overrideWithValue(cloud),
        coverRendererProvider.overrideWithValue(covers),
        readerSystemProvider.overrideWithValue(readerSystem),
        quickActionsProvider.overrideWithValue(quick),
        vaultClockProvider.overrideWithValue(() => vaultNow()),
        vaultCryptoProvider.overrideWithValue(const VaultCrypto(VaultKdf(memoryKiB: 64, iterations: 1, isolate: false))),
        vaultKeyStoreProvider.overrideWithValue(vaultKeys),
        vaultDirProvider.overrideWithValue(() async => vaultDir),
        vaultShareDirProvider.overrideWithValue(() async => Directory('${vaultDir.path}/share')),
        paperSourceProvider.overrideWithValue(paperSource),
        paperReaderProvider.overrideWithValue(paperReader),
        pageDrawerProvider.overrideWithValue(pageDrawer),
        screenGuardProvider.overrideWithValue(screenGuard),
        speechEngineProvider.overrideWithValue(speech),
        mediaControlsProvider.overrideWithValue(media),
        ayahPlayerFactoryProvider.overrideWithValue(() => ayahPlayer),
        prayerRingerProvider.overrideWithValue(ringer),
        openWithPortProvider.overrideWithValue(openWith),
        notificationAnswersProvider.overrideWithValue(() async {
          final a = [...answers];
          answers.clear();
          return a;
        }),
        pdfOutlineReaderProvider.overrideWithValue((_) async => chapters),
        batteryPortProvider.overrideWithValue(battery),
        masjidPortProvider.overrideWithValue(masjids),
        bankPickerProvider.overrideWithValue(() async => bankFile),
        prayerVoicePortProvider.overrideWithValue(voice),
        alwaysOnPortProvider.overrideWithValue(always),
        safarPortProvider.overrideWithValue(safar),
        pageThumbsBuilderProvider.overrideWithValue((context, {required file, required pageCount, required current, required bookmarked, required drawn, required onPick}) => PageThumbGrid(
              pageCount: pageCount,
              current: current,
              bookmarked: bookmarked,
              drawn: drawn,
              onPick: onPick,
              pictureOf: (p) => Center(child: Text('picture $p')),
            )),
        urlOpenerProvider.overrideWithValue((uri) async {
          opened.add(uri);
          return true;
        }),
        pageImagerProvider.overrideWithValue(imager),

        pageTextReaderProvider.overrideWithValue(pageTextReader),
        bookTextCacheProvider.overrideWithValue(textCache),
        textProbeProvider.overrideWithValue(FakeProbe(probeResult)),
        pageRecognizerProvider.overrideWithValue(recognizer),
        screenAwakeProvider.overrideWithValue(awake.add),
        pdfInspectorProvider.overrideWithValue(FakePdfInspector()),
        pdfPickerProvider.overrideWithValue(() async => picked),
        pdfFolderPickerProvider.overrideWithValue(() async => pickedFolder),
        pdfViewBuilderProvider.overrideWithValue((context, file, initial, onPage, control) {
          control.goTo = (p) {
            jumps.add(p);
            onPage(p);
          };
          // canned search results: "permit" has 3 matches (pages 2, 5, 9), anything else none
          const hits = {'permit': [2, 5, 9]};
          void publish(String q) => control.search.value = ReaderSearch(query: q, count: hits[q]?.length ?? 0, index: searchCursor < 0 ? null : searchCursor);
          control.startSearch = (q) {
            searches.add(q);
            searchCursor = hits[q.trim().toLowerCase()] == null ? -1 : 0;
            if (searchCursor == 0) onPage(hits[q.trim().toLowerCase()]![0]);
            publish(q.trim().toLowerCase());
          };
          control.nextMatch = () {
            final h = hits[control.search.value.query]!;
            searchCursor = (searchCursor + 1) % h.length;
            onPage(h[searchCursor]);
            publish(control.search.value.query);
          };
          control.prevMatch = () {
            final h = hits[control.search.value.query]!;
            searchCursor = (searchCursor - 1 + h.length) % h.length;
            onPage(h[searchCursor]);
            publish(control.search.value.query);
          };
          control.stopSearch = () {
            searches.add('<stop>');
            control.search.value = const ReaderSearch();
          };
          return SingleChildScrollView(child: Column(children: [
            Text('PDF view page $initial'),
            TextButton(onPressed: () => onPage(7), child: const Text('go to page 7')),
            TextButton(onPressed: () => onPage(8), child: const Text('go to page 8')),
            TextButton(onPressed: () => control.onZoneTap?.call(TapZone.left), child: const Text('tap left')),
            TextButton(onPressed: () => control.onZoneTap?.call(TapZone.center), child: const Text('tap center')),
            TextButton(onPressed: () => control.onZoneTap?.call(TapZone.right), child: const Text('tap right')),
            ValueListenableBuilder(valueListenable: control.prefs, builder: (_, v, _) => Text('prefs ${v.theme.name} ${v.scroll.name}')),
            TextButton(
              onPressed: () => control.onHighlight?.call(const HighlightDraft(page: 3, rects: [[10, 100, 80, 90]], text: 'an important passage')),
              child: const Text('select and highlight'),
            ),
            // pen: draws a stroke on page 2 with the chosen colour/width; shows what the page would paint
            TextButton(
              onPressed: () => control.onStroke?.call(2, Stroke(control.pen.value.color, penWidths[control.pen.value.width].$2 * (control.pen.value.highlighter ? highlighterScale : 1), const [0.1, 0.1, 0.5, 0.5], highlighter: control.pen.value.highlighter)),
              child: const Text('draw stroke'),
            ),
            TextButton(onPressed: () => control.onLookUp?.call('  serendipity\n happy accident  '), child: const Text('look up selection')),
            TextButton(onPressed: () => control.onErase?.call(2, 0.3, 0.3), child: const Text('rub on stroke')),
            TextButton(onPressed: () => control.onErase?.call(2, 0.9, 0.1), child: const Text('rub elsewhere')),
            ValueListenableBuilder(
              valueListenable: control.ink,
              builder: (_, v, _) => Text('ink ${{for (final e in v.entries) if (e.value.isNotEmpty) e.key: e.value.length}}'),
            ),
            ValueListenableBuilder(valueListenable: control.pen, builder: (_, v, _) => Text('pen ${v.on ? 'on' : 'off'}')),
            ValueListenableBuilder(valueListenable: control.highlights, builder: (_, v, _) => Text('painting ${v.length} highlights')),
          ]));
        }),
      ];

  /// Overrides for tests that look at what was shared (not in [overrides]: the Backup and notes tests set their own).
  List<Override> get shareOverrides => [
        // like a fresh install: the folder is not there yet
        backupTempDirProvider.overrideWithValue(() async => Directory('${shareDir.path}/new')),
        shareFileProvider.overrideWithValue((file, subject) async {
          sharedFiles.add((file.uri.pathSegments.last, subject, String.fromCharCodes(file.readAsBytesSync().take(5))));
          return true;
        }),
      ];

  Widget get app => ProviderScope(overrides: overrides, child: const AuraaqApp());
}

/// Pump a few short frames so debounced work and database futures complete, then settle.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 80));
  }
  await t.pumpAndSettle();
}

/// A BackupService over a TestEnv's database (for building backup files in tests).
BackupService backupServiceFor(TestEnv e) => BackupService(e.db, e.store, libraryDir: e.libraryDir);

/// Records the spoken / own-sound prayer alarms instead of setting real ones.
class FakeRinger implements PrayerRinger {
  List<Reminder> alarms = const [];
  final tests = <Reminder>[];
  final stopped = <int>[];
  bool works = true;
  String? problem;
  final _ringing = StreamController<List<RingingAlarm>>.broadcast();
  void ring(List<RingingAlarm> a) => _ringing.add(a);
  @override
  Future<void> start() async {}
  @override
  Future<RingResult> replace(List<Reminder> a) async {
    if (!works) return const RingResult(ok: false);
    alarms = a;
    return RingResult(problem: problem);
  }

  @override
  Future<RingResult> test(Reminder r) async {
    if (!works) return const RingResult(ok: false);
    tests.add(r);
    return RingResult(problem: problem);
  }

  @override
  Future<Map<int, DateTime>> pending() async => {for (final a in alarms) a.id: a.at};
  @override
  Stream<List<RingingAlarm>> get ringing => _ringing.stream;
  @override
  Future<void> stop(int id) async {
    stopped.add(id);
    _ringing.add(const []);
  }
}

class FakeSafar implements SafarPort {
  bool on = false, watching = false;
  int allowed = 0;
  String home = '', placed = '';
  SafarNews now = (over: false, lat: null, lng: null, allowed: true);
  @override
  bool get available => on;
  @override
  Future<void> set({required bool on, String home = '', String placed = ''}) async {
    watching = on;
    this.home = home;
    this.placed = placed;
  }

  @override
  Future<SafarNews> news() async => now;
  @override
  Future<void> allow() async => allowed++;
}

class FakeAlwaysOn implements AlwaysOnPort {
  bool on = false;
  int asked = 0, tried = 0;
  AlwaysOnState now = const AlwaysOnState();
  @override
  bool get available => on;
  @override
  Future<AlwaysOnState> state() async => now;
  @override
  Future<AlwaysOnState> configure(AlwaysOnState s) async => now = s;
  @override
  Future<bool> allow() async => ++asked > 0;
  @override
  Future<void> tryIt() async => tried++;
}

class FakeVoice implements PrayerVoicePort {
  bool on = false, ready = true;
  String? why;
  final sent = <Map<String, dynamic>>[], tried = <String>[];
  void Function()? heard;
  @override
  bool get available => on;
  @override
  Future<bool> set(String data) async {
    sent.add(jsonDecode(data) as Map<String, dynamic>);
    return ready;
  }

  @override
  Future<String?> tryIt(String prayer, String title) async {
    tried.add(prayer);
    return why;
  }

  @override
  void onAnswer(void Function() h) => heard = h;
}

class FakeMasjids implements MasjidPort {
  bool on = false;
  final calls = <String>[];
  MasjidQuietState now = const MasjidQuietState();
  MasjidQuietState _with({bool? enabled, bool? silent, int? radius, bool? fine, bool? background, bool? ask, List<Masjid>? masjids, String? problem}) => now = MasjidQuietState(
    enabled: enabled ?? now.enabled,
    silent: silent ?? now.silent,
    radius: radius ?? now.radius,
    fine: fine ?? now.fine,
    background: background ?? now.background,
    masjids: masjids ?? now.masjids,
    problem: problem,
    here: place,
    visits: visits,
    watch: watch,
    ask: ask ?? now.ask,
  );
  List<Masjid> found = [for (var i = 1; i <= 12; i++) Masjid(id: 'node-$i', name: i == 2 ? '' : 'Masjid $i')];
  (double, double)? place;
  String watch = 'ok';
  List<dynamic> windows = const [];
  List<MasjidVisit> visits = const [];
  void allow({bool? fine, bool? background}) => _with(fine: fine, background: background);
  String? nextProblem;
  @override
  bool get available => on;
  @override
  Future<MasjidQuietState?> call(String method, [Map<String, Object?> args = const {}]) async {
    if (method == 'windows') {
      windows = jsonDecode(args['windows']! as String) as List;
      return now;
    }
    calls.add(method);
    final p = nextProblem;
    nextProblem = null;
    return switch (method) {
      'configure' => _with(enabled: args['enabled'] as bool, silent: args['silent'] as bool, radius: args['radius'] as int),
      'try' => _with(problem: p),
      'find' => p != null ? _with(problem: p) : _with(masjids: found),
      'addHere' => _with(masjids: [Masjid(id: 'own-1', name: args['name'] as String, own: true), ...now.masjids]),
      'addAll' => _with(masjids: [
        ...now.masjids,
        for (final (i, m) in (jsonDecode(args['list']! as String) as List).cast<Map<String, dynamic>>().indexed)
          if (!now.masjids.any((o) => o.own && o.lat == m['lat'] && o.lng == m['lng'])) Masjid(id: 'own-b$i', name: m['name'] as String, own: true, lat: m['lat'] as double, lng: m['lng'] as double),
      ]),
      'off' => _with(masjids: [for (final m in now.masjids) m.id == args['id'] ? Masjid(id: m.id, name: m.name, own: m.own, lat: m.lat, lng: m.lng, off: args['off'] as bool) : m]),
      'ask' => _with(ask: args['on'] as bool),
      'rename' => _with(masjids: [for (final m in now.masjids) m.id == args['id'] ? Masjid(id: m.id, name: args['name'] as String, own: m.own, lat: m.lat, lng: m.lng, off: m.off) : m]),
      'remove' => _with(masjids: [for (final m in now.masjids) if (m.id != args['id']) m]),
      'clearVisits' => () {
        visits = [for (final v in visits) if (v.left == null) v];
        return _with();
      }(),
      _ => _with(),
    };
  }
}

class FakeBattery implements BatteryPort {
  bool? unrestricted = true;
  int asked = 0, opened = 0;
  @override
  Future<bool?> isUnrestricted() async => unrestricted;
  @override
  Future<bool> askUnrestricted() async {
    asked++;
    return true;
  }

  @override
  Future<bool> openAppSettings() async {
    opened++;
    return true;
  }
}

/// PDFs "handed over by another app" in tests.
class FakeOpenWith implements OpenWithPort {
  String? first;
  final _c = StreamController<String>.broadcast();
  void hand(String path) => _c.add(path);
  @override
  Future<String?> initial() async {
    final f = first;
    first = null;
    return f;
  }

  @override
  Stream<String> get opened => _c.stream;
}

class MemoryTextCache implements BookTextCache {
  final kept = <String, Map<int, String>>{};
  @override
  Future<Map<int, String>> load(String bookId) async => {...?kept[bookId]};
  @override
  Future<void> save(String bookId, Map<int, String> pages) async => kept[bookId] = {...pages};
}

/// The text shown by a [Text] (plain or rich) or a [QuranTranslation] found by [f].
String textOf(WidgetTester t, Finder f) {
  final w = t.widget(f);
  if (w is Text) return w.data ?? w.textSpan!.toPlainText(includeSemanticsLabels: false);
  if (w is QuranTranslation) return w.text;
  throw ArgumentError('No text in ${w.runtimeType}');
}

/// Deletes a temporary folder. On Windows a file can stay in use for a moment after it was written: try again then.
Future<void> deleteWhenFree(Directory d) async {
  for (var i = 0; ; i++) {
    try {
      await d.delete(recursive: true);
      return;
    } on FileSystemException {
      if (i == 20) return; // only a temporary folder: the system clears it
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}

/// Library: opens the ⋮ menu and taps one of its rows.
Future<void> tapLibraryMenu(WidgetTester t, String key) async {
  Future<void> settle() async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  await t.tap(find.byKey(const Key('library-more')));
  await settle();
  await t.tap(find.byKey(Key(key)));
  await settle();
}

/// On the Settings list: opens one of its pages (name as in SettingsPart).
/// From the desk (the Library tab) to the list of all books.
Future<void> openAllBooks(WidgetTester t) async {
  Future<void> settle() async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  await settle();
  await t.tap(find.byKey(const Key('desk-all')));
  await settle();
}

Future<void> openMoreSettings(WidgetTester t) async {
  final more = find.byKey(const Key('settings-more'));
  await t.ensureVisible(more);
  await t.pump(const Duration(milliseconds: 50));
  await t.tap(more);
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// The planner is opened from Home.
Future<void> goPlanner(WidgetTester t) async {
  GoRouter.of(t.element(find.byType(Scaffold).first)).go(Routes.planner);
  await t.pump();
}

Future<void> openSettingsPart(WidgetTester t, String part) async {
  final row = find.byKey(Key('settings-$part'));
  if (row.evaluate().isEmpty) await openMoreSettings(t);
  await t.ensureVisible(row);
  await t.pump(const Duration(milliseconds: 50));
  await t.tap(row);
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await t.pump(const Duration(milliseconds: 100));
  }
}
