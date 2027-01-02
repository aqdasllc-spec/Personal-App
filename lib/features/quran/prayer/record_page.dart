import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/tokens.dart';
import 'day_check_page.dart';
import 'prayer.dart';
import 'prayer_providers.dart';
import 'prayer_ui.dart';

/// How a prayer of the past went, from best to worst.
enum _How {
  masjid('At a masjid'),
  prayed('Prayed'),
  madeUp('Made up later'),
  missed('Missed');

  const _How(this.label);
  final String label;
}

_How? _howOf(PrayerLog l, DateTime d, Prayer p) => switch (l.on(d, p)) {
  true => l.atMasjid(d, p) ? _How.masjid : _How.prayed,
  false => l.isMadeUp(d, p) ? _How.madeUp : _How.missed,
  null => null,
};

/// A month of prayers at a glance: five bars for each day, and how each prayer did.
class PrayerRecordPage extends ConsumerStatefulWidget {
  const PrayerRecordPage({super.key, this.now});
  final DateTime Function()? now;
  @override
  ConsumerState<PrayerRecordPage> createState() => _PrayerRecordPageState();
}

class _PrayerRecordPageState extends ConsumerState<PrayerRecordPage> {
  /// Months back from this one.
  int _back = 0;

  @override
  Widget build(BuildContext context) {
    final log = ref.watch(prayerLogProvider);
    final now = (widget.now ?? DateTime.now)(), today = DateTime(now.year, now.month, now.day);
    final month = DateTime(now.year, now.month - _back), count = DateTime(month.year, month.month + 1, 0).day;
    final days = [for (var i = 0; i < count; i++) DateTime(month.year, month.month, i + 1)];
    final five = Prayer.values.where((p) => p.isPrayer).toList();
    final t = Theme.of(context).textTheme, c = context.colors, ml = MaterialLocalizations.of(context);
    final muted = t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted);
    int n(bool Function(_How?) f, [Prayer? only]) => days.fold(0, (sum, d) => sum + (only == null ? five : [only]).where((p) => f(_howOf(log, d, p))).length);
    bool good(_How? h) => h == _How.masjid || h == _How.prayed;
    final prayed = n(good), masjid = n((h) => h == _How.masjid), missed = n((h) => h == _How.missed), streak = log.streak(today);
    final lead = (month.weekday % 7 - ml.firstDayOfWeekIndex + 7) % 7;
    return PrayerScaffold(
      title: 'Prayer record',
      listKey: const Key('record-page'),
      children: [
        Row(
          children: [
            IconButton(key: const Key('record-back'), tooltip: 'Month before', onPressed: () => setState(() => _back++), icon: const Icon(Icons.chevron_left)),
            Expanded(child: Text(ml.formatMonthYear(month), key: const Key('record-month'), textAlign: TextAlign.center, style: t.titleMedium)),
            IconButton(key: const Key('record-next'), tooltip: 'Next month', onPressed: _back == 0 ? null : () => setState(() => _back--), icon: const Icon(Icons.chevron_right)),
          ],
        ),
        const SizedBox(height: Space.s8),
        Group(
          children: [
            Padding(
              padding: const EdgeInsets.all(Space.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(prayed + missed == 0 ? 'Nothing marked this month' : '$prayed prayed', key: const Key('record-prayed'), style: t.headlineSmall?.copyWith(fontFamily: Faces.title)),
                  if (prayed + missed > 0)
                    Text(
                      ['$masjid at a masjid', '$missed missed', if (_back == 0 && streak > 1) '$streak full days in a row'].join(' · '),
                      key: const Key('record-more'),
                      style: t.bodyMedium?.copyWith(color: c.textMuted),
                    ),
                ],
              ),
            ),
          ],
        ),
        Group(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.s8, Space.s12, Space.s8, Space.s12),
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: LayoutBuilder(
                  builder: (_, box) {
                    final w = box.maxWidth / 7;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [for (var i = 0; i < 7; i++) Expanded(child: Text(ml.narrowWeekdays[(i + ml.firstDayOfWeekIndex) % 7], textAlign: TextAlign.center, style: muted))]),
                        const SizedBox(height: Space.s4),
                        Wrap(children: [if (lead > 0) SizedBox(width: w * lead, height: 1), for (final d in days) SizedBox(width: w, child: _day(context, log, five, d, today))]),
                        const SizedBox(height: Space.s8),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: Space.s16,
                          runSpacing: Space.s4,
                          children: [
                            for (final h in _How.values) Row(mainAxisSize: MainAxisSize.min, children: [_Bar(how: h), const SizedBox(width: 6), Text(h.label, style: muted)]),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
        if (prayed + missed > 0)
          Group(
            title: 'Each prayer',
            children: [
              for (final p in five)
                () {
                  final all = n((h) => h != null, p), yes = n(good, p), there = n((h) => h == _How.masjid, p);
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.s16, vertical: Space.s12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: Space.s12,
                          children: [
                            Text(p.english, style: t.titleSmall?.copyWith(fontSize: 15)),
                            Text(all == 0 ? 'Not marked' : '$yes of $all · $there at a masjid', key: Key('record-${p.name}'), style: muted),
                          ],
                        ),
                        const SizedBox(height: Space.s8),
                        ExcludeSemantics(child: ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(minHeight: 6, value: all == 0 ? 0 : yes / all, color: c.accent, backgroundColor: c.surface2))),
                      ],
                    ),
                  );
                }(),
            ],
          ),
        Text('Tap a day to change it. A prayer counts as at a masjid when your phone saw you there, or when you mark it.', style: muted),
      ],
    );
  }

  Widget _day(BuildContext context, PrayerLog log, List<Prayer> five, DateTime d, DateTime today) {
    final c = context.colors, open = !d.isAfter(today), how = [for (final p in five) _howOf(log, d, p)];
    void show() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DayCheckPage(day: d, now: widget.now)));
    final words = [for (final h in _How.values) if (how.where((x) => x == h).length case final n when n > 0) '$n ${h.label.toLowerCase()}'];
    return Semantics(
      button: open,
      label: '${MaterialLocalizations.of(context).formatMediumDate(d)}: ${words.isEmpty ? 'nothing marked' : words.join(', ')}',
      excludeSemantics: true,
      onTap: open ? show : null,
      child: InkWell(
        key: Key('record-day-${d.day}'),
        borderRadius: BorderRadius.circular(10),
        onTap: open ? show : null,
        child: Container(
          height: 54,
          margin: const EdgeInsets.all(1),
          decoration: d == today ? BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: c.accent)) : null,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('${d.day}', style: TextStyle(fontFamily: prayerFont, fontSize: 14, height: 1.2, fontWeight: FontWeight.w600, color: open ? c.text : c.textMuted.withValues(alpha: .6))),
              const SizedBox(height: 4),
              if (open) Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final h in how) Padding(padding: const EdgeInsets.symmetric(horizontal: 1), child: _Bar(how: h))]) else const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

/// One prayer: the taller the better, so it reads without colours too. Hollow when made up later, a dot when missed.
class _Bar extends StatelessWidget {
  const _Bar({required this.how});
  final _How? how;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (double h, Color? fill, Color? line) = switch (how) {
      _How.masjid => (16, c.accent, null),
      _How.prayed => (10, c.ok, null),
      _How.madeUp => (10, null, c.textMuted),
      _How.missed => (5, c.danger, null),
      null => (2, c.border, null),
    };
    return SizedBox(
      width: 5,
      height: 16,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Container(width: 5, height: h, decoration: BoxDecoration(color: fill, border: line == null ? null : Border.all(color: line), borderRadius: BorderRadius.circular(2.5))),
      ),
    );
  }
}
