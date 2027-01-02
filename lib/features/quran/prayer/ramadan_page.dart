import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/tokens.dart';
import '../../planner/application/planner_controller.dart' show reminderSchedulerProvider;
import '../presentation/quran_style.dart';
import 'countdown.dart';
import 'fasts.dart';
import 'islamic.dart';
import 'night.dart';
import 'prayer.dart';
import 'prayer_providers.dart';
import 'prayer_ui.dart';
import 'ramadan_timetable.dart';

/// Ramadan: how long until iftar or the end of sehri, the fasts of the month, and those to make up.
class RamadanPage extends ConsumerStatefulWidget {
  const RamadanPage({super.key, this.now});
  final DateTime Function()? now;
  @override
  ConsumerState<RamadanPage> createState() => _RamadanPageState();
}

class _RamadanPageState extends ConsumerState<RamadanPage> {
  void _change(FastLog Function(FastLog) f) => ref.read(fastLogProvider.notifier).change(f);

  void _madeUp() {
    final before = ref.read(fastLogProvider);
    _change((l) => l.makeUp());
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: const Text('One fast made up.'), action: SnackBarAction(label: 'Undo', onPressed: () => _change((_) => before))));
  }

  Future<void> _sehri(bool on) async {
    if (on) {
      final sched = ref.read(reminderSchedulerProvider);
      if (!await sched.hasPermission()) await sched.requestPermission();
    }
    if (mounted) ref.read(prayerSettingsProvider.notifier).set(ref.read(prayerSettingsProvider).copyWith(sehri: on));
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(prayerSettingsProvider), log = ref.watch(fastLogProvider);
    final now = (widget.now ?? DateTime.now)(), today = DateTime(now.year, now.month, now.day);
    final t = Theme.of(context).textTheme, c = context.colors;
    final r = ramadanNow(s, now), days = ramadanDays(now, s.hijri);
    // the month of the fasts: this Ramadan, or in the month after it the one that just ended; none long before the next
    final h = hijriDate(now, s.hijri);
    final month = h.month == 10 ? ramadanDays(DateTime(now.year, now.month, now.day - h.day), s.hijri) : (h.month == 9 ? days : const <DateTime>[]);
    final fasted = month.where((d) => log.on(d) == true).length;
    final small = t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted);
    return PrayerScaffold(
      title: 'Ramadan',
      listKey: const Key('ramadan-page'),
      children: [
        Container(
          decoration: Night.box,
          padding: const EdgeInsets.all(20),
          child: r == null ? _wait(context, days, today, sure: s.ramadanLength?.year == hijriDate(days.first, s.hijri).year) : _clock(context, r),
        ),
        const SizedBox(height: Space.s16),
        Group(
          title: 'My fasts',
          children: [
            if (month.isNotEmpty) Padding(
              padding: const EdgeInsets.all(Space.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('$fasted of ${month.length} fasted', key: const Key('fasts-count'), style: t.titleMedium),
                  const SizedBox(height: Space.s4),
                  Text('Tap a day: once for fasted, twice for not fasted, again to clear it.', style: small),
                  const SizedBox(height: Space.s12),
                  _Days(days: month, today: today, log: log, onTap: (d) => _change((l) => l.mark(d, switch (l.on(d)) { null => true, true => false, false => null }))),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.s16, Space.s8, Space.s8, Space.s8),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(log.owed == 0 ? 'No fasts to make up' : '${log.owed} to make up', key: const Key('fasts-owed'), style: t.titleSmall?.copyWith(fontSize: 15)),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      IconButton(key: const Key('fasts-add'), tooltip: 'Add one from before', onPressed: () => _change((l) => l.addPast()), icon: const Icon(Icons.add_circle_outline)),
                      FilledButton.tonal(key: const Key('fasts-made'), onPressed: log.owed == 0 ? null : _madeUp, child: const Text('Made one up')),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        if (s.hasLocation)
          Group(
            children: [
              LinkRow(
                key: const Key('ramadan-table'),
                icon: Icons.table_rows_outlined,
                title: 'Timetable of the month',
                subtitle: 'Sehri and iftar for every day. Send it to your family.',
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RamadanTimetablePage(now: widget.now))),
              ),
              SwitchRow(
                switchKey: const Key('sehri-on'),
                title: 'Wake me for sehri',
                subtitle: 'Only in Ramadan. Rings until you stop it.',
                value: s.sehri,
                onChanged: _sehri,
                details: CellRow<int>(
                  cells: [for (final m in const [30, 45, 60, 90]) ('sehri-$m', m, '$m min')],
                  chosen: {s.sehriBefore},
                  onTap: (m) => ref.read(prayerSettingsProvider.notifier).set(ref.read(prayerSettingsProvider).copyWith(sehriBefore: m)),
                ),
              ),
            ],
          ),
        Group(
          title: 'At iftar',
          children: [
            Padding(
              padding: const EdgeInsets.all(Space.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('ذَهَبَ الظَّمَأُ وَابْتَلَّتِ الْعُرُوقُ وَثَبَتَ الأَجْرُ إِنْ شَاءَ اللَّهُ', textDirection: TextDirection.rtl, textAlign: TextAlign.center, style: TextStyle(fontFamily: 'ScheherazadeNew', fontSize: 25, height: 1.9, color: c.text)),
                  const SizedBox(height: Space.s8),
                  Text('The thirst is gone, the veins are moistened and the reward is certain, if Allah wills.', textAlign: TextAlign.center, style: t.bodyMedium),
                  const SizedBox(height: Space.s4),
                  Text('Sunan Abi Dawud 2357', textAlign: TextAlign.center, style: small),
                ],
              ),
            ),
          ],
        ),
        _moon(context, s, now, month.isEmpty ? days : month),
      ],
    );
  }

  /// The two things only the moon decides: the day of the first fast, and whether there are 29 or 30.
  Widget _moon(BuildContext context, PrayerSettings s, DateTime now, List<DateTime> days) {
    final ml = MaterialLocalizations.of(context), t = Theme.of(context).textTheme;
    final year = hijriDate(days.first, s.hijri).year, eid = DateTime(days.last.year, days.last.month, days.last.day + 1);
    void set(PrayerSettings v) => ref.read(prayerSettingsProvider.notifier).set(v);
    PrayerSettings cur() => ref.read(prayerSettingsProvider);
    Widget row(String title, Widget cells) => Padding(
      padding: const EdgeInsets.fromLTRB(Space.s16, Space.s12, Space.s16, Space.s12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Text(title, style: t.titleSmall?.copyWith(fontSize: 15)), const SizedBox(height: Space.s8), cells]),
    );
    return Group(
      title: 'When the moon is seen',
      children: [
        row('First fast', CellRow<int>(
          cells: [for (final o in const [1, 0, -1, -2]) ('first-fast-$o', o, ml.formatShortMonthDay(DateTime(days.first.year, days.first.month, days.first.day + s.hijriOffset - o)))],
          chosen: {s.hijriOffset},
          onTap: (o) => set(cur().copyWith(hijriOffset: o)),
        )),
        row('Eid al-Fitr: ${ml.formatMediumDate(eid)}', CellRow<int>(
          cells: const [('fasts-29', 29, '29 fasts'), ('fasts-30', 30, '30 fasts')],
          chosen: {days.length},
          onTap: (n) => set(cur().copyWith(ramadanLength: (year: year, days: n))),
        )),
      ],
    );
  }

  Widget _wait(BuildContext context, List<DateTime> days, DateTime today, {required bool sure}) {
    final left = DateTime.utc(days.first.year, days.first.month, days.first.day).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    final over = left <= 0; // the evening after the last iftar
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(over ? 'The last fast is done' : 'Ramadan begins ${left == 1 ? 'tomorrow' : 'in'}', style: prayerText(17, Night.muted, weight: FontWeight.w600)),
        if (over && !sure && days.length == 29) Text('Eid tomorrow, if the moon is seen', style: prayerText(26, Night.text, weight: FontWeight.w700)) else if (over) Text('Eid Mubarak', style: prayerText(38, Night.text, weight: FontWeight.w700)) else if (left > 1) Text('$left days', key: const Key('ramadan-wait'), style: prayerText(44, Night.text, weight: FontWeight.w700)),
        Text('رمضان المبارک', textDirection: TextDirection.rtl, style: urduText(16, color: Night.goldLight).copyWith(height: 2)),
      ],
    );
  }

  Widget _clock(BuildContext context, RamadanNow r) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('${r.number} Ramadan', key: const Key('ramadan-day'), style: prayerText(15, Night.goldLight, weight: FontWeight.w600)),
      const SizedBox(height: Space.s8),
      Text(r.sehri ? 'Sehri ends in' : 'Iftar in', key: const Key('ramadan-what'), style: prayerText(19, Night.soft, weight: FontWeight.w600)),
      Countdown(until: r.until, now: widget.now, onDone: () => setState(() {}), builder: (_, left) => BigClock(key: const Key('ramadan-left'), left: left, size: 50)),
      const SizedBox(height: Space.s8),
      Wrap(
        spacing: Space.s16,
        children: [
          Text('Sehri ends ${hm(context, r.fajr)}', style: prayerText(16, r.sehri ? Night.gold : Night.muted)),
          Text('Iftar ${hm(context, r.maghrib)}', style: prayerText(16, r.sehri ? Night.muted : Night.gold)),
        ],
      ),
    ],
  );
}

/// The month in rows of seven: a tick for fasted, a cross for not fasted, a ring around today.
class _Days extends StatelessWidget {
  const _Days({required this.days, required this.today, required this.log, required this.onTap});
  final List<DateTime> days;
  final DateTime today;
  final FastLog log;
  final ValueChanged<DateTime> onTap;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.3,
    child: LayoutBuilder(
      builder: (_, box) => Wrap(children: [for (final (i, d) in days.indexed) SizedBox(width: box.maxWidth / 7, child: _cell(context, i + 1, d))]),
    ),
  );

  Widget _cell(BuildContext context, int n, DateTime d) {
    final c = context.colors, v = log.on(d), made = log.madeUp(d), open = !d.isAfter(today);
    final name = MaterialLocalizations.of(context).formatMediumDate(d);
    return Semantics(
      button: open,
      label: '$n Ramadan, $name: ${v == null ? (open ? 'not marked' : 'still to come') : (v ? 'fasted' : (made ? 'made up' : 'not fasted'))}',
      excludeSemantics: true,
      onTap: open ? () => onTap(d) : null,
      child: InkWell(
        key: Key('fast-$n'),
        customBorder: const CircleBorder(),
        onTap: open ? () => onTap(d) : null,
        child: Container(
          height: 48,
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: v == true ? c.accentSoft : null,
            border: Border.all(color: d == today ? c.accent : (v == null ? Colors.transparent : (v ? c.accent.withValues(alpha: .4) : c.border)), width: d == today ? 2 : 1),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('$n', style: TextStyle(fontFamily: prayerFont, fontSize: 14, height: 1.2, fontWeight: FontWeight.w600, color: open ? c.text : c.textMuted)),
              if (v != null) Icon(v || made ? Icons.check : Icons.close, size: 13, color: v ? c.accent : (made ? c.textMuted : c.danger)),
            ],
          ),
        ),
      ),
    );
  }
}

/// On Home's prayer card, in Ramadan only: the day, iftar or the end of sehri, and today's fast to tick.
class RamadanLine extends ConsumerWidget {
  const RamadanLine({super.key, required this.now, this.clock, this.urdu = false});
  final DateTime now;
  final DateTime Function()? clock;
  final bool urdu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(prayerSettingsProvider), r = ramadanNow(s, now);
    if (r == null) {
      // the evening after the 29th fast: Eid, or one more
      final d = DateTime(now.year, now.month, now.day), h = hijriDate(d, s.hijri);
      if (!s.hasLocation || h.month != 9 || h.day != 29) return const SizedBox.shrink();
      return InkWell(
        key: const Key('home-eid'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => RamadanPage(now: clock))),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              const Icon(Icons.nightlight_outlined, size: 20, color: Night.goldLight),
              const SizedBox(width: Space.s8),
              Expanded(child: Text(urdu ? 'چاند نظر آیا تو کل عید ہے' : 'Eid tomorrow, if the moon is seen', style: urdu ? urduText(13, color: Night.goldLight, weight: FontWeight.w600).copyWith(height: 1.9) : prayerText(15, Night.goldLight, weight: FontWeight.w600))),
            ],
          ),
        ),
      );
    }
    final today = DateTime(now.year, now.month, now.day), fasting = ref.watch(fastLogProvider).on(today) == true;
    final left = leftText(r.until.difference(now), urdu);
    TextStyle style(double size, Color color, [FontWeight w = FontWeight.w500]) => urdu ? urduText(size - 2, color: color, weight: w).copyWith(height: 1.9) : prayerText(size, color, weight: w);
    return Row(
      children: [
        Expanded(
          child: InkWell(
            key: const Key('home-ramadan'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => RamadanPage(now: clock))),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  const Icon(Icons.nightlight_outlined, size: 20, color: Night.goldLight),
                  const SizedBox(width: Space.s8),
                  Expanded(
                    child: Text(
                      urdu ? '${r.sehri ? 'سحری ختم ہونے میں' : 'افطار میں'} $left' : '${r.sehri ? 'Sehri ends' : 'Iftar'} in $left',
                      key: const Key('home-ramadan-left'),
                      style: style(15, Night.goldLight, FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // the fast of the day it is, from Fajr on
        if (hijriDate(today, s.hijri).month == 9 && !now.isBefore(prayerDay(s, today).times[Prayer.fajr]!))
          TextButton.icon(
            key: const Key('home-fasting'),
            style: TextButton.styleFrom(foregroundColor: fasting ? Night.gold : Night.soft, minimumSize: const Size(48, 48)),
            onPressed: () => ref.read(fastLogProvider.notifier).change((l) => l.mark(today, fasting ? null : true)),
            icon: Icon(fasting ? Icons.check_circle : Icons.circle_outlined, size: 20),
            label: Text(urdu ? 'روزہ' : 'Fasting', style: style(14, fasting ? Night.gold : Night.soft, FontWeight.w600)),
          ),
      ],
    );
  }
}

/// "in 44 days", or the day and iftar: what the prayer page says next to Ramadan.
String ramadanSummary(BuildContext context, PrayerSettings s, DateTime now, FastLog log) {
  final r = ramadanNow(s, now);
  final owed = log.owed == 0 ? '' : ' · ${log.owed} to make up';
  if (r != null) return 'Day ${r.number} · ${r.sehri ? 'Sehri ends ${hm(context, r.fajr)}' : 'Iftar ${hm(context, r.maghrib)}'}$owed';
  final d = ramadanDays(now, s.hijri).first;
  final left = DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  return '${left <= 0 ? 'The last fast is done' : 'Begins ${inDays(left)}'}$owed';
}
