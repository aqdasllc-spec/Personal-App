import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folio/app/providers.dart';
import 'package:folio/design_system/theme.dart';
import 'package:folio/features/quran/application/quran_downloads.dart' show onMobileDataProvider;
import 'package:folio/features/update/update.dart';
import 'package:folio/features/update/update_ui.dart';

import '../../helpers.dart';
import '../library/reader_settings_test.dart' show io;

const _app = InstalledApp(package: 'app.folio.folio', version: '1.0.0', build: 12);
final _apk = List<int>.generate(3000, (i) => i % 251);

Map<String, Object?> _release({String tag = 'v1.1.0+13', String name = 'folio-13.apk', String? url, String? digest, int? size}) => {
  'tag_name': tag,
  'draft': false,
  'prerelease': false,
  'body': '## New\r\n- **Faster** search\n- Fixes',
  'assets': [
    {
      'name': name,
      'browser_download_url': url ?? 'https://github.com/$updateRepo/releases/download/x/$name',
      'size': size ?? _apk.length,
      'digest': digest ?? 'sha256:${sha256.convert(_apk)}',
    },
  ],
};

class _System extends UpdateSystem {
  InstallResult answer = InstallResult.started;
  InstalledApp? app = _app;
  final installed_ = <String>[];
  @override
  Future<InstalledApp?> installed() async => app;
  @override
  Future<InstallResult> install(String path) async {
    installed_.add(path);
    return answer;
  }
}

class _Source extends UpdateSource {
  Object? release = _release();
  bool offline = false;
  List<int> bytes = _apk;
  int checks = 0, downloads = 0;
  void Function()? midway;
  @override
  Future<Object?> latest() async {
    checks++;
    if (offline) throw const SocketException('offline');
    return release;
  }

  @override
  Future<void> download(Uri url, File into, bool Function(int) progress) async {
    downloads++;
    await into.writeAsBytes(bytes.sublist(0, bytes.length ~/ 2));
    midway?.call();
    if (!progress(bytes.length ~/ 2)) return;
    await into.writeAsBytes(bytes);
    progress(bytes.length);
  }
}

void main() {
  group('reading a release', () {
    test('a newer one is taken with its size, notes and checksum', () {
      final u = parseRelease(_release(), _app)!;
      expect((u.version, u.build, u.size), ('1.1.0', 13, 3000));
      expect(AppUpdate.fromJson(jsonDecode(jsonEncode(u.toJson())))!.sha256, u.sha256);
      expect(plainNotes(u.notes), 'New\n•  Faster search\n•  Fixes');
    });
    test('anything else is ignored', () {
      for (final (why, r) in [
        ('same build', _release(tag: 'v1.0.0+12')),
        ('older', _release(tag: 'v2.0.0+3')),
        ('odd tag', _release(tag: 'nightly')),
        ('not an app', _release(name: 'notes.zip')),
        ('another repository', _release(url: 'https://github.com/someone/else/releases/download/x/a.apk')),
        ('another site', _release(url: 'https://example.com/$updateRepo/releases/a.apk')),
        ('not https', _release(url: 'http://github.com/$updateRepo/releases/a.apk')),
        ('no checksum', _release(digest: 'md5:1')),
        ('draft', {..._release(), 'draft': true}),
        ('test version', {..._release(), 'prerelease': true}),
        ('nothing', null),
      ]) {
        expect(parseRelease(r, _app), isNull, reason: why);
      }
    });
    test('the Preview app only takes Preview files, and the real app never does', () {
      const preview = InstalledApp(package: 'app.folio.folio.preview', version: '1.0.0', build: 12);
      expect(parseRelease(_release(name: 'folio-preview-13.apk'), _app), isNull);
      expect(parseRelease(_release(name: 'folio-preview-13.apk'), preview), isNotNull);
      expect(parseRelease(_release(), preview), isNull);
    });
  });

  group('controller', () {
    late TestEnv env;
    late _System sys;
    late _Source src;
    late Directory dir;
    ProviderContainer make() => ProviderContainer(
      overrides: [
        syncedStoreProvider.overrideWithValue(env.store),
        updateSystemProvider.overrideWithValue(sys),
        updateSourceProvider.overrideWithValue(src),
        updateDirProvider.overrideWithValue(() async => Directory('${dir.path}/updates')),
      ],
    );
    Future<UpdateState> settle(ProviderContainer c) async {
      c.read(updateProvider);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      return c.read(updateProvider);
    }

    setUp(() async {
      env = await TestEnv.create();
      sys = _System();
      src = _Source();
      dir = Directory.systemTemp.createTempSync('upd');
    });
    tearDown(() async {
      await env.db.close();
      dir.deleteSync(recursive: true);
    });

    test('looks once a day, remembers what it found, and "Later" hides it on Home only', () async {
      final a = make();
      expect((await settle(a)).onHome, isTrue);
      await a.read(updateProvider.notifier).later();
      expect(a.read(updateProvider).onHome, isFalse);
      a.dispose();
      final b = make();
      final s = await settle(b);
      expect(src.checks, 1);
      expect(s.update?.build, 13);
      expect(s.onHome, isFalse);
      src.release = _release(tag: 'v1.2.0+14');
      await b.read(updateProvider.notifier).check();
      expect(b.read(updateProvider).onHome, isTrue);
      b.dispose();
    });

    test('after updating, the line and the downloaded file are gone', () async {
      final a = make();
      await settle(a);
      await a.read(updateProvider.notifier).download();
      expect(File(sys.installed_.single).existsSync(), isTrue);
      a.dispose();
      sys.app = const InstalledApp(package: 'app.folio.folio', version: '1.1.0', build: 13);
      final b = make();
      expect((await settle(b)).update, isNull);
      expect(File(sys.installed_.single).existsSync(), isFalse);
      b.dispose();
    });

    test('switched off, or not on Android: never asks', () async {
      await env.store.setState('update_auto', '0');
      final a = make();
      await settle(a);
      a.dispose();
      await env.store.setState('update_auto', '1');
      sys.app = null;
      final b = make();
      await settle(b);
      await b.read(updateProvider.notifier).check();
      b.dispose();
      expect(src.checks, 0);
    });

    test('offline: silent by itself, explained when asked', () async {
      src.offline = true;
      final a = make();
      expect((await settle(a)).message, isNull);
      await a.read(updateProvider.notifier).check();
      expect(a.read(updateProvider).message, contains('internet'));
      a.dispose();
    });

    test('a damaged or oversized download is never installed', () async {
      final a = make();
      await settle(a);
      for (final bad in [List.filled(3000, 1), [..._apk, 1], _apk.sublist(0, 100)]) {
        src.bytes = bad;
        await a.read(updateProvider.notifier).download();
        expect(a.read(updateProvider).phase, UpdatePhase.idle);
        expect(a.read(updateProvider).message, contains('damaged'));
      }
      expect(sys.installed_, isEmpty);
      expect(Directory('${dir.path}/updates').existsSync(), isFalse);
      a.dispose();
    });

    test('stopping leaves nothing behind; permission is explained and Install then works without a new download', () async {
      final a = make();
      await settle(a);
      final ctl = a.read(updateProvider.notifier);
      src.midway = ctl.cancel;
      await ctl.download();
      expect(a.read(updateProvider).phase, UpdatePhase.idle);
      expect(sys.installed_, isEmpty);
      src.midway = null;
      sys.answer = InstallResult.needsPermission;
      await ctl.download();
      expect(a.read(updateProvider).message, contains('Allow from this source'));
      sys.answer = InstallResult.started;
      await ctl.install();
      expect(a.read(updateProvider).message, isNull);
      expect(src.downloads, 2);
      expect(sys.installed_.length, 2);
      a.dispose();
    });
  });

  for (final (label, scale, dark) in [('light', 1.0, false), ('dark, double text size', 2.0, true)]) {
    testWidgets('Home line, sheet and Settings fit ($label)', (t) async {
      t.view.physicalSize = const Size(360, 740);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final semantics = t.ensureSemantics();
      final env = await TestEnv.create();
      addTearDown(env.db.close);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            syncedStoreProvider.overrideWithValue(env.store),
            updateSystemProvider.overrideWithValue(_System()),
            updateSourceProvider.overrideWithValue(_Source()),
            onMobileDataProvider.overrideWithValue(() async => true),
          ],
          child: MaterialApp(
            theme: buildTheme(dark ? Brightness.dark : Brightness.light),
            builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
            home: const Scaffold(body: SingleChildScrollView(child: Column(children: [UpdateLine(), UpdateTiles()]))),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await io(t);
      }
      expect(find.text('Update available'), findsOneWidget);
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(textContrastGuideline));
      await t.tap(find.byKey(const Key('home-update')));
      await t.pumpAndSettle();
      expect(find.text('You are on mobile data.'), findsOneWidget);
      expect(find.text('New\n•  Faster search\n•  Fixes'), findsOneWidget);
      await expectLater(t, meetsGuideline(textContrastGuideline));
      await t.ensureVisible(find.byKey(const Key('update-later')));
      await t.tap(find.byKey(const Key('update-later')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('home-update')), findsNothing);
      expect(find.text('Update available: version 1.1.0'), findsOneWidget);
      semantics.dispose();
    });
  }
}
