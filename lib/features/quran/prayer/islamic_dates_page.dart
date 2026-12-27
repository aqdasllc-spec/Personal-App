import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/tokens.dart';
import '../presentation/quran_style.dart';
import 'islamic.dart';
import 'moon_page.dart';
import 'prayer.dart';
import 'prayer_providers.dart';
import 'prayer_ui.dart';

/// A small button with a time on it that opens the time picker.
class ClockButton extends StatelessWidget {
  const ClockButton({super.key, required this.value, required this.onPicked});
  final Clock value;
  final void Function(Clock) onPicked;
  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: () async {
      final v = await showTimePicker(context: context, initialTime: TimeOfDay(hour: value.hour, minute: value.minute));
      if (v != null) onPicked((hour: v.hour, minute: v.minute));
    },
    child: Text(hm(context, DateTime(2026, 1, 1, value.hour, value.minute))),
  );
}

/// The coming dates of the Islamic year, and the reminders for them.
class IslamicDatesPage extends ConsumerWidget {
  const IslamicDatesPage({super.key, this.now});
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(prayerSettingsProvider), s = ref.watch(islamicRemindersProvider);
    final n = (now ?? DateTime.now)(), today = DateTime(n.year, n.month, n.day);
    final list = upcomingIslamicDates(today, p.hijriOffset).take(9).toList();
    final t = Theme.of(context).textTheme, c = context.colors, ml = MaterialLocalizations.of(context);
    void set(IslamicSettings v) => ref.read(islamicRemindersProvider.notifier).set(v);
    IslamicSettings cur() => ref.read(islamicRemindersProvider);
    String hijri(IslamicDate e) => '${e.day.day} ${hijriMonthsEnglish[e.day.month - 1]}';
    final first = list.first, left = first.date.difference(today).inDays;
    return PrayerScaffold(
      title: 'Islamic dates',
      listKey: const Key('islamic-dates-card'),
      children: [
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [QuranColors.velvet, QuranColors.velvetDeep]),
          ),
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(first.day.short, style: TextStyle(fontFamily: 'Fraunces', fontSize: 24, height: 1.25, fontWeight: FontWeight.w600, color: QuranColors.cream)),
                    Text(first.day.urdu, textDirection: TextDirection.rtl, style: urduText(15, color: QuranColors.goldLight).copyWith(height: 2)),
                    Text('${ml.formatMediumDate(first.date)} · ${hijri(first)}', style: TextStyle(fontSize: 14, color: QuranColors.creamMuted)),
                  ],
                ),
              ),
              const SizedBox(width: Space.s12),
              Column(
                children: [
                  Text(left == 0 ? '✦' : '$left', style: TextStyle(fontFamily: 'Fraunces', fontSize: 40, height: 1.1, fontWeight: FontWeight.w600, color: QuranColors.gold)),
                  Text(left == 0 ? 'today' : (left == 1 ? 'day' : 'days'), style: TextStyle(fontSize: 14, color: QuranColors.creamMuted)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.s16),
        Group(
          title: 'After that',
          children: [
            for (final e in list.skip(1))
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.s16, vertical: Space.s12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(e.day.short, style: t.titleSmall?.copyWith(fontSize: 15)),
                          Text('${ml.formatMediumDate(e.date)} · ${hijri(e)}', style: t.bodySmall?.copyWith(fontSize: 13)),
                        ],
                      ),
                    ),
                    const SizedBox(width: Space.s8),
                    Text(inDays(e.date.difference(today).inDays), style: t.bodySmall?.copyWith(fontSize: 13)),
                  ],
                ),
              ),
          ],
        ),
        Group(
          title: 'Remind me the evening before',
          children: [
            SwitchRow(switchKey: const Key('islamic-dates'), title: 'These dates', value: s.dates, onChanged: (v) => set(cur().copyWith(dates: v))),
            SwitchRow(switchKey: const Key('fast-monthu'), title: 'Monday and Thursday fasts', value: s.monThu, onChanged: (v) => set(cur().copyWith(monThu: v))),
            SwitchRow(switchKey: const Key('fast-white'), title: 'The white days, 13th to 15th', value: s.whiteDays, onChanged: (v) => set(cur().copyWith(whiteDays: v))),
            if (s.dates || s.monThu || s.whiteDays)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.s16, vertical: Space.s8),
                child: Row(
                  children: [
                    Expanded(child: Text('At', style: t.titleSmall?.copyWith(fontSize: 15))),
                    ClockButton(key: const Key('evening-at'), value: s.eveningAt, onPicked: (v) => set(cur().copyWith(eveningAt: v))),
                  ],
                ),
              ),
          ],
        ),
        Group(
          title: 'Moon sighting',
          children: [
            MoonRow(now: now),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.s16, Space.s8, Space.s4, Space.s12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Text('Today is ${hijriEnglish(n, p.hijriOffset)}', key: const Key('hijri-today'), style: t.titleSmall?.copyWith(fontSize: 15)),
                      MinuteStepper(
                        name: 'hijri',
                        value: p.hijriOffset,
                        label: p.hijriOffset > 0 ? '+${p.hijriOffset}' : '${p.hijriOffset}',
                        min: -2,
                        max: 2,
                        width: 32,
                        onChanged: (v) => ref.read(prayerSettingsProvider.notifier).set(ref.read(prayerSettingsProvider).copyWith(hijriOffset: v)),
                      ),
                    ],
                  ),
                  Padding(padding: const EdgeInsets.only(right: Space.s12), child: Text('If your country is a day behind or ahead. In Pakistan and India it is often −1.', style: t.bodySmall)),
                ],
              ),
            ),
          ],
        ),
        Text('No fasting reminders come in Ramadan or on the days when fasting is not allowed.', style: t.bodySmall?.copyWith(color: c.textMuted)),
      ],
    );
  }
}
