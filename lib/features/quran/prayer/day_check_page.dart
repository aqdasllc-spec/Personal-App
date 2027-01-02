import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../design_system/tokens.dart';
import 'prayer.dart';
import 'prayer_providers.dart';
import 'prayer_ui.dart';
import 'qaza_page.dart';

/// "Today", "Yesterday" or the date.
String dayName(BuildContext context, DateTime day, DateTime now) {
  final d = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
  if (d == 0) return 'Today';
  if (d == 1) return 'Yesterday';
  return '${MaterialLocalizations.of(context).formatMediumDate(day)}${day.year == now.year ? '' : ', ${day.year}'}';
}

/// One day's five prayers to fill in, and Surah Al-Mulk: what the evening reminder opens.
class DayCheckPage extends ConsumerWidget {
  const DayCheckPage({super.key, this.day, this.now});
  final DateTime? day;
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(prayerSettingsProvider), log = ref.watch(prayerLogProvider);
    final n = (now ?? DateTime.now)(), d = day ?? openPrayerDay(s, n);
    final t = Theme.of(context).textTheme, c = context.colors;
    final times = s.hasLocation ? prayerDay(s, d).times : null;
    final five = Prayer.values.where((p) => p.isPrayer).toList();
    bool begun(Prayer p) => !(times?[p] ?? d).isAfter(n);
    final open = five.where((p) => begun(p) && log.on(d, p) == null).toList();
    void set(PrayerLog v) => ref.read(prayerLogProvider.notifier).set(v);
    PrayerLog cur() => ref.read(prayerLogProvider);
    final read = log.recitedMulk(d);
    return PrayerScaffold(
      title: dayName(context, d, n) == 'Today' ? "Today's prayers" : dayName(context, d, n),
      listKey: const Key('day-check'),
      children: [
        Group(
          children: [
            for (final p in five)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.s16, vertical: Space.s12),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: Space.s12,
                  runSpacing: Space.s8,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(p.shownOn(d), style: t.titleMedium),
                        Text(
                          !begun(p) ? 'From ${hm(context, times![p]!)}' : (log.isMadeUp(d, p) ? 'Made up later' : (log.on(d, p) == false ? 'In your Qaza bank' : (times == null ? '' : hm(context, times[p]!)))),
                          style: t.bodySmall?.copyWith(color: c.textMuted),
                        ),
                      ],
                    ),
                    if (log.on(d, p) == true)
                      IconButton(
                        key: Key('day-masjid-${p.name}'),
                        tooltip: 'At a masjid',
                        isSelected: log.atMasjid(d, p),
                        color: log.atMasjid(d, p) ? c.accent : c.textMuted,
                        onPressed: () => set(cur().markMasjid(d, p, !log.atMasjid(d, p))),
                        icon: const Icon(Icons.mosque_outlined),
                        selectedIcon: const Icon(Icons.mosque),
                      ),
                    SegmentedButton<bool>(
                      key: Key('day-${p.name}'),
                      showSelectedIcon: false,
                      emptySelectionAllowed: true,
                      segments: const [ButtonSegment(value: true, label: Text('Prayed')), ButtonSegment(value: false, label: Text('Missed'))],
                      selected: {?log.on(d, p)},
                      onSelectionChanged: begun(p) ? (v) => set(cur().mark(d, p, v.firstOrNull)) : null,
                    ),
                  ],
                ),
              ),
            if (open.length > 1)
              TextButton(
                key: const Key('day-all'),
                onPressed: () => set(open.fold(cur(), (l, p) => l.mark(d, p, true))),
                child: Text(open.length == 5 ? 'I prayed all five' : 'I prayed the other ${open.length}'),
              ),
          ],
        ),
        Group(
          children: [
            Padding(
              padding: const EdgeInsets.all(Space.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Surah Al-Mulk', style: t.titleMedium?.copyWith(fontFamily: Faces.title)),
                  Text(read ? 'Recited' : 'Recite it before you sleep', style: t.bodySmall?.copyWith(color: c.textMuted)),
                  const SizedBox(height: Space.s12),
                  Wrap(
                    spacing: Space.s8,
                    runSpacing: Space.s8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton.icon(key: const Key('mulk-read'), onPressed: () => context.push('${Routes.quran}/67'), icon: const Icon(Icons.menu_book_outlined, size: 18), label: const Text('Open the surah')),
                      FilterChip(key: const Key('mulk-done'), label: const Text('I recited it'), selected: read, onSelected: (v) => set(cur().markMulk(d, v))),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        Group(
          children: [
            LinkRow(
              key: const Key('day-qaza'),
              icon: Icons.replay,
              title: 'Qaza bank',
              subtitle: log.owedTotal == 0 ? 'Nothing to make up' : '${log.owedTotal} to make up',
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => QazaPage(now: now))),
            ),
          ],
        ),
      ],
    );
  }
}
