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
    final muted = urdu ? urduText(14, color: QuranColors.creamMuted).copyWith(height: 2) : prayerText(15, QuranColors.creamMuted);
    final title = urdu ? urduText(16, color: QuranColors.cream, weight: FontWeight.w700).copyWith(height: 2) : prayerText(17, QuranColors.cream, weight: FontWeight.w600);

    final n = s.hasLocation ? prayerNow(s, now) : null, cur = n?.current;
    final Widget head;
    if (n == null) {
      head = Text(urdu ? 'نماز کے اوقات: مقام منتخب کریں' : 'Set your place to see prayer times', key: const Key('prayer-strip-setup'), style: title);
    } else {
      final then = '${n.next.shownOn(n.nextAt)} at ${hm(context, n.nextAt)}';
      head = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            urdu ? (cur == null ? '${n.next.urdu} میں باقی' : '${_urdu(cur, now)} کا وقت باقی') : (cur == null ? 'Until ${n.next.shownOn(n.nextAt)}' : '${cur.shownOn(now)} ends in'),
            key: const Key('prayer-strip-now'),
            style: title,
          ),
          Countdown(
            until: n.nextAt,
            now: widget.now,
            onDone: () => setState(() {}),
            builder: (_, left) => urdu
                ? FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(clockLeft(left, urdu: true), key: const Key('prayer-strip-left'), semanticsLabel: leftText(left, true), textDirection: TextDirection.ltr, style: urduText(28, color: QuranColors.cream, weight: FontWeight.w700).copyWith(height: 1.7)),
                  )
                : BigClock(key: const Key('prayer-strip-left'), left: left, size: 34),
          ),
          Text(urdu ? '${_urdu(n.next, n.nextAt)} ${urduClock(n.nextAt)}' : then, key: const Key('prayer-strip-next'), style: muted),
        ],
      );
    }
    // the sun's way, where there is room for it
    final roomy = MediaQuery.textScalerOf(context).scale(10) <= 13;
    return Directionality(
      textDirection: urdu ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [QuranColors.velvet, QuranColors.velvetDeep]),
        ),
        padding: const EdgeInsets.fromLTRB(20, Space.s16, 20, Space.s12),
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
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      Expanded(flex: 3, child: head),
                      if (n == null || !roomy)
                        Icon(Icons.chevron_right, color: QuranColors.creamMuted)
                      else ...[
                        const SizedBox(width: Space.s8),
                        // with Urdu the day runs from right to left, like the five below it
                        Expanded(flex: 2, child: Transform.flip(flipX: urdu, child: DayArc(day: prayerDay(s, now), now: now, mark: cur ?? n.next, mini: true))),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            if (s.hasLocation) ...[
              const SizedBox(height: Space.s12),
              Divider(height: 1, color: QuranColors.creamMuted.withValues(alpha: .22)),
              const SizedBox(height: Space.s8),
              _PrayerTicks(day: prayerDay(s, now), now: now, urdu: urdu, lit: () {
              final n = prayerNow(s, now);
              return n.current ?? n.next;
            }()),
            ],
          ],
        ),
      ),
    );
  }
}

String _urdu(Prayer p, DateTime at) => p == Prayer.dhuhr && at.weekday == DateTime.friday ? 'جمعہ' : p.urdu;

/// Today's five prayers on one line: a circle to tick, the name and the time. A tap marks it prayed, another tap takes
/// that back; "missed" is marked on the prayer page. Names shrink rather than being cut.
class _PrayerTicks extends ConsumerWidget {
  const _PrayerTicks({required this.day, required this.now, required this.urdu, required this.lit});
  final PrayerDay day;
  final DateTime now;
  final bool urdu;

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
    final color = next ? QuranColors.goldLight : QuranColors.cream;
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
          decoration: BoxDecoration(color: next ? QuranColors.cream.withValues(alpha: .1) : null, borderRadius: BorderRadius.circular(12)),
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              PrayerMark(value: v, begun: begun, next: next, onDeep: true),
              const SizedBox(height: 6),
              fit(Text(name, maxLines: 1, style: style)),
              fit(Text(clock, maxLines: 1, style: style.copyWith(color: next ? QuranColors.goldLight : QuranColors.creamMuted))),
            ],
          ),
        ),
      ),
    );
  }
}

/// The circle that says prayed (filled, ticked), missed (crossed) or not marked.
class PrayerMark extends StatelessWidget {
  const PrayerMark({super.key, required this.value, required this.begun, this.next = false, this.onDeep = false});
  final bool? value;
  final bool begun, next, onDeep;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final on = onDeep ? QuranColors.gold : c.accent, off = onDeep ? QuranColors.creamMuted : c.textMuted;
    final fill = value == true ? on : (value == false ? (onDeep ? QuranColors.creamMuted : c.danger) : (onDeep ? QuranColors.velvetDeep : c.surface));
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fill,
        border: Border.all(color: value != null ? fill : (next ? on : off.withValues(alpha: begun ? .9 : .4)), width: next ? 2.4 : 1.6),
      ),
      child: value == null ? null : Icon(value! ? Icons.check : Icons.close, size: 18, color: onDeep ? QuranColors.velvetDeep : c.onAccent),
    );
  }
}
