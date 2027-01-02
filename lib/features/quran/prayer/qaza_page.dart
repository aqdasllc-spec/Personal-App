import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/tokens.dart';
import 'day_check_page.dart';
import 'prayer.dart';
import 'prayer_cards.dart' show AddPastDialog;
import 'prayer_providers.dart';
import 'prayer_ui.dart';

/// The Qaza bank: every missed prayer with its date, and those from before the log as numbers.
class QazaPage extends ConsumerStatefulWidget {
  const QazaPage({super.key, this.now});
  final DateTime Function()? now;
  @override
  ConsumerState<QazaPage> createState() => _QazaPageState();
}

class _QazaPageState extends ConsumerState<QazaPage> {
  int _shown = 14;

  void _set(PrayerLog v) => ref.read(prayerLogProvider.notifier).set(v);
  PrayerLog get _cur => ref.read(prayerLogProvider);

  /// Does it, with a way back: a wrong tap must not lose a prayer.
  void _do(String said, PrayerLog Function(PrayerLog) change, PrayerLog Function(PrayerLog) back) {
    _set(change(_cur));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(said), action: SnackBarAction(label: 'Undo', onPressed: () => _set(back(_cur)))));
  }

  Future<void> _addPast() async {
    final n = await showDialog<int>(context: context, builder: (_) => const AddPastDialog());
    if (n == null || n <= 0 || !mounted) return;
    _set(Prayer.values.where((p) => p.isPrayer).fold(_cur, (l, p) => l.addPast(p, n)));
  }

  Future<void> _otherDay() async {
    final now = (widget.now ?? DateTime.now)();
    final d = await showDatePicker(context: context, initialDate: DateTime(now.year, now.month, now.day - 1), firstDate: DateTime(now.year - 5), lastDate: now, helpText: 'Which day?');
    if (d != null && mounted) await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DayCheckPage(day: d, now: widget.now)));
  }

  @override
  Widget build(BuildContext context) {
    final log = ref.watch(prayerLogProvider), now = (widget.now ?? DateTime.now)();
    final t = Theme.of(context).textTheme, c = context.colors;
    final muted = t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted);
    final five = Prayer.values.where((p) => p.isPrayer).toList();
    final bank = log.bank, days = bank.take(_shown);
    return PrayerScaffold(
      title: 'Qaza bank',
      listKey: const Key('qaza-page'),
      children: [
        Group(
          children: [
            Padding(
              padding: const EdgeInsets.all(Space.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(log.owedTotal == 0 ? 'Nothing to make up' : '${log.owedTotal} to make up', key: const Key('qaza-total'), style: t.headlineSmall?.copyWith(fontFamily: Faces.title)),
                  if (log.owedTotal > 0) ...[
                    const SizedBox(height: Space.s8),
                    Wrap(
                      spacing: Space.s16,
                      runSpacing: Space.s4,
                      children: [
                        for (final p in five)
                          if (log.owed(p) > 0) Text('${p.english} ${log.owed(p)}', key: Key('qaza-${p.name}'), style: t.bodyMedium?.copyWith(color: c.textMuted)),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        for (final (day, list) in days)
          Group(
            key: Key('qaza-day-${PrayerLog.dayKey(day)}'),
            title: dayName(context, day, now),
            children: [
              for (final p in list)
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.s16, Space.s8, Space.s8, Space.s8),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(p.shownOn(day), style: t.titleSmall?.copyWith(fontSize: 15)),
                          Text(log.unanswered(day, p) ? 'No answer' : 'Missed', style: muted),
                        ],
                      ),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TextButton(
                            key: Key('qaza-prayed-${PrayerLog.dayKey(day)}-${p.name}'),
                            onPressed: () => _do('${p.shownOn(day)}: prayed on time.', (l) => l.mark(day, p, true), (l) => l.mark(day, p, false)),
                            child: const Text('I had prayed'),
                          ),
                          FilledButton.tonal(
                            key: Key('qaza-made-${PrayerLog.dayKey(day)}-${p.name}'),
                            onPressed: () => _do('${p.shownOn(day)} made up.', (l) => l.makeUpOn(day, p), (l) => l.mark(day, p, false)),
                            child: const Text('Made up'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        if (bank.length > _shown) TextButton(key: const Key('qaza-more'), onPressed: () => setState(() => _shown += 30), child: Text('Show older days (${bank.length - _shown})')),
        Group(
          title: 'Without a date',
          children: [
            for (final p in five)
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.s16, Space.s4, Space.s8, Space.s4),
                child: Row(
                  children: [
                    Expanded(child: Text('${p.english}  ${log.pastOwed[p] ?? 0}', key: Key('qaza-past-${p.name}'), style: t.titleSmall?.copyWith(fontSize: 15))),
                    IconButton(key: Key('qaza-add-${p.name}'), tooltip: 'Add one ${p.english}', onPressed: () => _set(_cur.addPast(p, 1)), icon: const Icon(Icons.add_circle_outline)),
                    TextButton(
                      key: Key('qaza-made-${p.name}'),
                      onPressed: (log.pastOwed[p] ?? 0) == 0 ? null : () => _do('One ${p.english} made up.', (l) => l.addPast(p, -1), (l) => l.addPast(p, 1)),
                      child: const Text('Made up'),
                    ),
                  ],
                ),
              ),
            LinkRow(key: const Key('qaza-past'), icon: Icons.playlist_add, title: 'Add missed days or years', subtitle: 'From before you used Auraaq', onTap: _addPast),
          ],
        ),
        Group(children: [LinkRow(key: const Key('qaza-other-day'), icon: Icons.event_outlined, title: 'Fill in another day', subtitle: 'Choose a date', onTap: _otherDay)]),
      ],
    );
  }
}
