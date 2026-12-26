import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/quick_actions.dart';
import '../../app/router.dart';
import '../../data/local/app_database.dart';
import '../../design_system/components.dart';
import '../../design_system/tokens.dart';
import '../library/application/library_controller.dart';
import '../library/presentation/book_peek.dart';
import '../library/presentation/book_visuals.dart';
import '../planner/application/planner_controller.dart';
import '../planner/domain/agenda.dart';
import '../planner/presentation/format.dart';
import '../planner/presentation/planner_widgets.dart';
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

/// Home: what needs attention today, what is coming up, and where you stopped reading.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final planner = ref.watch(plannerControllerProvider);
    final books = ref.watch(booksProvider).value ?? const <BookRow>[];
    final wide = MediaQuery.sizeOf(context).width >= 900;

    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: planner.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => EmptyState(
            icon: Icons.error_outline,
            title: 'Couldn\'t load Home',
            message: '$e',
          ),
          data: (s) {
            final today = s.today;
            final agenda = dayAgenda(today, s.tasks, s.events, today: today);
            final upcoming = _upcoming(s, today);
            const gap = SizedBox(height: Space.s16);
            final first = [
              const WelcomeGate(),
              _Header(today: today),
              const SizedBox(height: Space.s12),
              const UpdateLine(),
              const AttentionLine(),
              const _Prayers(),
            ];
            final day = _TodayCard(agenda: agenda, today: today);
            final rest = [
              _ReadingCard(books: books),
              if (upcoming.isNotEmpty) ...[gap, _UpcomingCard(items: upcoming)],
            ];
            // few and short: all laid out at once, so nothing jumps while scrolling
            return SingleChildScrollView(
              key: const Key('home-scroll'),
              padding: const EdgeInsets.all(Space.s16),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...first, gap, const QuranCabinet()])),
                        const SizedBox(width: Space.s16),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [day, gap, ...rest])),
                      ],
                    )
                  : Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...first, gap, day, gap, const QuranCabinet(), gap, ...rest]),
                      ),
                    ),
            );
          },
        ),
      ),
    );
  }

  /// Open tasks and timed events for the next 7 days (after today), earliest first, at most 6.
  static List<({DateTime day, AgendaItem item})> _upcoming(
    PlannerState s,
    DateTime today,
  ) {
    final out = <({DateTime day, AgendaItem item})>[];
    for (var i = 1; i <= 7 && out.length < 6; i++) {
      final day = addDays(dateOnly(today), i);
      final a = dayAgenda(day, s.tasks, s.events, today: today);
      for (final it in [
        ...a.allDay,
        ...a.timed.where((x) => x.kind == ItemKind.event),
        ...a.tasks.where((x) => !x.done),
      ]) {
        if (out.length < 6) out.add((day: day, item: it));
      }
    }
    return out;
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
    final offset = ref.watch(prayerSettingsProvider.select((s) => s.hijriOffset));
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

class _QuickAdd extends ConsumerStatefulWidget {
  const _QuickAdd();
  @override
  ConsumerState<_QuickAdd> createState() => _QuickAddState();
}

class _QuickAddState extends ConsumerState<_QuickAdd> {
  final _c = TextEditingController();
  final _focus = FocusNode();
  @override
  void dispose() {
    _focus.dispose();
    _c.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _c.text.trim();
    if (text.isEmpty) return;
    final ctrl = ref.read(plannerControllerProvider.notifier);
    final today = ref.read(plannerControllerProvider).value?.today;
    final id = await ctrl.quickAdd(text, due: today);
    if (id != null) _c.clear();
  }

  @override
  Widget build(BuildContext context) {
    // "Add a task" from the app-icon shortcut: put the cursor here
    ref.listen(focusQuickAddProvider, (_, _) {
      // the Home tab may still be switching in: ask again a moment later
      Future.delayed(const Duration(milliseconds: 150), () {
        if (mounted) _focus.requestFocus();
      });
    });
    return _field();
  }

  Widget _field() => TextField(
    key: const Key('home-quick-add'),
    controller: _c,
    focusNode: _focus,
    textInputAction: TextInputAction.done,
    onSubmitted: (_) => _submit(),
    decoration: InputDecoration(
      isDense: true,
      hintText: 'Add a task for today…',
      prefixIcon: const Icon(Icons.add),
      suffixIcon: IconButton(
        key: const Key('home-quick-add-go'),
        tooltip: 'Add task',
        icon: const Icon(Icons.keyboard_return),
        onPressed: _submit,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.input),
      ),
    ),
  );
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

class _TodayCard extends ConsumerWidget {
  const _TodayCard({required this.agenda, required this.today});
  final DayAgenda agenda;
  final DateTime today;
  static const _max = 6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final open = agenda.tasks.where((x) => !x.done).length;
    final done = agenda.tasks.length - open;
    final events = [
      ...agenda.allDay,
      ...agenda.timed.where((x) => x.kind == ItemKind.event),
    ];
    void openPlanner() {
      ref.read(plannerControllerProvider.notifier).openDay(today);
      context.go(Routes.planner);
    }

    final shown = agenda.tasks.take(_max).toList();
    final empty =
        agenda.tasks.isEmpty && agenda.overdue.isEmpty && events.isEmpty;
    return _Card(
      title: 'Today',
      trailing: TextButton(
        key: const Key('home-open-planner'),
        onPressed: openPlanner,
        child: const Text('Planner'),
      ),
      children: [
        if (empty)
          Text(
            'Nothing planned.',
            style: t.bodySmall,
          ),
        if (agenda.overdue.isNotEmpty) ...[
          Text(
            '${agenda.overdue.length} overdue',
            key: const Key('home-overdue'),
            style: t.labelLarge?.copyWith(color: context.colors.danger),
          ),
          for (final i in agenda.overdue.take(3))
            TaskTile(item: i, dense: true, showDate: true, onOpen: openPlanner),
          const SizedBox(height: Space.s8),
        ],
        for (final e in events)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.s4),
            child: Row(
              children: [
                const Icon(Icons.event, size: 18),
                const SizedBox(width: Space.s8),
                Expanded(
                  child: Text(
                    e.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  e.allDay || e.start == null ? 'All day' : timeLabel(e.start!),
                  style: t.bodySmall,
                ),
              ],
            ),
          ),
        for (final i in shown) TaskTile(item: i, dense: true, onOpen: openPlanner),
        if (agenda.tasks.length > _max)
          TextButton(
            onPressed: openPlanner,
            child: Text('${agenda.tasks.length - _max} more'),
          ),
        if (agenda.tasks.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: Space.s4),
            child: Text(
              '$done of ${agenda.tasks.length} done',
              key: const Key('home-progress'),
              style: t.bodySmall,
            ),
          ),
        const SizedBox(height: Space.s12),
        const _QuickAdd(),
      ],
    );
  }
}

class _UpcomingCard extends StatelessWidget {
  const _UpcomingCard({required this.items});
  final List<({DateTime day, AgendaItem item})> items;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return _Card(
      title: 'Coming up',
      children: [
        for (final e in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.s4),
            child: Row(
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 64),
                  child: Text(
                    '${weekdayShort(e.day.weekday)} ${e.day.day}',
                    style: t.labelLarge,
                  ),
                ),
                const SizedBox(width: Space.s8),
                Icon(
                  e.item.kind == ItemKind.event
                      ? Icons.event
                      : Icons.radio_button_unchecked,
                  size: 16,
                ),
                const SizedBox(width: Space.s8),
                Expanded(
                  child: Text(
                    e.item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (e.item.hasTime && e.item.start != null)
                  Text(timeLabel(e.item.start!), style: t.bodySmall),
              ],
            ),
          ),
      ],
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
