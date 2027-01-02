import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../design_system/tokens.dart';
import '../application/quran_providers.dart';
import '../presentation/quran_style.dart';
import 'countdown.dart';
import 'day_arc.dart';
import 'masjid_quiet.dart';
import 'night.dart';
import 'occasion.dart';
import 'prayer.dart';
import 'prayer_providers.dart';
import 'prayer_ui.dart';
import 'qibla_page.dart';
import 'ramadan_page.dart';

/// Home's prayer card: how long the prayer lasts (or until the next), the sun on its way, and today's five to tick.
class PrayerStrip extends ConsumerStatefulWidget {
  const PrayerStrip({super.key, required this.urdu, this.now});
  final bool urdu;
  final DateTime Function()? now;
  @override
  ConsumerState<PrayerStrip> createState() => _PrayerStripState();
}

class _PrayerStripState extends ConsumerState<PrayerStrip> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    // keep the reminders rolling forward whenever Home is shown
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) keepReminders(ref);
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(prayerSettingsProvider);
    final urdu = widget.urdu;
    final now = (widget.now ?? DateTime.now)();
    final n = s.hasLocation ? prayerNow(s, now) : null, cur = n?.current;
    final Widget face = n == null
        ? Row(
            children: [
              Expanded(child: Text(urdu ? 'نماز کے اوقات: مقام منتخب کریں' : 'Set your place to see prayer times', key: const Key('prayer-strip-setup'), style: urdu ? urduText(16, color: Night.text, weight: FontWeight.w700).copyWith(height: 2) : prayerText(17, Night.text, weight: FontWeight.w600))),
              Icon(Icons.chevron_right, color: Night.muted),
            ],
          )
        : PrayerFace(settings: s, now: now, clock: widget.now, urdu: urdu, name: 'prayer-strip', small: true, onDone: () => setState(() {}));
    return Directionality(
      textDirection: urdu ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        decoration: Night.box,
        padding: const EdgeInsets.fromLTRB(Space.s16, Space.s16, Space.s16, Space.s12),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                button: true,
                label: urdu ? 'نماز کے اوقات' : 'Prayer times',
                child: InkWell(
                  key: const Key('prayer-strip'),
                  onTap: () => context.push(Routes.prayer),
                  borderRadius: BorderRadius.circular(12),
                  child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: face),
                ),
              ),
              if (n != null) ...[
                const SizedBox(height: Space.s4),
                PrayerTicks(day: prayerDay(s, now), now: now, urdu: urdu, lit: cur ?? n.next, current: cur, until: n.nextAt),
                RamadanLine(now: now, clock: widget.now, urdu: urdu),
                OccasionLine(now: now, urdu: urdu),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// How long the prayer lasts (or until the next), the way to the Qibla, the sun on its way, and the masjid the phone is
/// quiet at. The same on Home and on the prayer page.
class PrayerFace extends ConsumerWidget {
  const PrayerFace({super.key, required this.settings, required this.now, this.clock, this.urdu = false, required this.name, this.small = false, this.onDone});
  final PrayerSettings settings;

  /// For Home: smaller letters, a low curve without words, and the button for a journey or a meeting.
  final bool small;
  final DateTime now;
  final DateTime Function()? clock;
  final bool urdu;

  /// Keys: "[name]-now", "[name]-next".
  final String name;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = settings, n = prayerNow(s, now), cur = n.current;
    final masjid = ref.watch(masjidQuietProvider);
    TextStyle style(double size, Color color, [FontWeight weight = FontWeight.w500]) => urdu ? urduText(size - 2, color: color, weight: weight).copyWith(height: 1.9) : prayerText(size, color, weight: weight);
    final next = urdu ? '${_urdu(n.next, n.nextAt)} ${urduClock(n.nextAt)}' : '${n.next.shownOn(n.nextAt)} at ${hm(context, n.nextAt)}';
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          urdu ? (cur == null ? '${n.next.urdu} میں باقی' : '${_urdu(cur, now)} کا وقت باقی') : (cur == null ? 'Until ${n.next.shownOn(n.nextAt)}' : '${cur.shownOn(now)} ends in'),
          key: Key('$name-now'),
          style: style(small ? 15 : 19, small ? Night.muted : Night.soft, FontWeight.w600),
        ),
        Countdown(
          until: n.nextAt,
          now: clock,
          onDone: onDone,
          builder: (_, left) => urdu
              ? FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(clockLeft(left, urdu: true), key: Key('$name-left'), semanticsLabel: leftText(left, true), textDirection: TextDirection.ltr, style: urduText(small ? 26 : 34, color: Night.text, weight: FontWeight.w700).copyWith(height: 1.6)),
                )
              : BigClock(key: Key('$name-left'), left: left, size: small ? 38 : 50),
        ),
        const SizedBox(height: 2),
        Text(cur == null || urdu || small ? next : 'Next: $next', key: Key('$name-next'), style: style(small ? 14 : 16, Night.gold)),
        if (masjid.enabled && masjid.quietAt != null)
          Padding(
            padding: const EdgeInsets.only(top: Space.s8),
            child: Row(
              key: Key('$name-masjid'),
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(masjid.silent ? Icons.notifications_off_outlined : Icons.vibration, size: 18, color: Night.goldLight),
                const SizedBox(width: 6),
                Flexible(child: Text('${masjid.quietAt} · ${urdu ? (masjid.silent ? 'خاموش' : 'وائبریٹ') : (masjid.silent ? 'silent' : 'on vibrate')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: style(14, Night.goldLight))),
              ],
            ),
          ),
      ],
    );
    final qibla = QiblaButton(key: Key('$name-qibla'), lat: s.lat!, lng: s.lng!, urdu: urdu);
    final arc = DayArc(day: prayerDay(s, now), now: now, mark: cur ?? n.next, urdu: urdu, words: !small, height: small ? 58 : 176);
    // big letters: the compass goes under the words
    final big = MediaQuery.textScalerOf(context).scale(10) > 13;
    if (small) {
      final bell = OccasionButton(now: now, urdu: urdu);
      return LayoutBuilder(
        builder: (_, box) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (big || box.maxWidth < 300) ...[
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: words), bell]),
              Align(alignment: AlignmentDirectional.centerStart, child: qibla),
            ] else
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: words), bell, qibla]),
            const SizedBox(height: Space.s8),
            arc,
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (_, box) => box.maxWidth >= 560
          ? Row(
              children: [
                Expanded(flex: 4, child: words),
                const SizedBox(width: Space.s16),
                Expanded(flex: 5, child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [qibla, arc])),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (big) ...[words, qibla] else Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: words), const SizedBox(width: Space.s8), qibla]),
                const SizedBox(height: Space.s8),
                arc,
              ],
            ),
    );
  }
}

/// The Qibla: a small compass that turns with the phone. Gold all round when the top of the phone points to the Kaaba. A
/// tap opens the large one. The sensors run only while it is on the screen.
class QiblaButton extends ConsumerStatefulWidget {
  const QiblaButton({super.key, required this.lat, required this.lng, this.urdu = false});
  final double lat, lng;
  final bool urdu;
  @override
  ConsumerState<QiblaButton> createState() => _QiblaButtonState();
}

class _QiblaButtonState extends ConsumerState<QiblaButton> {
  /// Where the top of the phone points, from true north; null while there is no compass.
  final _heading = ValueNotifier<double?>(null);
  StreamSubscription<Heading>? _sub;
  late final AppLifecycleListener _life;
  bool _shown = true, _awake = true, _broken = false;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onShow: () {
        _awake = true;
        _run();
      },
      onHide: () {
        _awake = false;
        _run();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = TickerMode.valuesOf(context).enabled; // off on another tab and under another page
    _run();
  }

  void _run() {
    if (!_shown || !_awake || _broken) {
      unawaited(_sub?.cancel());
      _sub = null;
      return;
    }
    _sub ??= ref.read(headingStreamProvider)?.listen((h) {
      final to = (h.degrees + (ref.read(declinationProvider((widget.lat, widget.lng))).value ?? 0) + 360) % 360, was = _heading.value;
      // smooth, going the short way round
      _heading.value = was == null ? to : (was + (((to - was + 540) % 360) - 180) * .25 + 360) % 360;
    }, onError: (Object _) {
      _broken = true; // no compass in this phone: north stays up
      _heading.value = null;
      _run();
    });
  }

  @override
  void dispose() {
    _life.dispose();
    unawaited(_sub?.cancel());
    _heading.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(declinationProvider((widget.lat, widget.lng)));
    final bearing = qiblaBearing(widget.lat, widget.lng), urdu = widget.urdu;
    TextStyle style(double size, Color color, [FontWeight weight = FontWeight.w500]) => urdu ? urduText(size - 2, color: color, weight: weight).copyWith(height: 1.9) : prayerText(size, color, weight: weight);
    return Semantics(
      button: true,
      label: 'Qibla ${bearing.round()} degrees',
      excludeSemantics: true,
      onTap: () => context.push(Routes.qibla),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () => context.push(Routes.qibla),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              RepaintBoundary(child: QiblaNeedle(bearing: bearing, heading: _heading)),
              const SizedBox(width: Space.s8),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(urdu ? 'قبلہ' : 'Qibla', style: style(13, Night.muted)),
                  Text(urdu ? '${urduDigits(bearing.round())}°' : '${bearing.round()}° ${windOf(bearing)}', style: style(14, Night.text, FontWeight.w600)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the choice of "In safar" and "In meeting": while either is on, only short alerts come.
class OccasionButton extends ConsumerWidget {
  const OccasionButton({super.key, required this.now, required this.urdu});
  final DateTime now;
  final bool urdu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = ref.watch(occasionProvider), set = ref.read(occasionProvider.notifier), meeting = o.meeting(now), on = o.on(now);
    PopupMenuItem<VoidCallback> item(String key, IconData icon, String title, String about, bool on, VoidCallback tap) => PopupMenuItem(
      key: Key(key),
      value: tap,
      child: Row(
        children: [
          Icon(icon, color: on ? Night.gold : Night.soft),
          const SizedBox(width: Space.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [Text(title, style: urdu ? urduText(15, color: Night.text, weight: FontWeight.w700).copyWith(height: 1.9) : prayerText(16, Night.text, weight: FontWeight.w600)), Text(about, style: urdu ? urduText(11, color: Night.muted).copyWith(height: 1.9) : prayerText(13, Night.muted))],
            ),
          ),
          if (on) Icon(Icons.check, color: Night.gold),
        ],
      ),
    );
    return PopupMenuButton<VoidCallback>(
      key: const Key('home-occasions'),
      tooltip: 'In safar or in a meeting',
      icon: Icon(o.safar ? Icons.luggage_outlined : (meeting ? Icons.groups_outlined : Icons.notifications_paused_outlined), size: 23, color: on ? Night.gold : Night.muted),
      color: Night.colors.surface2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: Night.line)),
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(minWidth: 260, maxWidth: 320),
      onSelected: (tap) => tap(),
      itemBuilder: (_) => [
        item('home-safar', Icons.luggage_outlined, urdu ? 'سفر میں' : 'In safar', urdu ? 'واپسی تک صرف مختصر آواز' : 'Only short alerts, until you are back', o.safar, () => unawaited(set.safar(!o.safar))),
        item('home-meeting', Icons.groups_outlined, urdu ? 'میٹنگ میں' : 'In meeting', urdu ? 'دو گھنٹے صرف مختصر آواز' : 'Only short alerts, for 2 hours', meeting, () => unawaited(set.meeting(!meeting))),
      ],
    );
  }
}

/// While "In safar" or "In meeting" is on: which, and a tap to end it. Otherwise nothing.
class OccasionLine extends ConsumerWidget {
  const OccasionLine({super.key, required this.now, required this.urdu});
  final DateTime now;
  final bool urdu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = ref.watch(occasionProvider), set = ref.read(occasionProvider.notifier), meeting = o.meeting(now);
    if (!o.on(now)) return const SizedBox.shrink();
    final what = [
      if (o.safar) urdu ? 'سفر میں' : 'In safar',
      if (meeting) urdu ? 'میٹنگ میں، ${urduClock(o.meetingUntil!)} تک' : 'In meeting until ${hm(context, o.meetingUntil!)}',
    ].join(' · ');
    return Row(
      key: const Key('home-occasion'),
      children: [
        Icon(o.safar ? Icons.luggage_outlined : Icons.groups_outlined, size: 18, color: Night.gold),
        const SizedBox(width: Space.s8),
        Expanded(child: Text(what, style: urdu ? urduText(12, color: Night.goldLight).copyWith(height: 1.9) : prayerText(14, Night.goldLight))),
        TextButton(
          key: const Key('home-occasion-end'),
          style: TextButton.styleFrom(foregroundColor: Night.gold, minimumSize: const Size(48, 48)),
          onPressed: () {
            if (meeting) unawaited(set.meeting(false));
            if (o.safar) unawaited(set.safar(false));
          },
          child: Text(urdu ? 'ختم' : 'End', style: urdu ? urduText(12, color: Night.gold, weight: FontWeight.w700).copyWith(height: 1.9) : prayerText(14, Night.gold, weight: FontWeight.w600)),
        ),
      ],
    );
  }
}

String _urdu(Prayer p, DateTime at) => p.urduOn(at);

extension PrayerInUrdu on Prayer {
  /// On a Friday Dhuhr is the Jumu'ah.
  String urduOn(DateTime at) => this == Prayer.dhuhr && at.weekday == DateTime.friday ? 'جمعہ' : urdu;
}

/// Rolls the reminders forward; done whenever Home is shown.
void keepReminders(WidgetRef ref) {
  ref.read(prayerSettingsProvider.notifier).resync();
  ref.read(dailyAyahNotifyProvider.notifier).resync();
  ref.read(islamicRemindersProvider.notifier).resync();
}

/// Today's five prayers on one line: a circle to tick, the name and the time. A tap marks it prayed, another tap takes
/// that back; "missed" is marked on the prayer page. Names shrink rather than being cut.
class PrayerTicks extends ConsumerWidget {
  const PrayerTicks({super.key, required this.day, required this.now, required this.urdu, required this.lit, required this.current, required this.until});
  final PrayerDay day;
  final DateTime now, until;
  final bool urdu;

  /// The prayer whose time it is, if any.
  final Prayer? current;

  /// The prayer whose time it is, or else the next.
  final Prayer lit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final log = ref.watch(prayerLogProvider);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.35,
      child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [for (final p in Prayer.values.where((p) => p.isPrayer)) Expanded(child: _tick(context, ref, log, p, p == lit))],
          ),
    );
  }

  Widget _tick(BuildContext context, WidgetRef ref, PrayerLog log, Prayer p, bool next) {
    final v = log.on(now, p), at = day.times[p]!, begun = !at.isAfter(now), over = isOver(day, p, now);
    final name = urdu ? _urdu(p, now) : p.shownOn(now);
    final h = at.hour % 12 == 0 ? 12 : at.hour % 12;
    final clock = urdu
        ? '${urduDigits(h)}:${urduDigits(at.minute).padLeft(2, '۰')}'
        : (MediaQuery.maybeAlwaysUse24HourFormatOf(context) ?? false ? hm(context, at) : '$h:${at.minute.toString().padLeft(2, '0')}');
    void toggle() => ref.read(prayerLogProvider.notifier).set(log.mark(now, p, v == true ? null : true));
    final color = next ? Night.goldLight : Night.text;
    final style = urdu
        ? urduText(12, color: color, weight: next ? FontWeight.w700 : null).copyWith(height: 1.8)
        : prayerText(13, color, weight: next ? FontWeight.w700 : FontWeight.w500);
    Widget fit(Text t) => Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: FittedBox(fit: BoxFit.scaleDown, child: t));
    return Semantics(
      button: true,
      enabled: begun,
      checked: v == true,
      label: '$name, ${hm(context, at)}${v == false ? ', missed' : (over ? ', its time is over' : begun ? '' : ', its time has not come yet')}',
      excludeSemantics: true,
      onTap: begun ? toggle : null,
      child: InkWell(
        key: Key('home-pray-${p.name}'),
        borderRadius: BorderRadius.circular(12),
        onTap: begun ? toggle : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              // a line from one prayer to the next
              Row(
                children: [
                  Expanded(child: Container(height: 1.4, color: p == Prayer.fajr ? null : Night.line)),
                  PrayerDot(prayer: p, value: v, lit: next, over: over, spent: p == current ? spentOf(at, until, now) : null, size: 32),
                  Expanded(child: Container(height: 1.4, color: p == Prayer.isha ? null : Night.line)),
                ],
              ),
              const SizedBox(height: 4),
              fit(Text(name, maxLines: 1, style: style)),
              fit(Text(clock, maxLines: 1, style: style.copyWith(color: next ? Night.goldLight : Night.muted, fontWeight: next ? FontWeight.w600 : FontWeight.w500))),
            ],
          ),
        ),
      ),
    );
  }
}
