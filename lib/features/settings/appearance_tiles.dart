import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/appearance.dart';
import '../../app/book_show.dart';
import '../../app/calm.dart';
import '../../design_system/tokens.dart';
import '../quran/application/quran_providers.dart' show DailyLang, dailyLangProvider, homeLangProvider;

/// The colour scheme, shown as small pictures of a screen, and light or dark.
class AppearanceTiles extends ConsumerWidget {
  const AppearanceTiles({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(appearanceProvider);
    final set = ref.read(appearanceProvider.notifier).set;
    final t = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.all(Space.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // the calm look has its own colours
          if (!ref.watch(calmProvider)) ...[
            Text('Colours', style: t.bodyLarge),
            const SizedBox(height: Space.s12),
            Row(
              spacing: 12,
              children: [
                for (final p in AppPalette.choices)
                  Expanded(
                    child: _Choice(
                      p,
                      dark: dark,
                      selected: p == a.palette,
                      onTap: () => set(palette: p),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: Space.s24),
            Text('Light or dark', style: t.bodyLarge),
            const SizedBox(height: Space.s12),
            SegmentedButton<ThemeMode>(
              key: const Key('theme-mode'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
                ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
              ],
              selected: {a.mode},
              onSelectionChanged: (v) => set(mode: v.first),
            ),
            const SizedBox(height: Space.s24),
          ],
          Text('Language of the ayah and hadith', style: t.bodyLarge),
          const SizedBox(height: Space.s12),
          _Lang(key: const Key('lang-daily'), value: ref.watch(dailyLangProvider), onChanged: ref.read(dailyLangProvider.notifier).set),
          const SizedBox(height: Space.s24),
          Text('Language of the greeting and prayer card on Home', style: t.bodyLarge),
          const SizedBox(height: Space.s12),
          _Lang(key: const Key('lang-home'), value: ref.watch(homeLangProvider), onChanged: ref.read(homeLangProvider.notifier).set),
          const SizedBox(height: Space.s16),
          const _BookSwitch(),
        ],
      ),
    );
  }
}

class _Lang extends StatelessWidget {
  const _Lang({super.key, required this.value, required this.onChanged});
  final DailyLang value;
  final ValueChanged<DailyLang> onChanged;
  @override
  Widget build(BuildContext context) => SegmentedButton<DailyLang>(
    showSelectedIcon: false,
    segments: const [
      ButtonSegment(value: DailyLang.english, label: Text('English')),
      ButtonSegment(value: DailyLang.urdu, label: Text('Urdu')),
    ],
    selected: {value},
    onSelectionChanged: (v) => onChanged(v.first),
  );
}

class _BookSwitch extends ConsumerStatefulWidget {
  const _BookSwitch();
  @override
  ConsumerState<_BookSwitch> createState() => _BookSwitchState();
}

class _BookSwitchState extends ConsumerState<_BookSwitch> {
  @override
  Widget build(BuildContext context) {
    final c = ref.read(bookShowProvider.notifier);
    return SwitchListTile(key: const Key('book-animation'), contentPadding: EdgeInsets.zero, title: const Text('Book animation'), subtitle: const Text('When the app opens, and when you open or finish a book. Tap to skip it.'), value: c.enabled, onChanged: (v) => setState(() => c.setEnabled(v)));
  }
}

class _Choice extends StatelessWidget {
  const _Choice(this.p, {required this.dark, required this.selected, required this.onTap});
  final AppPalette p;
  final bool dark, selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, x = dark ? p.dark : p.light;
    Widget bar(Color col, double w) => FractionallySizedBox(
      widthFactor: w,
      child: Container(
        height: 6,
        decoration: BoxDecoration(color: col, borderRadius: BorderRadius.circular(3)),
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: '${p.label}: ${p.description}',
      excludeSemantics: true,
      child: InkWell(
        key: Key('palette-${p.name}'),
        borderRadius: BorderRadius.circular(Radii.sheet),
        onTap: onTap,
        child: Column(
          children: [
            Container(
              height: 96,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: x.bg,
                borderRadius: BorderRadius.circular(Radii.sheet),
                border: Border.all(color: selected ? c.accent : c.border, width: selected ? 2.5 : 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(color: p.deep.top, borderRadius: BorderRadius.circular(8)),
                      alignment: Alignment.centerLeft,
                      child: Row(
                        children: [
                          Expanded(
                            child: Align(alignment: Alignment.centerLeft, child: bar(p.deep.cream, .7)),
                          ),
                          CircleAvatar(radius: 5, backgroundColor: p.deep.gold),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(alignment: Alignment.centerLeft, child: bar(x.text, .55)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Align(alignment: Alignment.centerLeft, child: bar(x.textMuted.withValues(alpha: .6), .8)),
                      ),
                      Container(
                        width: 22,
                        height: 10,
                        decoration: BoxDecoration(color: x.accent, borderRadius: BorderRadius.circular(5)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (selected)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Icon(Icons.check_circle, size: 16, color: c.accent),
                  ),
                Flexible(
                  child: Text(p.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
