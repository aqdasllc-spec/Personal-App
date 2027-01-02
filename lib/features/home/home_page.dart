import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/calm.dart';
import '../../app/router.dart';
import '../../data/local/app_database.dart';
import '../../design_system/tokens.dart';
import '../library/application/library_controller.dart';
import '../library/presentation/book_peek.dart';
import '../library/presentation/book_visuals.dart';
import '../planner/application/planner_controller.dart';
import '../planner/presentation/format.dart';
import '../quran/application/quran_providers.dart' show DailyLang, homeLangProvider, khatmProvider, quranTodayProvider;
import '../quran/data/quran_data.dart' show QuranData;
import '../quran/domain/khatm.dart';
import '../quran/prayer/prayer.dart' show hijriEnglish, hijriUrdu;
import '../quran/prayer/prayer_providers.dart' show prayerSettingsProvider;
import '../quran/prayer/prayer_strip.dart';
import '../quran/presentation/quran_cabinet.dart';
import '../quran/presentation/quran_style.dart' show urduDigits, urduText;
import '../update/update_ui.dart';
import '../vault/presentation/vault_style.dart' show vaultTitle;
import '../welcome/welcome_page.dart';
import 'attention.dart';
import 'calm_home.dart';

/// Home: the prayer whose time it is, an ayah or hadith, and where you stopped reading.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(calmProvider)) return const CalmHome();
    final c = context.colors;
    final books = ref.watch(booksProvider).value ?? const <BookRow>[];
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final today = ref.watch(plannerControllerProvider).value?.today ?? DateTime.now();
    const gap = SizedBox(height: Space.s16);
    final first = [
      const WelcomeGate(),
      _Header(today: today),
      const SizedBox(height: Space.s12),
      const UpdateLine(),
      const AttentionLine(),
      const _Prayers(),
    ];
    final reading = _ReadingCard(books: books);

    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        // few and short: all laid out at once, so nothing jumps while scrolling
        child: SingleChildScrollView(
          key: const Key('home-scroll'),
          padding: const EdgeInsets.all(Space.s16),
          child: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...first, gap, reading])),
                    const SizedBox(width: Space.s16),
                    const Expanded(child: QuranCabinet()),
                  ],
                )
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...first, gap, const QuranCabinet(), gap, reading]),
                  ),
                ),
        ),
      ),
    );
  }
}

class _Prayers extends ConsumerWidget {
  const _Prayers();
  @override
  Widget build(BuildContext context, WidgetRef ref) => PrayerStrip(urdu: ref.watch(homeLangProvider) == DailyLang.urdu);
}

String greeting(DateTime now) => now.hour < 12
    ? 'Good morning'
    : (now.hour < 18 ? 'Good afternoon' : 'Good evening');

class _Header extends ConsumerWidget {
  const _Header({required this.today});
  final DateTime today;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    // in Urdu the greeting is the Islamic one
    final urdu = ref.watch(homeLangProvider) == DailyLang.urdu;
    final offset = ref.watch(prayerSettingsProvider.select((s) => s.hijri));
    final muted = t.bodyMedium?.copyWith(color: context.colors.textMuted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  urdu ? 'السلام علیکم' : greeting(DateTime.now()),
                  key: const Key('home-greeting'),
                  textDirection: urdu ? TextDirection.rtl : null,
                  style: urdu ? urduText(22, color: t.headlineSmall?.color).copyWith(height: 2.2) : vaultTitle(26, context.colors.text),
                ),
              ),
            ),
            IconButton(
              key: const Key('home-calm'),
              tooltip: 'Simple and calm look',
              icon: const Icon(Icons.spa_outlined),
              onPressed: () => ref.read(calmProvider.notifier).set(true),
            ),
            IconButton.filledTonal(
              key: const Key('home-search'),
              tooltip: 'Search all books',
              icon: const Icon(Icons.search),
              onPressed: () => context.push('${Routes.library}/search'),
            ),
          ],
        ),
        if (urdu) const SizedBox(height: Space.s8), // the long tail of the greeting's last letter
        Wrap(
          spacing: 6,
          children: [
            Text('${weekdayLong(today.weekday)} ${today.day} ${monthLong(today.month)}', style: muted),
            Text(
              urdu ? hijriUrdu(DateTime.now(), offset, urduDigits) : '· ${hijriEnglish(DateTime.now(), offset)}',
              key: const Key('prayer-strip-hijri'),
              textDirection: urdu ? TextDirection.rtl : null,
              style: urdu ? urduText(13, color: context.colors.textMuted).copyWith(height: 1.6) : muted,
            ),
          ],
        ),
      ],
    );
  }
}

/// "Quran: N pages today", and the khatm goal: today's portion and how far through it is. Nothing before either exists.
class _QuranReadRow extends ConsumerWidget {
  const _QuranReadRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(quranTodayProvider);
    final pages = ref.read(quranTodayProvider.notifier).countOn(DateTime.now());
    final khatm = ref.watch(khatmProvider);
    if (pages == 0 && khatm == null) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final c = context.colors;
    final k = khatm;
    final today = k == null ? null : khatmToday(k, DateTime.now());
    final portion = today == null
        ? null
        : switch (today.status) {
            KhatmStatus.finished => 'Khatm complete',
            KhatmStatus.doneToday => "Today's portion done ✓",
            KhatmStatus.behind => 'Today: p. ${today.from}–${today.to} (${today.behindBy} behind)',
            KhatmStatus.onTrack => 'Today: p. ${today.from}–${today.to}',
          };
    return InkWell(
      key: const Key('stats-quran'),
      borderRadius: BorderRadius.circular(8),
      onTap: () => context.push(Routes.quran),
      child: Padding(
        padding: const EdgeInsets.only(top: 4, bottom: Space.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.menu_book_outlined, size: 20),
                const SizedBox(width: Space.s8),
                Expanded(
                  child: Text(
                    'Quran: $pages ${pages == 1 ? 'page' : 'pages'} today',
                    key: const Key('stats-quran-today'),
                    style: t.titleSmall,
                  ),
                ),
                if (k != null)
                  Text(
                    'Khatm ${k.donePage.clamp(0, QuranData.pageCount)} of ${QuranData.pageCount}',
                    key: const Key('stats-khatm'),
                    style: t.bodySmall?.copyWith(color: c.textMuted),
                  ),
              ],
            ),
            if (k != null) ...[
              const SizedBox(height: 6),
              LinearProgressIndicator(
                key: const Key('stats-khatm-bar'),
                value: k.donePage.clamp(0, QuranData.pageCount) / QuranData.pageCount,
                minHeight: 6,
                borderRadius: BorderRadius.circular(3),
              ),
              const SizedBox(height: 4),
              Text('${portion!} · day ${today!.day} of ${k.days}', style: t.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.children, this.trailing});
  final String title;
  final List<Widget> children;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(Space.s16, Space.s8, Space.s16, Space.s16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(header: true, child: Text(title, style: vaultTitle(19, c.text))),
              ?trailing,
            ],
          ),
          const SizedBox(height: Space.s4),
          ...children,
        ],
      ),
    );
  }
}

class _ReadingCard extends ConsumerWidget {
  const _ReadingCard({required this.books});
  final List<BookRow> books;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final mine = ref.watch(homeReadingOrderProvider) == 'mine';
    final recent = readingBooks(books, mine: mine, limit: 8);
    return _Card(
      title: 'Reading',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (books.isNotEmpty)
            PopupMenuButton<String>(
              key: const Key('home-reading-order'),
              tooltip: 'Order',
              icon: const Icon(Icons.swap_vert, size: 20),
              initialValue: mine ? 'mine' : 'recent',
              onSelected: ref.read(homeReadingOrderProvider.notifier).set,
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'recent',
                  child: Text('Recently read first'),
                ),
                PopupMenuItem(value: 'mine', child: Text('My order')),
              ],
            ),
          TextButton(
            key: const Key('home-open-library'),
            onPressed: () => context.go(Routes.library),
            child: Text(books.isEmpty ? 'Add PDFs' : 'Library'),
          ),
        ],
      ),
      children: [
        const _QuranReadRow(),
        if (books.isEmpty)
          Text(
            'Your library is empty. Add a PDF and it will show up here.',
            style: t.bodySmall,
          )
        else if (recent.isEmpty)
          Text(
            'You haven\'t opened a book yet. ${books.length} ${books.length == 1 ? 'book is' : 'books are'} waiting in your library.',
            style: t.bodySmall,
          )
        else
          SizedBox(
            height: 104 + MediaQuery.textScalerOf(context).scale(34) + 6,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: recent.length,
              separatorBuilder: (_, _) => const SizedBox(width: Space.s12),
              itemBuilder: (_, i) {
                final b = recent[i];
                return BookPeekTarget(
                  book: b,
                  onOpen: () => context.push('${Routes.library}/read/${b.id}'),
                  child: InkWell(
                    key: Key('home-book-${b.id}'),
                    borderRadius: BorderRadius.circular(Radii.input),
                    onTap: () => context.push('${Routes.library}/read/${b.id}'),
                    child: SizedBox(
                      width: 96,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CoverTile(book: b, size: 88),
                          const SizedBox(height: Space.s4),
                          Text(
                            b.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: t.bodySmall,
                          ),
                          LinearProgressIndicator(
                            value: readingProgress(b),
                            minHeight: 3,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        const Divider(height: Space.s24),
      ],
    );
  }
}
