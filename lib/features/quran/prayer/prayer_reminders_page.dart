import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:path_provider/path_provider.dart';

import '../../../design_system/tokens.dart';
import '../../planner/application/planner_controller.dart' show reminderSchedulerProvider;
import '../../planner/domain/reminders.dart';
import '../application/quran_downloads.dart' show fileFetcherProvider;
import 'battery.dart';
import 'dhikr.dart';
import 'islamic.dart';
import 'islamic_dates_page.dart' show ClockButton;
import 'masjid_quiet.dart';
import 'prayer.dart';
import 'prayer_providers.dart';
import 'prayer_ringer.dart';
import 'prayer_ui.dart';
import 'prayer_voice.dart';

/// Lets the user choose a sound file (e.g. an Azan) and keeps a copy for the alarm. Returns the copy's path relative to
/// the app's documents folder, or null if nothing was chosen. A function so tests need no file picker.
final prayerSoundPickerProvider = Provider<Future<String?> Function()>((_) => () async {
  final picked = await FilePicker.pickFiles(type: FileType.audio);
  final path = picked.singleOrNull?.path;
  if (path == null) return null;
  final docs = await getApplicationDocumentsDirectory();
  final name = path.split(Platform.pathSeparator).last.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  final rel = 'prayer_sounds/${DateTime.now().millisecondsSinceEpoch}_$name';
  final dest = File('${docs.path}/$rel');
  await dest.parent.create(recursive: true);
  await File(path).copy(dest.path);
  return rel;
});

/// The name to show for a chosen sound file.
String soundName(String? rel) {
  if (rel == null) return '';
  final last = rel.split('/').last;
  final cut = last.indexOf('_');
  return cut > 0 && int.tryParse(last.substring(0, cut)) != null ? last.substring(cut + 1) : last;
}

/// Plays the qanun right away, to hear it; a second tap stops it. True while it plays.
class SoundPreview extends Notifier<PrayerTone?> {
  ja.AudioPlayer? _p;
  int _turn = 0; // only the latest tap may say it has ended
  @override
  PrayerTone? build() {
    ref.onDispose(() => _p?.dispose());
    return null;
  }

  Future<void> stop() async {
    _turn++;
    if (state != null) state = null;
    await _p?.stop();
  }

  /// Plays [t], or stops it when it is the one playing.
  Future<void> toggle(PrayerTone t) async {
    if (state == t) return stop();
    final turn = ++_turn;
    state = t;
    try {
      final p = _p ??= ja.AudioPlayer();
      await p.stop();
      if (t.asset != null) {
        await p.setAsset(t.asset!);
      } else {
        final docs = await getApplicationDocumentsDirectory();
        if (!await recitation(t, docs, ref.read(fileFetcherProvider))) {
          throw Exception('not on the phone, and no internet');
        }
        if (turn != _turn) return;
        await p.setFilePath('${docs.path}/${t.file}');
      }
      if (turn != _turn) return;
      await p.play();
      if (turn == _turn) await p.stop();
    } catch (e) {
      debugPrint('${t.label} could not be played: $e');
    }
    if (ref.mounted && turn == _turn) state = null;
  }
}

/// The built-in sound being listened to, if any.
final soundPreviewProvider = NotifierProvider.autoDispose<SoundPreview, PrayerTone?>(SoundPreview.new);

/// The reminders of the day: at the adhan, before the iqamah, on Fridays, and the gentle ones.
class PrayerRemindersPage extends ConsumerStatefulWidget {
  const PrayerRemindersPage({super.key, this.now});
  final DateTime Function()? now;
  @override
  ConsumerState<PrayerRemindersPage> createState() => _PrayerRemindersPageState();
}

class _PrayerRemindersPageState extends ConsumerState<PrayerRemindersPage> with WidgetsBindingObserver {
  late final TextEditingController _words;
  Timer? _save;

  PrayerSettings get _cur => ref.read(prayerSettingsProvider);
  void _set(PrayerSettings v) => _notifier.set(v);
  late final PrayerSettingsController _notifier;
  DateTime get _now => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _notifier = ref.read(prayerSettingsProvider.notifier);
    _words = TextEditingController(text: _cur.secondWords);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // back from the phone's battery settings: look again
    if (state == AppLifecycleState.resumed) ref.invalidate(batteryUnrestrictedProvider);
  }

  /// The words are saved a moment after typing stops, and when leaving the page.
  void _commitWords() {
    _save?.cancel();
    final w = _words.text.trim(), s = _notifier.current;
    if (w != s.secondWords) _notifier.set(s.copyWith(secondWords: w.isEmpty ? defaultGetUpWords : w));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_save?.isActive ?? false) {
      _save!.cancel();
      // not while the page is being taken down: other screens may be listening
      final commit = _notifier, w = _words.text.trim();
      Future.microtask(() => commit.set(commit.current.copyWith(secondWords: w.isEmpty ? defaultGetUpWords : w)));
    }
    _words.dispose();
    super.dispose();
  }

  void _say(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _allow() async {
    final sched = ref.read(reminderSchedulerProvider);
    if (!await sched.hasPermission()) await sched.requestPermission();
  }

  Future<void> _bells(Set<Prayer> a) async {
    if (a.length > _cur.alerts.length) await _allow();
    if (mounted) _set(_cur.copyWith(alerts: a));
  }

  Future<void> _chooseSound() async {
    final now = _tone(_cur);
    final t = await showModalBottomSheet<PrayerTone>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => _SoundSheet(current: now));
    if (!mounted) return;
    await ref.read(soundPreviewProvider.notifier).stop();
    if (t == null || !mounted) return;
    if (t != PrayerTone.own) return _set(_cur.withToneForAll(t));
    try {
      final file = await ref.read(prayerSoundPickerProvider)();
      if (file != null && mounted) _set(_cur.withToneForAll(t, sound: file));
    } catch (e) {
      _say('Could not use that file: $e');
    }
  }

  Future<void> _chooseSecond() async {
    final t = await showModalBottomSheet<PrayerTone>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => _SoundSheet(current: _cur.secondTone, iqamah: true));
    if (!mounted) return;
    await ref.read(soundPreviewProvider.notifier).stop();
    if (t == null || !mounted) return;
    if (t != PrayerTone.own) return _set(_cur.copyWith(secondTone: t));
    try {
      final file = await ref.read(prayerSoundPickerProvider)();
      if (file != null && mounted) _set(_cur.copyWith(secondTone: t, secondSound: file));
    } catch (e) {
      _say('Could not use that file: $e');
    }
  }

  /// The one sound of all the adhan reminders; null when they differ (chosen in an older version).
  static PrayerTone? _tone(PrayerSettings s) {
    final all = {for (final p in Prayer.values.where((p) => p.isPrayer)) s.toneOf(p)};
    return all.length == 1 ? all.single : null;
  }

  Future<void> _tryIt(bool again) async {
    _commitWords();
    await _allow();
    final s = _cur, n = prayerNow(s, _now), p = n.next == Prayer.sunrise ? Prayer.dhuhr : n.next;
    final at = DateTime.now().add(const Duration(seconds: 5));
    final r = again ? iqamahReminder(s, p, at, id: 0, payload: 'prayer-again:test') : adhanReminder(s, p, at, id: 0, payload: 'prayer:test');
    final sched = ref.read(reminderSchedulerProvider);
    if (PrayerTone.values.byName(r.tone).rings) {
      final res = await ref.read(prayerRingerProvider).test(r);
      if (!res.ok) await sched.testPrayerAlarm(Reminder(id: 0, at: at, title: r.title, body: r.body, payload: r.payload, tone: PrayerTone.alarm.name, insistent: r.insistent));
      _say(res.ok ? (res.problem ?? 'It sounds in 5 seconds. Tap “I’m up” to stop it.') : 'This phone cannot play it as an alarm; it comes as a loud notification.');
    } else {
      final ok = await sched.testPrayerAlarm(r);
      _say(ok ? 'It comes in 5 seconds.' : 'Notifications are not allowed for Auraaq. Allow them in the phone’s settings.');
    }
  }

  Future<void> _fullTest() async {
    await _allow();
    final tests = _notifier.fullTest();
    if (mounted) _say('Lock the phone and wait: the adhan reminder comes at ${hm(context, tests.first.at)}, the second a minute later.');
  }

  void _seti(IslamicSettings v) => ref.read(islamicRemindersProvider.notifier).set(v);
  IslamicSettings get _curi => ref.read(islamicRemindersProvider);

  /// A reminder's own small page; it follows the settings while it is open.
  void _open(String title, List<Widget> Function(BuildContext, WidgetRef) children) => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => Consumer(builder: (context, ref, _) => PrayerScaffold(title: title, listKey: const Key('reminder-page'), children: children(context, ref))),
  )));

  Future<void> _pickTime(Clock at, void Function(Clock) picked) async {
    final v = await showTimePicker(context: context, initialTime: TimeOfDay(hour: at.hour, minute: at.minute));
    if (v != null && mounted) picked((hour: v.hour, minute: v.minute));
  }

  String _clock(Clock v) => hm(context, DateTime(2026, 1, 1, v.hour, v.minute));

  static Widget _box(Widget child) => Padding(padding: const EdgeInsets.fromLTRB(Space.s16, Space.s12, Space.s16, Space.s12), child: child);

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(prayerSettingsProvider), i = ref.watch(islamicRemindersProvider);
    final five = [for (final p in Prayer.values) if (p.isPrayer) p];
    final tone = _tone(s);
    final problem = ref.watch(prayerRingProblemProvider);
    final battery = ref.watch(batteryUnrestrictedProvider).value;
    final voice = ref.watch(prayerVoicePortProvider).available && i.voice;
    final sound = tone == null ? 'Different sounds' : (tone == PrayerTone.own ? soundName(s.sounds[Prayer.fajr]) : tone.label);
    final which = s.alerts.length == five.length ? 'All five' : (s.alerts.length < 3 ? five.where(s.alerts.contains).map((p) => p.english).join(', ') : '${s.alerts.length} prayers');

    return PrayerScaffold(
      title: 'Reminders',
      listKey: const Key('prayer-reminders'),
      children: [
        if (problem != null) _Notice(key: const Key('ring-problem'), text: problem),
        if (battery == false)
          _Notice(
            key: const Key('battery-warning'),
            text: 'Battery saving on this phone may delay or block reminders.',
            action: FilledButton.tonal(key: const Key('battery-allow'), onPressed: () => ref.read(batteryPortProvider).askUnrestricted(), child: const Text('Allow them on time')),
          ),
        Group(
          title: 'Each prayer',
          children: [
            _Line(switchKey: const Key('adhan-on'), title: 'At the adhan', now: '$which · $sound', value: s.alerts.isNotEmpty, onChanged: (v) => _bells(v ? five.toSet() : {}), onOpen: () => _open('At the adhan', _adhanPage)),
            _Line(
              switchKey: const Key('prayer-second'),
              title: 'Before the iqamah',
              now: '${s.iqamahBefore} min before',
              value: s.iqamahOn,
              onChanged: (v) async {
                if (v) await _allow();
                if (mounted) _set(_cur.copyWith(iqamahOn: v));
              },
              onOpen: () => _open('Before the iqamah', _iqamahPage),
            ),
            _Line(
              switchKey: const Key('ask-prayed'),
              title: 'Did you pray?',
              now: voice ? 'Asks twice, then recites' : '${i.askAfterMinutes} min after the adhan',
              value: i.askPrayed,
              onChanged: (v) => _seti(_curi.copyWith(askPrayed: v)),
              onOpen: () => _open('Did you pray?', _askPage),
            ),
          ],
        ),
        if (ref.watch(dhikrPortProvider).available)
          Group(
            title: 'Through the day',
            children: [
              _Line(switchKey: const Key('dhikr'), title: 'Remember Allah', now: i.dhikrEars ? '3 times · in your earphones' : '3 times · softly', value: i.dhikr, onChanged: (v) => _seti(_curi.copyWith(dhikr: v)), onOpen: () => _open('Remember Allah', _dhikrPage)),
            ],
          ),
        Group(
          title: 'Every evening',
          children: [
            _Line(
              switchKey: const Key('evening-check'),
              title: 'Fill in the day, and Surah Al-Mulk',
              now: _clock(i.reviewAt),
              value: i.review,
              onChanged: (v) => _seti(_curi.copyWith(review: v)),
              onOpen: () => _pickTime(i.reviewAt, (v) => _seti(_curi.copyWith(reviewAt: v))),
            ),
            if (!i.review)
              _Line(switchKey: const Key('mulk'), title: 'Only Surah Al-Mulk', now: _clock(i.mulkAt), value: i.mulk, onChanged: (v) => _seti(_curi.copyWith(mulk: v)), onOpen: () => _pickTime(i.mulkAt, (v) => _seti(_curi.copyWith(mulkAt: v)))),
            if (i.review && !i.askPrayed) _qaza(i),
          ],
        ),
        Group(
          title: 'Friday',
          children: [
            _Line(
              switchKey: const Key('jumuah'),
              title: "Jumu'ah",
              now: '${i.jumuahBefore} min before ${_clock(i.khutbahAt)}',
              value: i.jumuah,
              onChanged: (v) => _seti(_curi.copyWith(jumuah: v)),
              onOpen: () => _open("Jumu'ah", _fridayPage),
            ),
            _Line(switchKey: const Key('kahf'), title: 'Surah Al-Kahf', now: _clock(i.kahfAt), value: i.kahf, onChanged: (v) => _seti(_curi.copyWith(kahf: v)), onOpen: () => _pickTime(i.kahfAt, (v) => _seti(_curi.copyWith(kahfAt: v)))),
          ],
        ),
        if (s.hasReminders)
          Center(
            child: TextButton(key: const Key('reliability'), onPressed: () => _open('Check that they come', _checkPage), child: const Text('Check that they come')),
          ),
      ],
    );
  }

  List<Widget> _adhanPage(BuildContext context, WidgetRef ref) {
    final s = ref.watch(prayerSettingsProvider), tone = _tone(s);
    final five = [for (final p in Prayer.values) if (p.isPrayer) p];
    return [
      Group(children: [_box(Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CellRow<Prayer>(
                    cells: [for (final p in five) ('bell-${p.name}', p, p.english)],
                    chosen: s.alerts.toSet(),
                    onTap: (p) => _bells(_cur.alerts.contains(p) ? ({..._cur.alerts}..remove(p)) : {..._cur.alerts, p}),
                  ),
                  const SizedBox(height: Space.s8),
                  _SoundRow(
                    name: 'adhan',
                    label: tone == null ? 'Different sounds' : (tone == PrayerTone.own ? soundName(s.sounds[Prayer.fajr]) : tone.label),
                    clip: tone?.clip == null ? null : tone,
                    onTry: () => _tryIt(false),
                    onChange: _chooseSound,
                  ),
                  _Rings(name: 'first', value: s.firstRing, twice: tone?.rings ?? true, onChanged: (v) => _set(_cur.copyWith(firstRing: v))),
                ],
              ))]),
      if (s.alerts.isNotEmpty) Group(children: [SwitchRow(
                switchKey: const Key('adhan-text'),
                title: 'A short ayah or hadith with it',
                subtitle: 'About prayer; another one each time',
                value: s.texts,
                onChanged: (v) => _set(_cur.copyWith(texts: v)),
              )]),
    ];
  }

  List<Widget> _iqamahPage(BuildContext context, WidgetRef ref) {
    final s = ref.watch(prayerSettingsProvider), t = Theme.of(context).textTheme, small = t.bodySmall?.copyWith(fontSize: 13);
    final words = s.secondTone == PrayerTone.voice, second = s.secondTone == PrayerTone.same ? _tone(s) : s.secondTone;
    return [
      Group(children: [
        _box(Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SetRow(label: 'Remind me', child: Transform.translate(offset: const Offset(12, 0), child: MinuteStepper(name: 'before', value: s.iqamahBefore, label: '${s.iqamahBefore} min before', min: 1, max: 60, width: 104, onChanged: (v) => _set(_cur.copyWith(iqamahBefore: v))))),
                  const SizedBox(height: Space.s4),
                  SegmentedButton<PrayerTone>(
                    key: const Key('second-tone'),
                    showSelectedIcon: false,
                    segments: const [ButtonSegment(value: PrayerTone.same, label: Text('Sound')), ButtonSegment(value: PrayerTone.voice, label: Text('My words'))],
                    selected: {words ? PrayerTone.voice : PrayerTone.same},
                    onSelectionChanged: (v) => _set(_cur.copyWith(secondTone: v.first)),
                  ),
                  if (!words) ...[
                    const SizedBox(height: Space.s8),
                    _SoundRow(
                      name: 'second',
                      label: s.secondTone == PrayerTone.own ? soundName(s.secondSound) : (s.secondTone == PrayerTone.same ? 'Same as at the adhan' : s.secondTone.label),
                      clip: second?.clip == null ? null : second,
                      onTry: () => _tryIt(true),
                      onChange: _chooseSecond,
                    ),
                  ],
                  if (words) ...[
                    const SizedBox(height: Space.s12),
                    TextField(
                      key: const Key('second-words'),
                      controller: _words,
                      minLines: 1,
                      maxLines: 3,
                      maxLength: 200,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(labelText: 'What it says', counterText: ''),
                      onChanged: (_) {
                        _save?.cancel();
                        _save = Timer(const Duration(milliseconds: 900), _commitWords);
                      },
                      onEditingComplete: () {
                        _commitWords();
                        FocusScope.of(context).unfocus();
                      },
                    ),
                    const SizedBox(height: Space.s4),
                    ListenableBuilder(listenable: _words, builder: (context, _) => Text('You hear: “${getUpSpeech(_words.text, Prayer.fajr, _now, minutes: s.iqamahBefore)}”', key: const Key('second-sample'), style: small)),
                    Text('{prayer} and {min} are filled in for you.${isUrduScript(_words.text) ? ' Urdu letters need an Urdu voice on the phone.' : ''}', style: t.bodySmall),
                  ],
                  _Rings(name: 'second', value: s.secondRing, twice: words || (second?.rings ?? true), onChanged: (v) => _set(_cur.copyWith(secondRing: v))),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Wrap(
                      children: [
                        TextButton(
                          key: const Key('iqamah-times'),
                          style: _flush,
                          onPressed: () => showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => IqamahSheet(now: _now)),
                          child: const Text('Iqamah times'),
                        ),
                        TextButton(key: const Key('prayer-test-second'), style: _flush, onPressed: () => _tryIt(true), child: const Text('Try it')),
                      ],
                    ),
                  ),
                ],
              )),
      ]),
    ];
  }

  List<Widget> _fridayPage(BuildContext context, WidgetRef ref) {
    final i = ref.watch(islamicRemindersProvider);
    return [Group(children: [_box(Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SetRow(label: 'Khutbah at', child: ClockButton(key: const Key('khutbah-at'), value: i.khutbahAt, onPicked: (v) => _seti(_curi.copyWith(khutbahAt: v)))),
                  SetRow(label: 'Remind me', child: _Choose(key: const Key('jumuah-before'), value: i.jumuahBefore, options: const [15, 20, 30, 45, 60, 90], label: (m) => '$m min before', onChanged: (m) => _seti(_curi.copyWith(jumuahBefore: m)))),
                ],
              ))])];
  }

  List<Widget> _askPage(BuildContext context, WidgetRef ref) {
    final i = ref.watch(islamicRemindersProvider);
    return [
      Group(children: [_box(SetRow(label: 'Ask me', child: _Choose(key: const Key('ask-after'), value: i.askAfterMinutes, options: const [20, 30, 45, 60, 90, 120], label: (m) => '$m min after', onChanged: (m) => _seti(_curi.copyWith(askAfterMinutes: m))))),
        if (ref.watch(masjidQuietProvider).enabled)
          _box(Text('Were you at a masjid for that prayer? Then it is ticked by itself and you are not asked.', key: const Key('ask-masjid'), style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 13))),
      ]),
      if (ref.watch(prayerVoicePortProvider).available) Group(children: [SwitchRow(
                switchKey: const Key('voice'),
                title: 'No answer: ask again, then recite',
                subtitle: 'An ayah about leaving prayer, then one about coming back. Not if you were at a masjid',
                value: i.voice,
                onChanged: (v) => _seti(_curi.copyWith(voice: v)),
                details: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SetRow(label: 'Ask again', child: _Choose(key: const Key('voice-before'), value: i.voiceBefore, options: const [15, 20, 30, 45, 60], label: (m) => '$m min before end', onChanged: (m) => _seti(_curi.copyWith(voiceBefore: m)))),
                    SetRow(label: 'For Isha, at', child: ClockButton(key: const Key('voice-isha'), value: i.ishaAt, onPicked: (v) => _seti(_curi.copyWith(ishaAt: v)))),
                    const VoiceTry(),
                  ],
                ),
              )]),
      Group(children: [_qaza(i)]),
    ];
  }

  List<Widget> _dhikrPage(BuildContext context, WidgetRef ref) {
    final i = ref.watch(islamicRemindersProvider), s = ref.watch(prayerSettingsProvider);
    final t = Theme.of(context).textTheme, c = context.colors, small = t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted);
    final at = s.hasLocation ? [for (final x in dhikrTimes(s, _now)) hm(context, x)] : const <String>[];
    return [
      Group(children: [
        for (final w in dhikrWords)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.s16, vertical: Space.s8),
            child: Row(children: [
              Expanded(flex: 2, child: Text('${w.english}\n${w.urdu}', style: small)),
              const SizedBox(width: Space.s12),
              Expanded(flex: 2, child: Text(w.arabic, textAlign: TextAlign.right, textDirection: TextDirection.rtl, style: TextStyle(fontFamily: 'ScheherazadeNew', fontSize: 24, height: 1.5, color: c.text))),
            ]),
          ),
      ]),
      Group(children: [
        _box(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SegmentedButton<bool>(
            key: const Key('dhikr-how'),
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: false, label: Text('Softly')), ButtonSegment(value: true, label: Text('Earphones only'))],
            selected: {i.dhikrEars},
            onSelectionChanged: (v) => _seti(_curi.copyWith(dhikrEars: v.first)),
          ),
          const SizedBox(height: Space.s12),
          Text('${at.isEmpty ? 'Twice before Dhuhr and once before Asr' : 'Today at ${at[0]}, ${at[1]} and ${at[2]}'}, one of these each time. Never at a masjid, in a call, or when your phone is quiet: then you only see the words.', style: small),
          const SizedBox(height: Space.s12),
          OutlinedButton.icon(key: const Key('dhikr-try'), onPressed: _tryDhikr, icon: const Icon(Icons.play_arrow_rounded, size: 18), label: const Text('Hear it now')),
        ])),
      ]),
    ];
  }

  Future<void> _tryDhikr() async {
    String? why;
    try {
      why = await ref.read(dhikrPortProvider).tryIt();
    } catch (_) {
      why = 'refused';
    }
    if (why == null) return;
    _say(switch (why) {
      'quiet' => 'Your phone is on silent or vibrate, so it stays quiet.',
      'masjid' => 'You are at a masjid, so it stays quiet.',
      'call' => 'Not during a call.',
      'ears' => 'Connect your earphones to hear it.',
      _ => 'Your phone did not play it. Try again.',
    });
  }

  Widget _qaza(IslamicSettings i) => SwitchRow(
                switchKey: const Key('auto-qaza'),
                title: 'No answer counts as Qaza',
                subtitle: 'From the next Fajr; you can correct it',
                value: i.autoQaza,
                onChanged: (v) => _seti(_curi.copyWith(autoQaza: v)),
              );

  List<Widget> _checkPage(BuildContext context, WidgetRef ref) {
    final s = ref.watch(prayerSettingsProvider), t = Theme.of(context).textTheme, small = t.bodySmall?.copyWith(fontSize: 13);
    final battery = ref.watch(batteryUnrestrictedProvider).value;
    return [
      Group(children: [
        _box(Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
                    _Coming(settings: s, now: _now),
                    const SizedBox(height: Space.s8),
                    if (ref.watch(prayerScheduledUntilProvider) case final until?)
                      Text('Set until ${MaterialLocalizations.of(context).formatMediumDate(until)}; opening Auraaq moves this on.', key: const Key('prayer-until'), style: small),
                    if (battery == true) Text('Battery saving will not stop them.', key: const Key('battery-ok'), style: small),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Wrap(
                        children: [
                          TextButton(key: const Key('prayer-full-test'), onPressed: _fullTest, child: const Text('Full test in 2 minutes')),
                          TextButton(key: const Key('app-settings'), onPressed: () => ref.read(batteryPortProvider).openAppSettings(), child: const Text('Phone settings')),
                        ],
                      ),
                    ),
                    Text('On Xiaomi, Oppo and Vivo, also turn on Autostart there. These reminders sound even in silent mode.', style: t.bodySmall),
          ],
        )),
      ]),
    ];
  }
}


/// A text button that begins where the text above it does.
final _flush = TextButton.styleFrom(padding: const EdgeInsetsDirectional.only(end: Space.s16), alignment: AlignmentDirectional.centerStart);

/// One reminder: its name, one line of what is set (tap for its choices), and its switch.
class _Line extends StatelessWidget {
  const _Line({required this.switchKey, required this.title, required this.now, required this.value, required this.onChanged, required this.onOpen});
  final Key switchKey;
  final String title, now;
  final bool value;
  final ValueChanged<bool> onChanged;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, c = context.colors;
    return Row(
      children: [
        Expanded(
          child: InkWell(
            key: Key('open-${(switchKey as ValueKey<String>).value}'),
            onTap: value ? onOpen : () => onChanged(true),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.s16, Space.s8, Space.s8, Space.s8),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.titleSmall?.copyWith(fontSize: 15, color: value ? null : c.textMuted)),
                    if (value) Text(now, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodySmall?.copyWith(fontSize: 13, color: c.accent)),
                  ],
                ),
              ),
            ),
          ),
        ),
        Semantics(label: title, child: Switch(key: switchKey, value: value, onChanged: onChanged)),
        const SizedBox(width: Space.s12),
      ],
    );
  }
}

/// "Hear it now", and whether the recordings are on the phone yet.
class VoiceTry extends ConsumerStatefulWidget {
  const VoiceTry({super.key});
  @override
  ConsumerState<VoiceTry> createState() => _VoiceTryState();
}

class _VoiceTryState extends ConsumerState<VoiceTry> {
  String? _said;

  Future<void> _try() async {
    final now = DateTime.now();
    final p = prayerNow(ref.read(prayerSettingsProvider), now).current ?? Prayer.asr;
    String? why;
    try {
      why = await ref.read(prayerVoicePortProvider).tryIt(p.name, askTitle(p, now));
    } catch (_) {
      why = 'refused';
    }
    if (why == 'files') unawaited(ref.read(prayerVoiceProvider.notifier).sync());
    if (!mounted) return;
    setState(
      () => _said = switch (why) {
        null => 'It begins in two seconds. Stop it from the notification.',
        'quiet' => 'Your phone is on silent or vibrate, so it stays quiet. Turn the sound on and try again.',
        'masjid' => 'You are at a masjid, so it stays quiet.',
        'call' => 'Not during a call.',
        'files' => 'The recordings are not on this phone yet. Connect to the internet and try again in a minute.',
        _ => 'Your phone did not let it start. Try again.',
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).extension<AuraaqColors>()!;
    final ready = ref.watch(prayerVoiceProvider);
    final said = _said ?? (ready == false ? 'The recordings are not on this phone yet. They come when there is internet.' : null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(key: const Key('voice-try'), onPressed: _try, icon: const Icon(Icons.play_arrow_rounded), label: const Text('Hear it now')),
        if (said != null) Text(said, key: const Key('voice-said'), style: TextStyle(fontSize: 14, color: c.textMuted)),
      ],
    );
  }
}

class _Choose extends StatelessWidget {
  const _Choose({super.key, required this.value, required this.options, required this.label, required this.onChanged});
  final int value;
  final List<int> options;
  final String Function(int) label;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => DropdownButton<int>(
    value: value,
    underline: const SizedBox(),
    borderRadius: BorderRadius.circular(12),
    items: [for (final m in {...options, value}.toList()..sort()) DropdownMenuItem(value: m, child: Text(label(m)))],
    onChanged: (m) => m == null ? null : onChanged(m),
  );
}

class _Notice extends StatelessWidget {
  const _Notice({super.key, required this.text, this.action});
  final String text;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      margin: const EdgeInsets.only(bottom: Space.s16),
      padding: const EdgeInsets.all(Space.s16),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(Radii.sheet), border: Border.all(color: c.danger), color: c.surface),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: c.danger)), if (action != null) Padding(padding: const EdgeInsets.only(top: Space.s8), child: action)],
      ),
    );
  }
}

/// The chosen sound: hear it, or change it. [clip]: one that can simply be played; the others are tried as a reminder.
class _SoundRow extends ConsumerWidget {
  const _SoundRow({required this.name, required this.label, required this.clip, required this.onTry, required this.onChange});
  final String name, label;
  final PrayerTone? clip;
  final VoidCallback onTry, onChange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors, t = Theme.of(context).textTheme;
    final playing = clip != null && ref.watch(soundPreviewProvider) == clip;
    return Material(
      color: c.surface2,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: Key('$name-sound'),
        borderRadius: BorderRadius.circular(12),
        onTap: onChange,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, Space.s12, 4),
          child: Row(
            children: [
              IconButton(
                key: Key('$name-listen'),
                tooltip: playing ? 'Stop' : 'Listen',
                color: c.accent,
                onPressed: () => clip != null ? ref.read(soundPreviewProvider.notifier).toggle(clip!) : onTry(),
                icon: Icon(playing ? Icons.stop_circle_outlined : Icons.play_circle_outline),
              ),
              Expanded(child: Text(label, key: Key('$name-sound-name'), maxLines: 3, overflow: TextOverflow.ellipsis, style: t.titleSmall?.copyWith(fontSize: 15))),
              Text('Change', style: t.labelLarge?.copyWith(color: c.accent)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Once, twice, or until it is stopped. The phone's own sounds cannot play [twice].
class _Rings extends StatelessWidget {
  const _Rings({required this.name, required this.value, required this.twice, required this.onChanged});
  final String name;
  final Ring value;
  final bool twice;
  final ValueChanged<Ring> onChanged;

  @override
  Widget build(BuildContext context) {
    final now = value == Ring.twice && !twice ? Ring.once : value;
    return Padding(
      padding: const EdgeInsets.only(top: Space.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('It sounds', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontSize: 15)),
          const SizedBox(height: Space.s8),
          CellRow<Ring>(
            cells: [
              for (final r in Ring.values)
                if (twice || r != Ring.twice) ('$name-ring-${r.name}', r, r.label),
            ],
            chosen: {now},
            onTap: onChanged,
          ),
        ],
      ),
    );
  }
}

/// The built-in sounds, each with a button to hear it, and the other ways to be told.
class _SoundSheet extends ConsumerWidget {
  const _SoundSheet({this.current, this.iqamah = false});
  final PrayerTone? current;

  /// For the reminder before the iqamah, which can also sound like the adhan's.
  final bool iqamah;
  static const _others = [PrayerTone.own, PrayerTone.spoken, PrayerTone.alarm, PrayerTone.notification, PrayerTone.vibrate];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors, t = Theme.of(context).textTheme;
    final playing = ref.watch(soundPreviewProvider);
    Widget row(PrayerTone o) => ListTile(
      key: Key('sound-${o.name}'),
      selected: o == current,
      contentPadding: const EdgeInsets.fromLTRB(Space.s16, 0, Space.s8, 0),
      leading: Icon(o == current ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: o == current ? c.accent : null),
      title: Text(o == PrayerTone.same ? 'Same as at the adhan' : o.label),
      trailing: o.clip == null
          ? null
          : IconButton(
              key: Key('listen-${o.name}'),
              tooltip: playing == o ? 'Stop' : 'Listen to ${o.label}',
              color: c.accent,
              onPressed: () => ref.read(soundPreviewProvider.notifier).toggle(o),
              icon: Icon(playing == o ? Icons.stop_circle_outlined : Icons.play_circle_outline),
            ),
      onTap: () => Navigator.pop(context, o),
    );
    Widget title(String s) => Padding(padding: const EdgeInsets.fromLTRB(Space.s16, Space.s8, Space.s16, Space.s4), child: Semantics(header: true, child: Text(s, style: t.titleSmall?.copyWith(color: c.textMuted))));
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          key: const Key('sound-sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (iqamah) row(PrayerTone.same),
            title('Recited'),
            for (final o in [PrayerTone.taha14, PrayerTone.baqarah43, iqamah ? PrayerTone.hayyaFalah : PrayerTone.hayyaSalah]) row(o),
            title('Instruments'),
            for (final o in PrayerTone.values) if (o.asset != null && o != PrayerTone.hayyaSalah && o != PrayerTone.hayyaFalah) row(o),
            title('Other'),
            for (final o in _others) if (!iqamah || o != PrayerTone.spoken) row(o),
          ],
        ),
      ),
    );
  }
}

/// When the iqamah is at the user's mosque: minutes after each adhan, and which prayers get the reminder.
class IqamahSheet extends ConsumerWidget {
  const IqamahSheet({super.key, required this.now});
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(prayerSettingsProvider), day = prayerDay(s, now);
    final t = Theme.of(context).textTheme, c = context.colors;
    // always from the settings of this moment: two quick taps must both count
    void set(PrayerSettings Function(PrayerSettings) change) {
      final n = ref.read(prayerSettingsProvider.notifier);
      n.set(change(n.current));
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.s16, 0, Space.s8, Space.s16),
        child: Column(
          key: const Key('iqamah-sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Iqamah times', style: t.titleLarge),
            Text('Minutes after the adhan at your mosque.', style: t.bodyMedium?.copyWith(color: c.textMuted)),
            const SizedBox(height: Space.s8),
            for (final p in Prayer.values.where((p) => p.isPrayer))
              Row(
                children: [
                  Checkbox(
                    key: Key('iqamah-on-${p.name}'),
                    value: !s.iqamahOff.contains(p),
                    onChanged: (v) => set((s) => s.copyWith(iqamahOff: v == true ? ({...s.iqamahOff}..remove(p)) : {...s.iqamahOff, p})),
                  ),
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.english, style: t.titleSmall?.copyWith(fontSize: 15)),
                            Text(
                              s.iqamahOff.contains(p) ? 'No reminder' : 'Reminder ${hm(context, day.times[p]!.add(Duration(minutes: s.remindAfter(p))))}',
                              key: Key('iqamah-at-${p.name}'),
                              style: t.bodySmall,
                            ),
                          ],
                        ),
                        MinuteStepper(
                          name: 'iqamah-${p.name}',
                          value: s.iqamahAfter(p),
                          label: '${s.iqamahAfter(p)} min',
                          min: 1,
                          max: 120,
                          width: 56,
                          onChanged: (v) => set((s) => s.copyWith(iqamah: {...s.iqamah, p: v})),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// The next few reminders, with whether each is really set on the phone (alarms are checked with the alarm service).
class _Coming extends ConsumerStatefulWidget {
  const _Coming({required this.settings, required this.now});
  final PrayerSettings settings;
  final DateTime now;
  @override
  ConsumerState<_Coming> createState() => _ComingState();
}

class _ComingState extends ConsumerState<_Coming> {
  Map<int, DateTime>? _set;
  Set<int>? _notes;
  Timer? _again;

  @override
  void initState() {
    super.initState();
    _check();
    // the alarms are set in the background after a change: look again shortly
    _again = Timer.periodic(const Duration(seconds: 4), (_) => _check());
  }

  @override
  void dispose() {
    _again?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    try {
      final p = await ref.read(prayerRingerProvider).pending();
      final n = await ref.read(reminderSchedulerProvider).pendingIds();
      if (mounted) {
        setState(() {
          _set = p;
          _notes = n;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, c = context.colors;
    final next = prayerAlarms(widget.settings, widget.now, days: 2).take(4).toList();
    return Column(
      key: const Key('prayer-coming'),
      children: [
        for (final r in next)
          Builder(
            builder: (context) {
              final rings = PrayerTone.values.where((x) => x.name == r.tone).firstOrNull?.rings ?? false;
              final ok = rings ? (_set?[r.id]?.millisecondsSinceEpoch ?? -1) ~/ 1000 == r.at.millisecondsSinceEpoch ~/ 1000 : (_notes?.contains(r.id) ?? false);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(child: Text('${hm(context, r.at)}  ${r.title.split(' · ').first}', style: t.bodyMedium)),
                    const SizedBox(width: Space.s8),
                    Text(_set == null ? '…' : (ok ? 'set ✓' : 'setting…'), key: Key('coming-${r.id}'), style: t.bodySmall?.copyWith(color: ok ? c.ok : c.textMuted, fontWeight: FontWeight.w600)),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}
