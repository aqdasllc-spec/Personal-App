import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../reminders/reminder_providers.dart' show reminderSchedulerProvider;
import '../presentation/quran_style.dart';
import 'prayer_strip.dart' show PrayerInUrdu;
import 'night.dart';
import 'prayer.dart';
import 'prayer_providers.dart';
import 'prayer_ui.dart';

/// What the water of a prayer does now: [waits] = between the adhan and the iqamah, full and still; [sinks] = until its
/// time ends; [rises] = towards the adhan of the next one.
enum Tide { waits, sinks, rises }

/// The prayer that counts now, how full it is, how much of the wait for the iqamah is left, and what the clock counts to.
typedef PrayerTide = ({Prayer prayer, Tide tide, double level, double wait, DateTime to});

/// The day [now] belongs to (until Fajr it is still yesterday), its times and when each time ends.
typedef TideDay = ({DateTime date, Map<Prayer, DateTime> at, Map<Prayer, DateTime> ends});

TideDay tideDay(PrayerSettings s, DateTime now) {
  final date = openPrayerDay(s, now), at = prayerDay(s, date).times;
  final next = prayerDay(s, DateTime(date.year, date.month, date.day + 1)).times[Prayer.fajr]!;
  return (date: date, at: at, ends: {Prayer.fajr: at[Prayer.sunrise]!, Prayer.dhuhr: at[Prayer.asr]!, Prayer.asr: at[Prayer.maghrib]!, Prayer.maghrib: at[Prayer.isha]!, Prayer.isha: next});
}

PrayerTide prayerTide(PrayerSettings s, PrayerLog log, DateTime now) {
  final d = tideDay(s, now), five = Prayer.values.where((p) => p.isPrayer);
  double part(DateTime from, DateTime to) => to.isAfter(from) ? (to.difference(now).inMilliseconds / to.difference(from).inMilliseconds).clamp(0.0, 1.0) : 0;
  for (final p in five) {
    final at = d.at[p]!, end = d.ends[p]!;
    if (now.isBefore(at) || !now.isBefore(end) || log.on(d.date, p) != null) continue;
    final iqamah = at.add(Duration(minutes: s.iqamahAfter(p)));
    if (now.isBefore(iqamah) && iqamah.isBefore(end)) return (prayer: p, tide: Tide.waits, level: 1, wait: part(at, iqamah), to: iqamah);
    return (prayer: p, tide: Tide.sinks, level: part(iqamah.isBefore(end) ? iqamah : at, end), wait: 0, to: end);
  }
  final next = five.where((p) => d.at[p]!.isAfter(now)).firstOrNull;
  final to = next == null ? d.ends[Prayer.isha]! : d.at[next]!;
  final past = five.where((p) => !d.at[p]!.isAfter(now)).lastOrNull;
  return (prayer: next ?? Prayer.fajr, tide: Tide.rises, level: past == null ? 1 : 1 - part(d.at[past]!, to), wait: 0, to: to);
}

/// How the reminders of one prayer stand.
enum Calls { adhan, both, iqamah, off }

Calls callsOf(PrayerSettings s, Prayer p) {
  final a = s.alerts.contains(p), i = s.iqamahOn && !s.iqamahOff.contains(p);
  return a ? (i ? Calls.both : Calls.adhan) : (i ? Calls.iqamah : Calls.off);
}

PrayerSettings withCalls(PrayerSettings s, Prayer p, Calls c) {
  final a = c == Calls.adhan || c == Calls.both, i = c == Calls.iqamah || c == Calls.both;
  final five = Prayer.values.where((p) => p.isPrayer).toSet();
  // switched on for this one only: the others stay as they were, without
  final off = {...(s.iqamahOn ? s.iqamahOff : five)};
  i ? off.remove(p) : off.add(p);
  return s.copyWith(alerts: a ? {...s.alerts, p} : ({...s.alerts}..remove(p)), iqamahOn: off.length < five.length, iqamahOff: off.length < five.length ? off : s.iqamahOff);
}

/// The dhikr after each prayer, counted today: 33, 33 and 34.
class DhikrCount extends Notifier<Map<String, int>> {
  @override
  Map<String, int> build() => const {};
  void tap(String key) {
    final n = (state[key] ?? 0) >= 100 ? 0 : (state[key] ?? 0) + 1;
    state = {...state, key: n};
    const {33, 66, 100}.contains(n) ? HapticFeedback.heavyImpact() : HapticFeedback.selectionClick();
  }
}

final dhikrCountProvider = NotifierProvider<DhikrCount, Map<String, int>>(DhikrCount.new);

/// A count as "12 / 33" and its words.
(String, String) dhikrShown(int n, bool urdu) {
  const en = ['SubhanAllah', 'Alhamdulillah', 'Allahu Akbar'], ur = ['سبحان اللہ', 'الحمدللہ', 'اللہ اکبر'];
  if (n == 0) return urdu ? ('گنیں', 'ذکر') : ('Count', 'Dhikr');
  if (n >= 100) return urdu ? ('مکمل', 'ذکر') : ('Done', 'Dhikr');
  final k = n < 33 ? 0 : (n < 66 ? 1 : 2), c = n - 33 * k, of = k == 2 ? 34 : 33;
  return (urdu ? '${urduDigits(c)} / ${urduDigits(of)}' : '$c / $of', (urdu ? ur : en)[k]);
}

/// The five prayers as five glasses of water. Tap: prayed, and a line with the rest opens for a few seconds. Tap again
/// while it is open: undone. Hold: the line without marking.
class WaterPrayers extends ConsumerStatefulWidget {
  const WaterPrayers({super.key, required this.now, required this.tide, required this.urdu, this.iqamahTimes = false});
  final DateTime now;
  final PrayerTide tide;
  final bool urdu;

  /// All five show their iqamah for a moment.
  final bool iqamahTimes;

  static const hintKey = 'water_hint', stays = Duration(seconds: 6), peeks = Duration(seconds: 3), staysLong = Duration(seconds: 12);
  @override
  ConsumerState<WaterPrayers> createState() => WaterPrayersState();
}

class WaterPrayersState extends ConsumerState<WaterPrayers> with TickerProviderStateMixin {
  Prayer? _open;
  bool _deep = false, _hint = false;

  /// Shows the countdown to its iqamah for a moment, in place of its time.
  Prayer? _peek;
  Timer? _peeking;
  int _fingers = 0;
  final _masjid = <Prayer>{};
  late final _leave = AnimationController(vsync: this, duration: WaterPrayers.stays, animationBehavior: AnimationBehavior.preserve)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) _close();
    });

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      try {
        final seen = await ref.read(syncedStoreProvider).state(WaterPrayers.hintKey) == '1';
        if (mounted && !seen) setState(() => _hint = true);
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _peeking?.cancel();
    _leave.dispose();
    super.dispose();
  }

  bool get _urdu => widget.urdu;
  PrayerSettings get _s => ref.read(prayerSettingsProvider);

  void _close() => setState(() {
    _open = null;
    _deep = false;
    _leave.stop();
  });

  /// The line stays a while after the last touch; with a screen reader until it is closed.
  void _stay() {
    _leave.stop();
    _leave.value = 0;
    if (_open == null || _fingers > 0 || MediaQuery.accessibleNavigationOf(context)) return;
    _leave
      ..duration = _deep ? WaterPrayers.staysLong : WaterPrayers.stays
      ..forward(from: 0);
  }

  void _show(Prayer p) {
    setState(() {
      if (_open != p) _deep = false;
      _open = p;
    });
    _knows();
    _stay();
  }

  void _knows() {
    if (!_hint) return;
    setState(() => _hint = false);
    ref.read(syncedStoreProvider).setState(WaterPrayers.hintKey, '1');
  }

  /// The circle is the status and nothing else: prayed, or taken back.
  void _mark(Prayer p, TideDay d) {
    _knows();
    if (d.at[p]!.isAfter(widget.now)) {
      final at = d.at[p]!;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(duration: const Duration(seconds: 2), content: Text(_urdu ? '${p.urduOn(at)}: ${_clock(at)}' : '${p.shownOn(at)} is at ${hm(context, at)}')));
      return;
    }
    final log = ref.read(prayerLogProvider), set = ref.read(prayerLogProvider.notifier).set;
    if (log.on(d.date, p) == true) {
      log.atMasjid(d.date, p) ? _masjid.add(p) : _masjid.remove(p);
      set(log.mark(d.date, p, null));
    } else {
      HapticFeedback.lightImpact();
      set(log.mark(d.date, p, true).markMasjid(d.date, p, _masjid.contains(p)));
    }
  }

  /// A tap on the name or the time: the iqamah for three seconds.
  void _look(Prayer p) {
    _peeking?.cancel();
    setState(() => _peek = _peek == p ? null : p);
    if (_peek != null) {
      _peeking = Timer(WaterPrayers.peeks, () {
        if (mounted) setState(() => _peek = null);
      });
    }
  }

  /// Held: the line to set this prayer. It marks nothing.
  void _line(Prayer p) {
    _peeking?.cancel();
    _peek = null;
    _open == p ? _close() : _show(p);
  }

  Future<void> _nextCalls(Prayer p) async {
    final to = Calls.values[(callsOf(_s, p).index + 1) % Calls.values.length];
    if (to != Calls.off) {
      final sched = ref.read(reminderSchedulerProvider);
      if (!await sched.hasPermission()) await sched.requestPermission();
    }
    if (!mounted) return;
    ref.read(prayerSettingsProvider.notifier).set(withCalls(_s, p, to));
    _stay();
  }

  void _iqamah(Prayer p, int by) {
    final s = _s;
    ref.read(prayerSettingsProvider.notifier).set(s.copyWith(iqamah: {...s.iqamah, p: (s.iqamahAfter(p) + by).clamp(1, 90)}));
    _stay();
  }

  TextStyle _style(double size, Color color, [FontWeight w = FontWeight.w500]) => _urdu ? urduText(size - 2, color: color, weight: w).copyWith(height: 1.8) : prayerText(size, color, weight: w);
  String _n(int n) => _urdu ? urduDigits(n) : '$n';
  String _clock(DateTime t) {
    if (_urdu) return '${urduDigits(t.hour % 12 == 0 ? 12 : t.hour % 12)}:${urduDigits(t.minute).padLeft(2, '۰')}';
    return MediaQuery.maybeAlwaysUse24HourFormatOf(context) ?? false ? hm(context, t) : '${t.hour % 12 == 0 ? 12 : t.hour % 12}:${t.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(prayerSettingsProvider), log = ref.watch(prayerLogProvider), d = tideDay(s, widget.now), open = _open;
    final still = MediaQuery.disableAnimationsOf(context);
    return TapRegion(
      onTapOutside: (_) {
        if (_open != null) _close();
      },
      child: Listener(
        onPointerDown: (_) {
          _fingers++;
          _leave.stop();
        },
        onPointerUp: (_) => _up(),
        onPointerCancel: (_) => _up(),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.35,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final p in Prayer.values.where((p) => p.isPrayer)) Expanded(child: _glass(p, s, log, d))]),
              AnimatedSize(
                duration: still ? Duration.zero : const Duration(milliseconds: 340),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: open == null
                    ? (_hint
                          ? Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(_urdu ? 'دائرہ دبائیں: نماز پڑھ لی۔ وقت دبائے رکھیں: ترتیبات۔' : 'Tap a circle: prayed. Hold a time: settings.', key: const Key('water-hint'), textAlign: TextAlign.center, style: _style(13, Night.muted, FontWeight.w400)),
                            )
                          : const SizedBox(width: double.infinity))
                    : _box(open, s, log, d),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _up() {
    _fingers = math.max(0, _fingers - 1);
    if (mounted) _stay();
  }

  Widget _glass(Prayer p, PrayerSettings s, PrayerLog log, TideDay d) {
    final now = widget.now, at = d.at[p]!, future = at.isAfter(now), v = log.on(d.date, p), prayed = v == true, t = widget.tide, on = t.prayer == p;
    final current = on && t.tide != Tide.rises, waits = on && t.tide == Tide.waits, missed = v == false || (v == null && !future && !current), low = on && t.tide == Tide.sinks && t.level < .2;
    final peek = _peek == p && !widget.iqamahTimes;
    var iqamah = at.add(Duration(minutes: s.iqamahAfter(p)));
    // in the night the next Fajr is tomorrow's
    if (peek && on && t.tide == Tide.rises && iqamah.isBefore(now)) iqamah = t.to.add(Duration(minutes: s.iqamahAfter(p)));
    final gap = (peek ? iqamah : t.to).difference(now), left = gap.inSeconds + (gap.inMilliseconds % 1000 > 0 ? 1 : 0);
    final counting = peek || (waits && !widget.iqamahTimes && left % 8 > 2), near = counting && left > 0 && left <= 180;
    final name = _urdu ? p.urduOn(at) : p.shownOn(at);
    final over = counting ? (_urdu ? 'اقامت' : 'Iqamah') : name;
    String two(int n) => _urdu ? urduDigits(n).padLeft(2, '۰') : '$n'.padLeft(2, '0');
    final under = counting && left > 0
        ? (left < 3600 ? '−${_n(left ~/ 60)}:${two(left % 60)}' : '−${_n(left ~/ 3600)}:${two(left ~/ 60 % 60)}:${two(left % 60)}')
        : _clock(counting || widget.iqamahTimes ? iqamah : at);
    final tone = near ? Night.dusk : (low ? Night.missed : (on ? Night.gold : Night.text));
    final still = MediaQuery.disableAnimationsOf(context), dim = _open != null && _open != p;
    Widget line(String text, TextStyle style, String phase) {
      final w = FittedBox(key: ValueKey(phase), fit: BoxFit.scaleDown, child: Text(text, maxLines: 1, style: style));
      if (still) return w;
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 420),
        transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, .25), end: Offset.zero).animate(a), child: c)),
        child: w,
      );
    }

    return AnimatedOpacity(
      opacity: dim ? .5 : 1,
      duration: still ? Duration.zero : const Duration(milliseconds: 350),
      child: Column(
        children: [
          Semantics(
            button: true,
            checked: prayed,
            label: '$name${prayed ? (log.atMasjid(d.date, p) ? ', prayed at a masjid' : ', prayed') : (missed ? ', missed' : (future ? ', its time has not come yet' : ', not prayed yet'))}',
            excludeSemantics: true,
            onTap: () => _mark(p, d),
            child: GestureDetector(
              key: Key('home-pray-${p.name}'),
              behavior: HitTestBehavior.opaque,
              onTap: () => _mark(p, d),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: double.infinity),
                child: Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 3),
                  child: Align(
                    heightFactor: 1,
                    child: AnimatedScale(
                      scale: _open == p ? 1.14 : 1,
                      duration: still ? Duration.zero : const Duration(milliseconds: 350),
                      child: WaterGlass(
                        tone: on ? tone : Night.text,
                        lit: on,
                        prayed: prayed,
                        missed: missed,
                        masjid: log.atMasjid(d.date, p),
                        level: prayed ? 1 : (on ? t.level : 0),
                        wait: waits ? t.wait : 0,
                        muted: callsOf(s, p) == Calls.off,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Semantics(
            button: true,
            expanded: _open == p,
            label: '$name at ${hm(context, at)}, iqamah ${hm(context, iqamah)}',
            excludeSemantics: true,
            onTap: () => _line(p),
            child: GestureDetector(
              key: Key('home-time-${p.name}'),
              behavior: HitTestBehavior.opaque,
              onTap: () => _look(p),
              onLongPress: () {
                HapticFeedback.mediumImpact();
                _line(p);
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: double.infinity),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(2, 3, 2, 8),
                  child: Column(
                    children: [
                      line(over, _style(14, tone, on ? FontWeight.w600 : FontWeight.w500), '$counting$name'),
                      line(under, _style(15, on ? tone : (widget.iqamahTimes || peek ? Night.gold : Night.muted)), '$counting${widget.iqamahTimes}'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _box(Prayer p, PrayerSettings s, PrayerLog log, TideDay d) {
    final at = d.at[p]!;
    final iqamah = at.add(Duration(minutes: s.iqamahAfter(p))), count = ref.watch(dhikrCountProvider)['${PrayerLog.dayKey(d.date)}:${p.name}'] ?? 0, calls = callsOf(s, p);
    final (big, small) = dhikrShown(count, _urdu);
    Widget part(String top, String below, {String? key, VoidCallback? onTap, Color? color, String? label}) {
      final c = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FittedBox(fit: BoxFit.scaleDown, child: Text(top, maxLines: 1, style: _style(15.5, color ?? Night.text))),
            if (below.isNotEmpty) FittedBox(fit: BoxFit.scaleDown, child: Text(below, maxLines: 1, style: _style(12.5, Night.muted, FontWeight.w400))),
          ],
        ),
      );
      return Expanded(
        child: Semantics(
          button: onTap != null,
          label: label ?? '$below: $top',
          excludeSemantics: true,
          child: InkWell(key: key == null ? null : Key(key), onTap: onTap, borderRadius: BorderRadius.circular(8), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: c)),
        ),
      );
    }

    void counted() {
      ref.read(dhikrCountProvider.notifier).tap('${PrayerLog.dayKey(d.date)}:${p.name}');
      _stay();
    }

    final before = s.iqamahBefore;
    final (call, kind) = switch (calls) {
      Calls.adhan => _urdu ? ('اذان', 'یاددہانی') : ('Adhan', 'Reminder'),
      Calls.both => _urdu ? ('دونوں', 'اذان، اقامت') : ('Both', 'Adhan, iqamah'),
      Calls.iqamah => _urdu ? ('−${urduDigits(before)} منٹ', 'اقامت') : ('−$before min', 'Iqamah'),
      Calls.off => _urdu ? ('بند', 'یاددہانی') : ('Off', 'Reminder'),
    };
    return Container(
      key: const Key('water-box'),
      margin: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // how long it still stays
          Container(
            height: 1,
            color: Night.line,
            alignment: AlignmentDirectional.centerStart,
            child: AnimatedBuilder(
              animation: _leave,
              builder: (_, _) => FractionallySizedBox(widthFactor: _leave.isAnimating ? 1 - _leave.value : 0, heightFactor: 1, child: ColoredBox(color: Night.gold)),
            ),
          ),
          const SizedBox(height: 8),
          // five places, each under a prayer
          Row(
            children: [
              part('−', '', key: 'water-earlier', label: 'Iqamah one minute earlier', onTap: () => _iqamah(p, -1)),
              part(_clock(iqamah), _urdu ? 'اقامت' : 'Iqamah', key: 'water-iqamah', color: Night.gold),
              part('+', '', key: 'water-later', label: 'Iqamah one minute later', onTap: () => _iqamah(p, 1)),
              part(call, kind, key: 'water-calls', label: 'Reminder: $call. Tap to change', onTap: () => unawaited(_nextCalls(p))),
              part('•••', _urdu ? (_deep ? 'کم' : 'مزید') : (_deep ? 'Less' : 'More'), key: 'water-more', label: _deep ? 'Less' : 'More about ${p.english}', onTap: () => setState(() {
                _deep = !_deep;
                _stay();
              })),
            ],
          ),
          if (_deep) ..._details(p, s, log, d, count, big, small, counted),
        ],
      ),
    );
  }

  List<Widget> _details(Prayer p, PrayerSettings s, PrayerLog log, TideDay d, int count, String big, String small, VoidCallback counted) {
    final at = d.at[p]!, end = d.ends[p]!, future = at.isAfter(widget.now), v = log.on(d.date, p), friday = at.weekday == DateTime.friday && p == Prayer.dhuhr;
    Widget row(String name, Widget value, {Key? key, VoidCallback? onTap}) => InkWell(
      key: key,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Row(children: [Text(name, style: _style(15, Night.text)), const SizedBox(width: 16), Expanded(child: Align(alignment: AlignmentDirectional.centerEnd, child: value))]),
        ),
      ),
    );
    Widget say(String t, [Color? c]) => Text(t, textAlign: TextAlign.end, style: _style(15, c ?? Night.muted, FontWeight.w400));
    final state = future
        ? (_urdu ? 'ابھی وقت نہیں ہوا' : 'Not yet')
        : log.atMasjid(d.date, p)
        ? (_urdu ? 'مسجد میں پڑھ لی' : 'Prayed at a masjid')
        : v == true
        ? (_urdu ? 'پڑھ لی' : 'Prayed')
        : v == null && widget.now.isBefore(end)
        ? (_urdu ? 'ابھی نہیں پڑھی' : 'Not prayed yet')
        : (_urdu ? 'رہ گئی، قضا ${_n(log.owed(p) + (v == null ? 1 : 0))}' : 'Missed, ${log.owed(p) + (v == null ? 1 : 0)} to make up');
    final best = switch (p) {
      Prayer.asr => (_clock(end.subtract(const Duration(minutes: 30))), _urdu ? 'جب تک سورج روشن ہے' : 'while the sun is bright'),
      Prayer.isha => (_clock(extraTimes(s, d.date).midnight), _urdu ? 'آدھی رات' : 'the middle of the night'),
      _ => null,
    };
    final rakat = switch (p) {
      Prayer.fajr => _urdu ? '۲ سنت، پھر ۲ فرض' : '2 sunnah, then 2 fard',
      Prayer.dhuhr when friday => _urdu ? 'خطبہ، پھر ۲ فرض، پھر ۴ سنت' : 'khutbah, 2 fard, then 4 sunnah',
      Prayer.dhuhr => _urdu ? '۴ سنت، ۴ فرض، ۲ سنت' : '4 sunnah, 4 fard, 2 sunnah',
      Prayer.asr => _urdu ? '۴ فرض' : '4 fard',
      Prayer.maghrib => _urdu ? '۳ فرض، پھر ۲ سنت' : '3 fard, then 2 sunnah',
      _ => _urdu ? '۴ فرض، ۲ سنت، پھر وتر' : '4 fard, 2 sunnah, then witr',
    };
    final week = [for (var i = 6; i >= 0; i--) log.on(DateTime(d.date.year, d.date.month, d.date.day - i), p) == true];
    return [
      row(_urdu ? 'آج' : 'Today', say(state)),
      row(_urdu ? 'وقت' : 'Time', say(_urdu ? '${_clock(at)} تا ${_clock(end)}' : '${_clock(at)} to ${_clock(end)}')),
      if (best case (final t, final why)?) row(_urdu ? 'بہتر پہلے' : 'Best before', say('$t, $why')),
      row(_urdu ? 'رکعات' : 'Rak’ahs', say(rakat)),
      row(_urdu ? 'اقامت' : 'Iqamah', say(_urdu ? 'اذان کے ${_n(s.iqamahAfter(p))} منٹ بعد' : '${s.iqamahAfter(p)} min after the adhan')),
      row(_urdu ? 'نماز کے بعد ذکر' : 'Dhikr after prayer', say(count == 0 ? (_urdu ? 'گننے کے لیے دبائیں' : 'Tap to count') : '$small $big', count > 0 ? Night.gold : null), key: const Key('water-dhikr'), onTap: counted),
      row(
        _urdu ? 'پچھلے ۷ دن' : 'Last 7 days',
        Semantics(
          label: '${week.where((x) => x).length} of 7 prayed',
          child: Row(mainAxisSize: MainAxisSize.min, children: [for (final x in week) Container(width: 7, height: 7, margin: const EdgeInsetsDirectional.only(start: 7), decoration: BoxDecoration(shape: BoxShape.circle, color: Night.text.withValues(alpha: x ? .85 : .2)))]),
        ),
      ),
    ];
  }
}

/// One glass: a thin ring with water in it.
class WaterGlass extends StatefulWidget {
  const WaterGlass({super.key, required this.tone, required this.lit, required this.prayed, required this.missed, required this.masjid, required this.level, required this.wait, required this.muted, this.size = 36});
  final Color tone;

  /// It is the one that counts now; its water moves.
  final bool lit;
  final bool prayed, missed, masjid, muted;

  /// 0 to 1; and how much of the wait for the iqamah is left.
  final double level, wait;
  final double size;
  @override
  State<WaterGlass> createState() => _WaterGlassState();
}

class _WaterGlassState extends State<WaterGlass> with TickerProviderStateMixin {
  /// Seconds the water has moved; 15 pictures a second are enough for so small a thing.
  final _t = ValueNotifier<double>(0);
  Timer? _wave;
  late final _fill = AnimationController(vsync: this, duration: const Duration(milliseconds: 1780), value: 1);
  double _from = 0;

  double get _level {
    final x = ((_fill.value * 1780 - (_dropped ? 380 : 0)) / 1400).clamp(0.0, 1.0);
    return ui.lerpDouble(_from, widget.level, Curves.easeOutCubic.transform(x))!;
  }

  bool _dropped = false;

  @override
  void didUpdateWidget(WaterGlass old) {
    super.didUpdateWidget(old);
    if ((old.level - widget.level).abs() > .02 && !MediaQuery.disableAnimationsOf(context)) {
      _from = old.level;
      _dropped = widget.prayed && !old.prayed;
      _fill.forward(from: 0);
    }
    _follow();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  void _follow() {
    final go = widget.lit && !widget.prayed && TickerMode.valuesOf(context).enabled && !MediaQuery.disableAnimationsOf(context);
    if (go == (_wave != null)) return;
    _wave?.cancel();
    _wave = go ? Timer.periodic(const Duration(milliseconds: 66), (_) => _t.value += .066) : null;
  }

  @override
  void dispose() {
    _wave?.cancel();
    _fill.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: widget.size,
    child: RepaintBoundary(child: CustomPaint(painter: _GlassPainter(widget, this))),
  );
}

class _GlassPainter extends CustomPainter {
  _GlassPainter(this.w, this.st) : super(repaint: Listenable.merge([st._t, st._fill]));
  final WaterGlass w;
  final _WaterGlassState st;

  @override
  void paint(Canvas canvas, Size size) {
    // in a field of 24 by 24
    final ink = Night.text, tone = w.prayed && !w.lit ? ink : w.tone, t = st._t.value, level = st._level;
    const c = Offset(12, 12);
    canvas.scale(size.width / 24);
    Paint pen(Color color, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width
      ..color = color;

    final glow = w.missed ? 0.0 : (w.prayed ? .16 : (w.lit ? .29 + .13 * math.sin(t * .75) : 0.0));
    if (glow > 0) canvas.drawCircle(c, 22, Paint()..shader = ui.Gradient.radial(c, 22, [tone.withValues(alpha: .55 * glow), tone.withValues(alpha: .2 * glow), tone.withValues(alpha: 0)], const [0, .45, 1]));

    final ring = w.missed ? pen(Night.missed.withValues(alpha: .6), 1.1) : pen(ink.withValues(alpha: w.muted ? .5 : .28), .9);
    if (w.muted && !w.prayed) {
      for (var i = 0; i < 14; i++) {
        canvas.drawArc(Rect.fromCircle(center: c, radius: 10.2), i * math.pi / 7, math.pi / 20, false, ring);
      }
    } else {
      canvas.drawCircle(c, 10.2, ring);
    }
    if (w.wait > 0) canvas.drawArc(Rect.fromCircle(center: c, radius: 10.2), -math.pi / 2, 2 * math.pi * w.wait, false, pen(tone, 1.3));

    if (w.lit && !w.missed || w.prayed || level > .01) {
      canvas.save();
      canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: 8.4)));
      final top = 20.8 - 16.6 * level - (w.prayed ? 2.4 * st._fill.value : 0), seen = w.prayed ? .82 : 1.0;
      Path wave(double y, double tall, double by) {
        final p = Path()..moveTo(-1, 25);
        for (var x = -1.0; x <= 25; x += .75) {
          p.lineTo(x, y + math.sin((x + by) * math.pi / 6) * tall);
        }
        return p..lineTo(25, 25)..close();
      }

      canvas.drawPath(wave(top - .5, .75, -t * 12 / 9), Paint()..color = tone.withValues(alpha: .36 * seen));
      canvas.drawPath(wave(top, .6, t * 12 / (w.wait > 0 ? 2.6 : 6)), Paint()..shader = ui.Gradient.linear(Offset(0, top), Offset(0, top + 17), [tone.withValues(alpha: seen), tone.withValues(alpha: .5 * seen)]));
      final drop = st._fill.value * 1780 / 550;
      if (st._dropped && drop < 1) canvas.drawCircle(Offset(12, 12 * drop * drop), 1.5, Paint()..color = tone);
      canvas.restore();
    }
    // light on the glass
    canvas.drawArc(Rect.fromCircle(center: c, radius: 6.3), math.pi * 1.13, math.pi * .22, false, pen((w.prayed ? AppInk.onTone(tone) : ink).withValues(alpha: w.lit || w.prayed ? .55 : .3), .9));
    if (w.masjid) canvas.drawCircle(c, 12.4, pen(Night.gold, 1));
  }

  @override
  bool shouldRepaint(_GlassPainter old) => true;
}

/// Ink on a filled glass.
abstract final class AppInk {
  static Color onTone(Color tone) => tone.computeLuminance() > .4 ? const Color(0xFF1C1B19) : const Color(0xFFFFFFFF);
}
