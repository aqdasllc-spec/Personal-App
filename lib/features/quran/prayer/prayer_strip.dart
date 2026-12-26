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
      if (!mounted) return;
      ref.read(prayerSettingsProvider.notifier).resync();
      ref.read(dailyAyahNotifyProvider.notifier).resync();
      ref.read(islamicRemindersProvider.notifier).resync();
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
              const Icon(Icons.chevron_right, color: Night.muted),
            ],
          )
        : PrayerFace(settings: s, now: now, clock: widget.now, urdu: urdu, name: 'prayer-strip', onDone: () => setState(() {}));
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
                const SizedBox(height: Space.s8),
                _PrayerTicks(day: prayerDay(s, now), now: now, urdu: urdu, lit: cur ?? n.next, current: cur, until: n.nextAt),
                const SizedBox(height: Space.s8),
                _Occasions(now: now, urdu: urdu),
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
  const PrayerFace({super.key, required this.settings, required this.now, this.clock, this.urdu = false, required this.name, this.onDone});
  final PrayerSettings settings;
  final DateTime now;
  final DateTime Function()? clock;
  final bool urdu;

  /// Keys: "[name]-now", "[name]-next".
  final String name;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = settings, n = prayerNow(s, now), cur = n.current, bearing = qiblaBearing(s.lat!, s.lng!);
    final masjid = ref.watch(masjidQuietProvider);
    TextStyle style(double size, Color color, [FontWeight weight = FontWeight.w500]) => urdu ? urduText(size - 2, color: color, weight: weight).copyWith(height: 1.9) : prayerText(size, color, weight: weight);
    final next = urdu ? '${_urdu(n.next, n.nextAt)} ${urduClock(n.nextAt)}' : '${n.next.shownOn(n.nextAt)} at ${hm(context, n.nextAt)}';
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          urdu ? (cur == null ? '${n.next.urdu} میں باقی' : '${_urdu(cur, now)} کا وقت باقی') : (cur == null ? 'Until ${n.next.shownOn(n.nextAt)}' : '${cur.shownOn(now)} ends in'),
          key: Key('$name-now'),
          style: style(19, Night.soft, FontWeight.w600),
        ),
        Countdown(
          until: n.nextAt,
          now: clock,
          onDone: onDone,
          builder: (_, left) => urdu
              ? FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(clockLeft(left, urdu: true), key: Key('$name-left'), semanticsLabel: leftText(left, true), textDirection: TextDirection.ltr, style: urduText(34, color: Night.text, weight: FontWeight.w700).copyWith(height: 1.6)),
                )
              : BigClock(key: Key('$name-left'), left: left, size: 50),
        ),
        const SizedBox(height: 2),
        Text(cur == null || urdu ? next : 'Next: $next', key: Key('$name-next'), style: style(16, Night.gold)),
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
    final qibla = Semantics(
      button: true,
      label: 'Qibla ${bearing.round()} degrees',
      excludeSemantics: true,
      child: InkWell(
        key: Key('$name-qibla'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => context.push(Routes.qibla),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              QiblaNeedle(bearing: bearing),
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
    final arc = DayArc(day: prayerDay(s, now), now: now, mark: cur ?? n.next, urdu: urdu);
    // big letters: the compass goes under the words
    final big = MediaQuery.textScalerOf(context).scale(10) > 13;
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

/// "In safar" and "In meeting": while either is lit, only short alerts come.
class _Occasions extends ConsumerWidget {
  const _Occasions({required this.now, required this.urdu});
  final DateTime now;
  final bool urdu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = ref.watch(occasionProvider), set = ref.read(occasionProvider.notifier), meeting = o.meeting(now);
    Widget pill(String key, IconData icon, String label, bool on, VoidCallback tap, {String? said}) {
      final color = on ? Night.bottom : Night.soft;
      return Expanded(
        child: Semantics(
          button: true,
          toggled: on,
          label: said ?? label,
          excludeSemantics: true,
          onTap: tap,
          child: InkWell(
            key: Key(key),
            onTap: tap,
            borderRadius: BorderRadius.circular(24),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Container(
                height: 38,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: Space.s12),
                decoration: BoxDecoration(
                  color: on ? Night.gold : null,
                  borderRadius: BorderRadius.circular(19),
                  border: Border.all(color: on ? Night.gold : Night.line),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 17, color: color),
                      const SizedBox(width: 6),
                      Text(label, style: urdu ? urduText(13, color: color, weight: FontWeight.w700).copyWith(height: 1.7) : prayerText(14, color, weight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final until = meeting ? (urdu ? '${urduClock(o.meetingUntil!)} تک' : 'Until ${hm(context, o.meetingUntil!)}') : (urdu ? 'میٹنگ میں' : 'In meeting');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.35,
          child: Row(
            children: [
              pill('home-safar', Icons.luggage_outlined, urdu ? 'سفر میں' : 'In safar', o.safar, () => unawaited(set.safar(!o.safar))),
              const SizedBox(width: Space.s8),
              pill('home-meeting', Icons.groups_outlined, until, meeting, () => unawaited(set.meeting(!meeting)), said: '${urdu ? 'میٹنگ میں' : 'In meeting'}${meeting ? ', $until' : ''}'),
            ],
          ),
        ),
        if (o.on(now))
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 4),
            child: Text(
              urdu ? 'صرف اذان پر اور اگلی نماز سے ۳۰ منٹ پہلے مختصر آواز' : 'Only a short sound at the adhan and 30 min before the next',
              key: const Key('home-occasion'),
              textAlign: TextAlign.center,
              style: urdu ? urduText(12, color: Night.muted).copyWith(height: 1.9) : prayerText(13, Night.muted),
            ),
          ),
      ],
    );
  }
}

String _urdu(Prayer p, DateTime at) => p == Prayer.dhuhr && at.weekday == DateTime.friday ? 'جمعہ' : p.urdu;

/// Today's five prayers on one line: a circle to tick, the name and the time. A tap marks it prayed, another tap takes
/// that back; "missed" is marked on the prayer page. Names shrink rather than being cut.
class _PrayerTicks extends ConsumerWidget {
  const _PrayerTicks({required this.day, required this.now, required this.urdu, required this.lit, required this.current, required this.until});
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
    final v = log.on(now, p), at = day.times[p]!, begun = !at.isAfter(now);
    final name = urdu ? _urdu(p, now) : p.shownOn(now);
    final h = at.hour % 12 == 0 ? 12 : at.hour % 12;
    final clock = urdu
        ? '${urduDigits(h)}:${urduDigits(at.minute).padLeft(2, '۰')}'
        : (MediaQuery.maybeAlwaysUse24HourFormatOf(context) ?? false ? hm(context, at) : '$h:${at.minute.toString().padLeft(2, '0')}');
    void toggle() => ref.read(prayerLogProvider.notifier).set(log.mark(now, p, v == true ? null : true));
    final color = next ? Night.goldLight : Night.text;
    final style = urdu
        ? urduText(12, color: color, weight: next ? FontWeight.w700 : null).copyWith(height: 1.8)
        : prayerText(14, color, weight: next ? FontWeight.w700 : FontWeight.w500);
    Widget fit(Text t) => Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: FittedBox(fit: BoxFit.scaleDown, child: t));
    return Semantics(
      button: true,
      enabled: begun,
      checked: v == true,
      label: '$name, ${hm(context, at)}${v == false ? ', missed' : (begun ? '' : ', its time has not come yet')}',
      excludeSemantics: true,
      onTap: begun ? toggle : null,
      child: InkWell(
        key: Key('home-pray-${p.name}'),
        borderRadius: BorderRadius.circular(12),
        onTap: begun ? toggle : null,
        child: Container(
          decoration: next ? Night.lit(14) : null,
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            children: [
              // a line from one prayer to the next, as far as the box around this one
              Row(
                children: [
                  Expanded(child: Container(height: 1.4, color: next || p == Prayer.fajr ? null : Night.line)),
                  PrayerDot(prayer: p, value: v, lit: next, spent: p == current ? spentOf(at, until, now) : null, size: 38),
                  Expanded(child: Container(height: 1.4, color: next || p == Prayer.isha ? null : Night.line)),
                ],
              ),
              const SizedBox(height: 6),
              fit(Text(name, maxLines: 1, style: style)),
              fit(Text(clock, maxLines: 1, style: style.copyWith(color: next ? Night.goldLight : Night.muted, fontWeight: next ? FontWeight.w600 : FontWeight.w500))),
              if (next)
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                  decoration: BoxDecoration(color: Night.gold.withValues(alpha: .2), borderRadius: BorderRadius.circular(9)),
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(urdu ? (current == null ? 'اگلی' : 'ابھی') : (current == null ? 'Next' : 'Now'), style: urdu ? urduText(10, color: Night.goldLight).copyWith(height: 1.6) : prayerText(11.5, Night.goldLight))),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
