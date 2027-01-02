import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:path_provider/path_provider.dart';

import '../../../app/providers.dart';
import '../../quran/application/quran_audio.dart' show quranAudioProvider;
import '../../quran/application/quran_downloads.dart' show fileFetcherProvider;
import '../../quran/prayer/masjid_quiet.dart' show masjidQuietProvider;
import '../../quran/prayer/prayer_providers.dart' show prayerSettingsProvider;
import '../../quran/prayer/prayer_ringer.dart' show prayerRingingProvider;
import 'sky_scene.dart';

/// Who recites on the page of the sky, slowly and melodiously (mujawwad), from everyayah.com. The recordings are not
/// equally loud; [_lufs] is how loud each surah is, so that all come out the same.
enum SkyVoice {
  husary('Al-Husary', 'Husary_128kbps_Mujawwad', {67: -15.2, 91: -10.8, 93: -9.7, 103: -12.9}),
  minshawi('Al-Minshawi', 'Minshawy_Mujawwad_192kbps', {67: -11.3, 91: -13.4, 93: -10.8, 103: -11.4}),
  abdulBasit('Abdul Basit', 'Abdul_Basit_Mujawwad_128kbps', {67: -11.9, 91: -16.1, 93: -16.0, 103: -12.8});

  const SkyVoice(this.label, this.folder, this._lufs);
  final String label, folder;
  final Map<int, double> _lufs;

  double gain(int surah) => math.pow(10, (-18 - (_lufs[surah] ?? -13)) / 20).clamp(0, 1).toDouble();
  Uri url(int surah, int ayah) => Uri.parse('https://everyayah.com/data/$folder/${'$surah'.padLeft(3, '0')}${'$ayah'.padLeft(3, '0')}.mp3');
}

/// What is heard in each part of the day.
enum SkyPassage {
  duha(93, 5),
  shams(91, 4),
  asr(103, 3),
  mulk(67, 2);

  const SkyPassage(this.surah, this.ayahs);
  final int surah, ayahs;

  static SkyPassage at(SkyScene s) => s.hour < 315 || s.hour > 1085 ? mulk : (s.hour < 717 ? duha : (s.hour < 955 ? shams : asr));
}

/// The sounds of the hour outside: birds in the morning and before sunset, a light breeze by day, crickets at night.
String natureAt(SkyScene s) => s.hour > 1055 || s.sun < -9 ? 'night' : (s.hour < 660 || s.hour > 965 ? 'birds' : 'day');

/// One player, behind an interface so tests need no audio device.
abstract class SkyPlayer {
  /// An asset that goes round without end.
  Future<void> loop(String asset);

  /// Files one after the other, a breath between them; completes when the last has ended, or is stopped.
  Future<void> recite(List<File> files, void Function(int i) onAyah);
  Future<void> volume(double v);
  Future<void> stop();
  Future<void> dispose();
}

class JustAudioSkyPlayer implements SkyPlayer {
  final _p = ja.AudioPlayer();

  @override
  Future<void> loop(String asset) async {
    await _p.setAsset(asset);
    await _p.setLoopMode(ja.LoopMode.one);
    unawaited(_p.play().catchError((Object _) {}));
  }

  @override
  Future<void> recite(List<File> files, void Function(int i) onAyah) async {
    await _p.setAudioSources([
      for (final f in files) ...[ja.AudioSource.uri(Uri.file(f.path)), ja.SilenceAudioSource(duration: const Duration(milliseconds: 900))],
    ]);
    final sub = _p.currentIndexStream.listen((i) {
      if (i != null && i.isEven && i ~/ 2 < files.length) onAyah(i ~/ 2);
    });
    try {
      unawaited(_p.play().catchError((Object _) {}));
      await _p.processingStateStream.firstWhere((s) => s == ja.ProcessingState.completed || s == ja.ProcessingState.idle);
    } finally {
      await sub.cancel();
    }
  }

  @override
  Future<void> volume(double v) => _p.setVolume(v);
  @override
  Future<void> stop() => _p.stop();
  @override
  Future<void> dispose() => _p.dispose();
}

/// The time the sky shows (tests stop it).
final skyClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

final skyPlayerProvider = Provider<SkyPlayer Function()>((_) => JustAudioSkyPlayer.new);

/// Where the recited ayahs are kept once they have been fetched.
final skyAyatDirProvider = Provider<Future<Directory> Function()>((_) => () async => Directory('${(await getApplicationSupportDirectory()).path}/sky_ayat'));

class SkySound {
  const SkySound({this.on = false, this.open = false, this.voice = SkyVoice.husary, this.minutes = 30, this.ayah, this.offline = false});
  final bool on;

  /// The full page is open: everything is louder.
  final bool open;
  final SkyVoice voice;

  /// Falls silent by itself after so long on the open page; 0 = never.
  final int minutes;

  /// What is being recited.
  final ({int surah, int ayah})? ayah;

  /// The recitation has not been fetched yet and could not be.
  final bool offline;

  SkySound copy({bool? on, bool? open, SkyVoice? voice, int? minutes, ({int surah, int ayah})? Function()? ayah, bool? offline}) =>
      SkySound(on: on ?? this.on, open: open ?? this.open, voice: voice ?? this.voice, minutes: minutes ?? this.minutes, ayah: ayah == null ? this.ayah : ayah(), offline: offline ?? this.offline);
}

/// The sound of the sky on the calm Home: nature, and over it a slow recitation that fits the hour. Very low while the sky
/// is small, louder while it is open. It starts only at a tap, and ends when the app is left, a prayer rings, the phone
/// is at a masjid, or the Quran is played elsewhere.
class SkySoundController extends Notifier<SkySound> {
  static const voiceKey = 'sky_voice', minutesKey = 'sky_minutes', low = .34, under = .32, rest = Duration(seconds: 12);

  SkyPlayer? _nature, _quran;
  Timer? _minute, _fade, _stop, _again;
  double _n = 0, _q = 0, _nTo = 0, _qTo = 0, _step = .03;
  String _kind = '';
  SkyPassage? _passage;
  int _turn = 0;

  @override
  SkySound build() {
    final life = AppLifecycleListener(onHide: off);
    ref.onDispose(() {
      life.dispose();
      _clear();
      _nature?.dispose();
      _quran?.dispose();
    });
    ref.listen(prayerRingingProvider, (_, r) {
      if (r.value?.isNotEmpty ?? false) off();
    });
    ref.listen(masjidQuietProvider.select((m) => m.quietAt), (_, at) {
      if (at != null) off();
    });
    ref.listen(quranAudioProvider.select((a) => a.playing), (_, playing) {
      if (playing) off();
    });
    Future.microtask(() async {
      try {
        final store = ref.read(syncedStoreProvider), v = await store.state(voiceKey), m = int.tryParse(await store.state(minutesKey) ?? '');
        if (ref.mounted) state = state.copy(voice: SkyVoice.values.where((x) => x.name == v).firstOrNull, minutes: m);
      } catch (_) {}
    });
    return const SkySound();
  }

  /// False while the phone is being kept quiet at a masjid.
  bool get allowed => ref.read(masjidQuietProvider).quietAt == null;

  Future<void> start() async {
    if (state.on || !allowed) return;
    if (ref.read(quranAudioProvider).playing) await ref.read(quranAudioProvider.notifier).toggle();
    state = state.copy(on: true, offline: false);
    _nature ??= ref.read(skyPlayerProvider)();
    _quran ??= ref.read(skyPlayerProvider)();
    _kind = '';
    _passage = null;
    follow();
    _minute = Timer.periodic(const Duration(seconds: 30), (_) => follow());
  }

  /// Quietly away; at once when [now].
  void off({bool now = true}) {
    if (!state.on) return;
    _turn++;
    _clear();
    state = state.copy(on: false, ayah: () => null);
    if (now) {
      _n = _q = 0;
      _hush();
    } else {
      _level(seconds: 1.2, then: _hush);
    }
  }

  void toggle() => state.on ? off(now: false) : unawaited(start());

  void _hush() {
    unawaited(_nature?.stop().catchError((Object _) {}));
    unawaited(_quran?.stop().catchError((Object _) {}));
  }

  void _clear() {
    for (final t in [_minute, _fade, _stop, _again]) {
      t?.cancel();
    }
  }

  /// The full page opens or closes.
  void open(bool on) {
    if (state.open == on) return;
    state = state.copy(open: on);
    on ? _arm() : _stop?.cancel();
    _level();
  }

  void minutes(int m) {
    state = state.copy(minutes: m);
    ref.read(syncedStoreProvider).setState(minutesKey, '$m');
    if (state.open) _arm();
  }

  void _arm() {
    _stop?.cancel();
    if (state.minutes == 0) return;
    _stop = Timer(Duration(minutes: state.minutes) - const Duration(seconds: 12), () {
      if (!state.on) return;
      _nTo = _qTo = 0;
      _level(seconds: 12, silent: true, then: () => off());
    });
  }

  void voice(SkyVoice v) {
    state = state.copy(voice: v, offline: false);
    ref.read(syncedStoreProvider).setState(voiceKey, v.name);
    if (state.on) _recite(after: const Duration(milliseconds: 600));
  }

  /// Looks at the hour: other birds, another surah.
  void follow() {
    if (!state.on) return;
    final s = SkyScene.of(ref.read(prayerSettingsProvider), ref.read(skyClockProvider)()), kind = natureAt(s), passage = SkyPassage.at(s);
    if (kind != _kind) {
      _kind = kind;
      _n = 0;
      unawaited(_nature!.volume(0).then((_) => _nature!.loop('assets/ambient/$kind.ogg')).catchError((Object _) {}));
      _level(seconds: 3);
    }
    if (passage != _passage) {
      final first = _passage == null;
      _passage = passage;
      _recite(after: Duration(milliseconds: first ? 3500 : 1500));
    }
  }

  void _recite({required Duration after}) {
    final turn = ++_turn, voice = state.voice, p = _passage!;
    _again?.cancel();
    if (state.ayah != null) state = state.copy(ayah: () => null);
    unawaited(_quran!.stop().catchError((Object _) {}));
    _level();
    final files = _files(voice, p);
    _again = Timer(after, () async {
      final f = await files;
      if (turn != _turn || !state.on) return;
      if (f == null) {
        state = state.copy(offline: true);
        return;
      }
      _q = _qTo = (state.open ? 1 : low) * voice.gain(p.surah);
      try {
        await _quran!.volume(_q);
        await _quran!.recite(f, (i) {
          if (turn != _turn || !state.on) return;
          state = state.copy(ayah: () => (surah: p.surah, ayah: i + 1));
          _level();
        });
      } catch (_) {}
      if (turn == _turn && state.on) _recite(after: rest);
    });
  }

  /// The ayahs on this phone, fetched the first time; null when that was not possible.
  Future<List<File>?> _files(SkyVoice v, SkyPassage p) async {
    final fetch = ref.read(fileFetcherProvider), dir = ref.read(skyAyatDirProvider);
    try {
      final d = Directory('${(await dir()).path}/${v.name}');
      await d.create(recursive: true);
      final files = [for (var a = 1; a <= p.ayahs; a++) File('${d.path}/${p.surah}_$a.mp3')];
      await Future.wait([
        for (final (i, f) in files.indexed)
          if (!f.existsSync()) fetch(v.url(p.surah, i + 1), f),
      ]);
      return files;
    } catch (_) {
      return null;
    }
  }

  /// Glides to how loud things should be now.
  void _level({double seconds = 1.6, bool silent = false, VoidCallback? then}) {
    if (!silent) {
      final all = !state.on ? 0.0 : (state.open ? 1.0 : low);
      _nTo = all * (state.ayah == null ? 1 : under);
      _qTo = all * (_passage == null ? 1 : state.voice.gain(_passage!.surah));
    }
    _step = .05 / seconds;
    _fade?.cancel();
    _fade = Timer.periodic(const Duration(milliseconds: 50), (t) {
      double near(double v, double to) => v < to ? math.min(to, v + _step) : math.max(to, v - _step);
      _n = near(_n, _nTo);
      _q = near(_q, _qTo);
      unawaited(_nature?.volume(_n).catchError((Object _) {}));
      unawaited(_quran?.volume(_q).catchError((Object _) {}));
      if (_n == _nTo && _q == _qTo) {
        t.cancel();
        then?.call();
      }
    });
  }
}

final skySoundProvider = NotifierProvider<SkySoundController, SkySound>(SkySoundController.new);
