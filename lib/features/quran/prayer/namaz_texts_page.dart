import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../design_system/tokens.dart';
import '../application/quran_providers.dart';
import '../data/namaz_texts.dart';
import '../presentation/quran_style.dart';
import 'prayer.dart';
import 'prayer_providers.dart';
import 'prayer_ui.dart';
import 'qaza_page.dart';

/// The Arabic of [t]. The ayat are kept in the Indo-Pak script, so they are always set in its font.
Widget _arabic(NamazText t, double size, Color color) => Text(
  t.arabic,
  textDirection: TextDirection.rtl,
  textAlign: TextAlign.center,
  style: arabicText(size, color: color).copyWith(height: t.isAyah ? 1.9 : 1.7),
);

Widget _meaning(BuildContext context, NamazText t, bool urdu, double size, Color color) => urdu
    ? Text.rich(urduSpan(t.urdu, urduText(size, color: color).copyWith(height: 2.05)), textDirection: TextDirection.rtl, textAlign: TextAlign.center)
    : Text(t.english, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontSize: size, color: color, height: 1.5));

/// One short ayah or hadith about prayer, another one at each prayer.
class NamazCard extends ConsumerWidget {
  const NamazCard({super.key, required this.now, required this.prayer, required this.onOpen});
  final DateTime now;
  final Prayer prayer;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors, t = namazTextFor(prayer, now);
    final urdu = ref.watch(dailyLangProvider) == DailyLang.urdu;
    return Group(
      children: [
        InkWell(
          key: const Key('namaz-card'),
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.s16, Space.s12, Space.s16, Space.s12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _arabic(t, 22, c.text),
                const SizedBox(height: Space.s4),
                _meaning(context, t, urdu, urdu ? 14 : 15, c.textMuted),
                const SizedBox(height: Space.s8),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: Space.s12,
                  children: [
                    Text(t.source, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.brass, fontWeight: FontWeight.w600)),
                    Text('More about prayer', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.accent, fontWeight: FontWeight.w600)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Ayat and hadith about prayer: its worth, what leaving it means, and the way back.
class NamazTextsPage extends ConsumerStatefulWidget {
  const NamazTextsPage({super.key, this.now});
  final DateTime Function()? now;
  @override
  ConsumerState<NamazTextsPage> createState() => _NamazTextsPageState();
}

class _NamazTextsPageState extends ConsumerState<NamazTextsPage> {
  NamazTopic _topic = NamazTopic.worth;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, t = Theme.of(context).textTheme;
    final urdu = ref.watch(dailyLangProvider) == DailyLang.urdu;
    final owed = ref.watch(prayerLogProvider).owedTotal;
    return PrayerScaffold(
      title: 'About prayer',
      listKey: const Key('namaz-texts'),
      actions: [
        TextButton(
          key: const Key('namaz-lang'),
          onPressed: () => ref.read(dailyLangProvider.notifier).set(urdu ? DailyLang.english : DailyLang.urdu),
          child: urdu ? const Text('English') : Text('اردو', style: urduText(14).copyWith(height: 1.4)),
        ),
        const SizedBox(width: Space.s8),
      ],
      children: [
        Wrap(
          spacing: Space.s8,
          runSpacing: Space.s4,
          children: [
            for (final p in NamazTopic.values)
              ChoiceChip(key: Key('namaz-${p.name}'), label: Text(p.label), showCheckmark: false, selected: p == _topic, onSelected: (_) => setState(() => _topic = p)),
          ],
        ),
        const SizedBox(height: Space.s12),
        for (final x in namazTexts.where((x) => x.topic == _topic))
          Group(
            key: Key('namaz-text-${x.source}'),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.s16, Space.s16, Space.s16, Space.s4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _arabic(x, 24, c.text),
                    const SizedBox(height: Space.s8),
                    _meaning(context, x, urdu, urdu ? 15 : 16, c.text),
                    const SizedBox(height: Space.s4),
                    Row(
                      children: [
                        Expanded(child: Text(x.source, style: t.bodySmall?.copyWith(fontSize: 13, color: c.brass, fontWeight: FontWeight.w600))),
                        if (x.isAyah)
                          IconButton(
                            tooltip: 'Open ${x.source}',
                            onPressed: () => context.push('${Routes.quran}/${x.surah}?ayah=${x.from}'),
                            icon: Icon(Icons.menu_book_outlined, size: 20, color: c.accent),
                          ),
                        IconButton(
                          tooltip: 'Copy ${x.source}',
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: '${x.arabic}\n\n${urdu ? x.urdu : x.english}\n\n${x.source}'));
                            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied')));
                          },
                          icon: Icon(Icons.copy, size: 20, color: c.accent),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        if (_topic != NamazTopic.worth)
          Group(
            children: [
              LinkRow(
                key: const Key('namaz-qaza'),
                icon: Icons.replay,
                title: 'Make up what you missed',
                subtitle: owed == 0 ? 'Your Qaza bank is empty' : '$owed in your Qaza bank',
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => QazaPage(now: widget.now))),
              ),
            ],
          ),
        Text(
          'Ayat: Saheeh International and Fateh Muhammad Jalandhry. Hadith: the published translations, only the Prophet’s ﷺ words. What a hadith means for a person is for a scholar to say.',
          style: t.bodySmall,
        ),
      ],
    );
  }
}
