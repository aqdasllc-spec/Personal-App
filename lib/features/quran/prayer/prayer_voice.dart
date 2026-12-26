import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/quran_downloads.dart';
import '../application/quran_providers.dart';
import '../data/quran_data.dart';
import 'islamic.dart';
import 'occasion.dart';
import 'prayer.dart';
import 'prayer_providers.dart';

/// Ayahs [from] to [to] of a surah.
typedef AyahSpan = ({int surah, int from, int to});

/// What is recited when "Did you pray?" stays unanswered: about leaving prayer, and a minute later about coming back.
const prayerVoiceAyat = <Prayer, (AyahSpan, AyahSpan)>{
  Prayer.fajr: ((surah: 19, from: 59, to: 59), (surah: 19, from: 60, to: 60)),
  Prayer.dhuhr: ((surah: 74, from: 42, to: 43), (surah: 39, from: 53, to: 53)),
  Prayer.asr: ((surah: 107, from: 4, to: 5), (surah: 11, from: 114, to: 114)),
  Prayer.maghrib: ((surah: 68, from: 42, to: 43), (surah: 25, from: 70, to: 70)),
  Prayer.isha: ((surah: 63, from: 9, to: 9), (surah: 3, from: 135, to: 135)),
};

/// The voices, from the same place as the Tilawat: Arabic, and the Urdu translation.
const voiceArabic = Reciter('ar.alafasy', 'Mishary Rashid Alafasy', '', 128);
const voiceUrdu = Reciter('ur.khan', 'Shamshad Ali Khan', '', 64);

/// The part that runs in the phone while the app is closed (android PrayerVoice.kt).
abstract class PrayerVoicePort {
  bool get available;

  /// Sends the coming questions and the ayat. True when every recording is on the phone.
  Future<bool> set(String data);

  /// Plays one prayer's ayat now. Returns why it cannot be heard ("quiet", "call", "masjid", "files", "refused"), or null.
  Future<String?> tryIt(String prayer, String title);

  /// [heard] is called when a button was tapped while the app is open.
  void onAnswer(void Function() heard);
}

class AndroidPrayerVoice implements PrayerVoicePort {
  static const _ch = MethodChannel('auraaq/voice');

  @override
  bool get available => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<bool> set(String data) async => await _ch.invokeMethod<bool>('set', data) ?? false;

  @override
  Future<String?> tryIt(String prayer, String title) => _ch.invokeMethod<String>('try', {'prayer': prayer, 'title': title});

  @override
  void onAnswer(void Function() heard) => _ch.setMethodCallHandler((c) async {
    if (c.method == 'answered') heard();
  });
}

final prayerVoicePortProvider = Provider<PrayerVoicePort>((_) => AndroidPrayerVoice());

/// The places of [s]'s ayahs in the whole Quran, from 0.
List<int> spanIndexes(QuranData q, AyahSpan s) => [for (var a = s.from; a <= s.to; a++) q.surahs[s.surah - 1].firstIndex + a - 1];

/// Keeps the phone's list of last questions and the recordings up to date. True when all recordings are there, null
/// before it is known.
class PrayerVoiceController extends Notifier<bool?> {
  Future<void>? _busy;
  bool _again = false;

  @override
  bool? build() {
    final port = ref.read(prayerVoicePortProvider);
    if (port.available) port.onAnswer(() => unawaited(ref.read(applyPrayerAnswersProvider)().catchError((Object _) => 0)));
    return null;
  }

  /// Several changes at once are sent one after the other, the last one always.
  Future<void> sync() {
    if (!ref.read(prayerVoicePortProvider).available) return Future.value();
    _again = true;
    return _busy ??= _run().whenComplete(() => _busy = null);
  }

  Future<void> _run() async {
    while (_again && ref.mounted) {
      _again = false;
      try {
        await _send();
      } catch (_) {} // tried again with the next change, or when the app is opened
    }
  }

  Future<void> _send() async {
    // never from settings or marks that have not been read yet
    await ref.read(prayerSettingsProvider.notifier).ready;
    await ref.read(occasionProvider.notifier).ready;
    if (!await ref.read(prayerLogProvider.notifier).ready || !ref.mounted) return;
    final p = ref.read(prayerSettingsProvider), s = ref.read(islamicRemindersProvider);
    final port = ref.read(prayerVoicePortProvider);
    final asks = lastQuestions(p, s, DateTime.now(), log: ref.read(prayerLogProvider), shortUntil: ref.read(occasionProvider).shortUntil(DateTime.now()));
    if (asks.isEmpty) {
      await port.set('{}');
      return;
    }
    final q = await ref.read(quranBaseProvider.future);
    final base = await ref.read(quranAudioDirProvider.future);
    if (!ref.mounted) return;
    File file(Reciter r, int i) => File('${base.path}/${r.id}/${i + 1}.mp3');
    Map<String, Object> side(AyahSpan x) {
      final all = spanIndexes(q, x);
      return {
        'ar': [for (final i in all) q.uthmani[i]].join(' ۝ '),
        'ur': [for (final i in all) q.urdu[i]].join(' '),
        's': '${q.surahs[x.surah - 1].name} ${x.surah}:${x.from}${x.to > x.from ? '-${x.to}' : ''}',
        'f': [for (final r in [voiceArabic, voiceUrdu]) for (final i in all) file(r, i).path],
      };
    }

    final data = jsonEncode({
      'asks': asks,
      'ayat': {for (final e in prayerVoiceAyat.entries) e.key.name: [side(e.value.$1), side(e.value.$2)]},
    });
    var ready = await port.set(data); // the questions do not wait for the recordings
    if (!ready && ref.mounted) {
      final fetch = ref.read(fileFetcherProvider);
      for (final e in prayerVoiceAyat.values) {
        for (final i in [...spanIndexes(q, e.$1), ...spanIndexes(q, e.$2)]) {
          for (final r in [voiceArabic, voiceUrdu]) {
            final f = file(r, i);
            if (f.existsSync() && f.lengthSync() > 0) continue;
            await f.parent.create(recursive: true);
            try {
              await fetch(r.ayahUrl(i + 1), f);
            } catch (_) {
              if (ref.mounted) state = false; // no internet: the next time
              return;
            }
            if (!ref.mounted) return;
          }
        }
      }
      ready = await port.set(data);
    }
    if (ref.mounted) state = ready;
  }
}

final prayerVoiceProvider = NotifierProvider<PrayerVoiceController, bool?>(PrayerVoiceController.new);
