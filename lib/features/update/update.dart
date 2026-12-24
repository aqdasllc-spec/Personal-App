import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../app/providers.dart';

/// Where new versions come from: the releases of the app's own public repository.
const updateRepo = 'aqdasllc-spec/Personal-App';

/// The app as it is installed on this phone.
class InstalledApp {
  const InstalledApp({required this.package, required this.version, required this.build});
  final String package, version;
  final int build;
}

/// A newer version that can be downloaded.
class AppUpdate {
  const AppUpdate({required this.version, required this.build, required this.notes, required this.url, required this.size, required this.sha256});
  final String version, notes, sha256;
  final int build, size;
  final Uri url;

  String get sizeLabel => '${(size / 1000000).round()} MB';

  Map<String, Object?> toJson() => {'version': version, 'build': build, 'notes': notes, 'url': '$url', 'size': size, 'sha256': sha256};

  static AppUpdate? fromJson(Object? j) {
    if (j case {
      'version': final String version,
      'build': final int build,
      'notes': final String notes,
      'url': final String url,
      'size': final int size,
      'sha256': final String sha,
    }) {
      return AppUpdate(version: version, build: build, notes: notes, url: Uri.parse(url), size: size, sha256: sha);
    }
    return null;
  }
}

/// Reads GitHub's answer about the latest release. Null when it holds nothing newer for [app].
///
/// The release is tagged `v1.1.0+13` (version + build). Its APK must come from [updateRepo] and carry a SHA-256
/// checksum (GitHub adds one to every file), or it is ignored. An APK with "preview" in its name is for the
/// Preview app only.
AppUpdate? parseRelease(Object? json, InstalledApp app) {
  if (json is! Map || json['draft'] == true || json['prerelease'] == true) return null;
  final tag = RegExp(r'^v(\d+(?:\.\d+)*)\+(\d+)$').firstMatch('${json['tag_name']}');
  if (tag == null) return null;
  final build = int.parse(tag[2]!);
  if (build <= app.build) return null;
  final assets = json['assets'];
  if (assets is! List) return null;
  final preview = app.package.endsWith('.preview');
  for (final a in assets) {
    if (a case {'name': final String name, 'browser_download_url': final String url, 'size': final int size, 'digest': final String digest}) {
      final uri = Uri.tryParse(url);
      final sha = RegExp(r'^sha256:([0-9a-f]{64})$').firstMatch(digest)?[1];
      if (!name.endsWith('.apk') || name.contains('preview') != preview || sha == null || uri == null) continue;
      if (uri.scheme != 'https' || uri.host != 'github.com' || !uri.path.toLowerCase().startsWith('/${updateRepo.toLowerCase()}/releases/')) continue;
      return AppUpdate(version: tag[1]!, build: build, notes: '${json['body'] ?? ''}'.trim(), url: uri, size: size, sha256: sha);
    }
  }
  return null;
}

enum InstallResult { started, needsPermission, wrongApp, failed }

/// The phone's side: which version is installed, and handing a downloaded one to Android. Null [installed] where
/// the app cannot update itself (not Android).
class UpdateSystem {
  const UpdateSystem();
  static const _ch = MethodChannel('auraaq/update');

  Future<InstalledApp?> installed() async {
    try {
      final m = await _ch.invokeMapMethod<String, Object?>('installed');
      if (m == null) return null;
      return InstalledApp(package: m['package']! as String, version: m['version']! as String, build: m['build']! as int);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<InstallResult> install(String path) async {
    try {
      return switch (await _ch.invokeMethod<String>('install', path)) {
        'started' => InstallResult.started,
        'permission' => InstallResult.needsPermission,
        'wrong_app' => InstallResult.wrongApp,
        _ => InstallResult.failed,
      };
    } on PlatformException {
      return InstallResult.failed;
    }
  }
}

final updateSystemProvider = Provider<UpdateSystem>((_) => const UpdateSystem());

/// The internet's side. An interface so tests need no network.
class UpdateSource {
  const UpdateSource();

  /// GitHub's description of the latest release; null when there is none yet.
  Future<Object?> latest() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.https('api.github.com', '/repos/$updateRepo/releases/latest'));
      req.headers
        ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
        ..set(HttpHeaders.userAgentHeader, 'app-update-check');
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode == 404) return null;
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      return jsonDecode(await utf8.decodeStream(res).timeout(const Duration(seconds: 20)));
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads [url]; [progress] hears the bytes so far and answers false to stop.
  Future<void> download(Uri url, File into, bool Function(int bytes) progress) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    final sink = into.openWrite();
    try {
      final res = await (await client.getUrl(url)).close().timeout(const Duration(seconds: 60));
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      var n = 0;
      await for (final chunk in res.timeout(const Duration(seconds: 60))) {
        sink.add(chunk);
        n += chunk.length;
        if (!progress(n)) return;
      }
      await sink.flush();
    } finally {
      await sink.close();
      client.close(force: true);
    }
  }
}

final updateSourceProvider = Provider<UpdateSource>((_) => const UpdateSource());

/// Downloads go to `cache/updates`, the only folder Android's installer is allowed to read from (update_paths.xml).
final updateDirProvider = Provider<Future<Directory> Function()>((_) => () async => Directory('${(await getTemporaryDirectory()).path}/updates'));

enum UpdatePhase { idle, checking, downloading, ready }

class UpdateState {
  const UpdateState({this.app, this.update, this.phase = UpdatePhase.idle, this.bytes = 0, this.message, this.lastCheck, this.auto = true, this.hiddenBuild = 0});

  /// Null until known, and on devices that cannot update this way.
  final InstalledApp? app;
  final AppUpdate? update;
  final UpdatePhase phase;
  final int bytes;

  /// What went wrong or what to do next, in plain words.
  final String? message;
  final DateTime? lastCheck;
  final bool auto;

  /// "Later" keeps this version off Home; Settings still offers it.
  final int hiddenBuild;

  bool get onHome => update != null && (update!.build != hiddenBuild || phase == UpdatePhase.downloading || phase == UpdatePhase.ready);
  double get fraction => update == null || update!.size == 0 ? 0 : (bytes / update!.size).clamp(0, 1).toDouble();

  UpdateState copyWith({InstalledApp? app, AppUpdate? Function()? update, UpdatePhase? phase, int? bytes, String? Function()? message, DateTime? lastCheck, bool? auto, int? hiddenBuild}) =>
      UpdateState(
        app: app ?? this.app,
        update: update == null ? this.update : update(),
        phase: phase ?? this.phase,
        bytes: bytes ?? this.bytes,
        message: message == null ? this.message : message(),
        lastCheck: lastCheck ?? this.lastCheck,
        auto: auto ?? this.auto,
        hiddenBuild: hiddenBuild ?? this.hiddenBuild,
      );
}

/// Looks for a newer version once a day, downloads it when asked, checks it and hands it to Android to install.
/// Nothing is downloaded or installed without a tap.
class UpdateController extends Notifier<UpdateState> {
  static const _found = 'update_found', _checked = 'update_checked', _auto = 'update_auto', _hidden = 'update_hidden';
  bool _cancelled = false;
  late Future<void> _loaded;

  @override
  UpdateState build() {
    _loaded = Future.microtask(_load);
    return const UpdateState();
  }

  Future<String?> _get(String k) => ref.read(syncedStoreProvider).state(k);
  Future<void> _set(String k, String v) => ref.read(syncedStoreProvider).setState(k, v);

  Future<void> _load() async {
    try {
      final app = await ref.read(updateSystemProvider).installed();
      if (app == null || !ref.mounted) return;
      final found = await _get(_found);
      final u = found == null || found.isEmpty ? null : AppUpdate.fromJson(jsonDecode(found));
      final checked = DateTime.tryParse(await _get(_checked) ?? '');
      final auto = await _get(_auto) != '0';
      final hidden = int.tryParse(await _get(_hidden) ?? '') ?? 0;
      if (!ref.mounted) return;
      final newer = u != null && u.build > app.build;
      state = state.copyWith(app: app, update: () => newer ? u : null, lastCheck: checked, auto: auto, hiddenBuild: hidden);
      if (!newer) await _clean();
      final since = checked == null ? null : DateTime.now().difference(checked);
      if (auto && (since == null || since.isNegative || since >= const Duration(hours: 24))) await _check(quiet: true);
    } catch (_) {
      // no update line is better than an error about updates
    }
  }

  /// Removes downloads that are no longer needed.
  Future<void> _clean() async {
    try {
      final d = await ref.read(updateDirProvider)();
      if (d.existsSync()) await d.delete(recursive: true);
    } catch (_) {
      // left-over files are harmless: every file is checked again before it is installed
    }
  }

  Future<void> check() async {
    await _loaded;
    await _check();
  }

  Future<void> _check({bool quiet = false}) async {
    final app = state.app;
    if (app == null || state.phase != UpdatePhase.idle) return;
    state = state.copyWith(phase: UpdatePhase.checking, message: () => null);
    try {
      final u = parseRelease(await ref.read(updateSourceProvider).latest(), app);
      if (!ref.mounted) return;
      final now = DateTime.now();
      state = state.copyWith(phase: UpdatePhase.idle, update: () => u, lastCheck: now, message: () => u == null ? 'You have the latest version.' : null);
      await _set(_checked, now.toIso8601String());
      await _set(_found, u == null ? '' : jsonEncode(u.toJson()));
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(phase: UpdatePhase.idle, message: () => quiet ? null : 'Could not check for updates. Look at your internet connection and try again.');
    }
  }

  Future<void> setAuto(bool on) async {
    state = state.copyWith(auto: on);
    await _set(_auto, on ? '1' : '0');
  }

  Future<void> later() async {
    final b = state.update?.build;
    if (b == null) return;
    state = state.copyWith(hiddenBuild: b);
    await _set(_hidden, '$b');
  }

  void cancel() => _cancelled = true;

  Future<void> download() async {
    final u = state.update;
    if (u == null || state.phase != UpdatePhase.idle) return;
    _cancelled = false;
    state = state.copyWith(phase: UpdatePhase.downloading, bytes: 0, message: () => null);
    String? problem;
    try {
      final f = await _file(u);
      if (!await _good(f, u)) {
        await _clean();
        await f.parent.create(recursive: true);
        final part = File('${f.path}.part');
        var shown = 0;
        await ref.read(updateSourceProvider).download(u.url, part, (n) {
          if (n > u.size) throw const FormatException('larger than announced');
          if (n - shown > u.size / 100) {
            shown = n;
            if (ref.mounted) state = state.copyWith(bytes: n);
          }
          return !_cancelled && ref.mounted;
        });
        if (!ref.mounted) return;
        if (_cancelled) {
          await _clean();
        } else if (await _good(part, u)) {
          await part.rename(f.path);
        } else {
          await _clean();
          problem = 'The download was damaged, so it was deleted. Please try again.';
        }
      }
    } on FormatException {
      await _clean();
      problem = 'The download was damaged, so it was deleted. Please try again.';
    } on FileSystemException {
      problem = 'Could not save the update. Check that your phone has free space.';
    } catch (_) {
      problem = 'The download stopped. Look at your internet connection and try again.';
    }
    if (!ref.mounted) return;
    if (_cancelled || problem != null) {
      state = state.copyWith(phase: UpdatePhase.idle, bytes: 0, message: () => problem);
      return;
    }
    state = state.copyWith(phase: UpdatePhase.ready, bytes: u.size);
    await install();
  }

  Future<void> install() async {
    final u = state.update;
    if (u == null || state.phase != UpdatePhase.ready) return;
    final f = await _file(u);
    // Android may have emptied the cache since
    if (!await _good(f, u)) {
      if (ref.mounted) state = state.copyWith(phase: UpdatePhase.idle, bytes: 0, message: () => 'The download is gone. Please download it again.');
      return;
    }
    final r = await ref.read(updateSystemProvider).install(f.path);
    if (!ref.mounted) return;
    state = state.copyWith(
      message: () => switch (r) {
        InstallResult.started => null,
        InstallResult.needsPermission => 'Android needs your permission once. Turn on "Allow from this source", come back here and tap Install.',
        InstallResult.wrongApp => 'This update was not signed by the maker of your app, so it will not be installed.',
        InstallResult.failed => 'Android could not open the installer. Please try again.',
      },
    );
  }

  Future<File> _file(AppUpdate u) async => File('${(await ref.read(updateDirProvider)()).path}/update-${u.build}.apk');

  static Future<bool> _good(File f, AppUpdate u) async =>
      f.existsSync() && await f.length() == u.size && '${await sha256.bind(f.openRead()).first}' == u.sha256;
}

final updateProvider = NotifierProvider<UpdateController, UpdateState>(UpdateController.new);
