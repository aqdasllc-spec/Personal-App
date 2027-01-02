import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../design_system/tokens.dart';
import '../application/vault_controller.dart';
import '../domain/paper.dart';
import 'vault_gate.dart';
import 'vault_style.dart';

void openPaper(BuildContext c, Paper p) => c.push('${Routes.vault}/paper/${p.id}');
void sharePaper(BuildContext c, Paper p) => c.push('${Routes.vault}/share?ids=${p.id}');
void addPaper(BuildContext c, {VaultSection? section, PaperKind? kind, String? replaces}) => c.push(
  Uri(path: '${Routes.vault}/add', queryParameters: {if (section != null) 'section': section.name, if (kind != null) 'kind': kind.name, 'replaces': ?replaces}).toString(),
);

/// The Vault tab.
class VaultPage extends StatelessWidget {
  const VaultPage({super.key});
  @override
  Widget build(BuildContext context) => VaultGate(builder: (_, v) => _VaultHome(v));
}

class _VaultHome extends ConsumerStatefulWidget {
  const _VaultHome(this.v);
  final VaultState v;
  @override
  ConsumerState<_VaultHome> createState() => _VaultHomeState();
}

class _VaultHomeState extends ConsumerState<_VaultHome> {
  final _q = TextEditingController();
  final _trayKey = GlobalKey();
  PaperStatus? _filter;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) ref.read(vaultSeenProvider.notifier).look();
    });
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _toggleDrawer(String d) {
    final open = widget.v.drawer == d;
    ref.read(vaultProvider.notifier).setDrawer(open ? null : d);
    if (open) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _trayKey.currentContext;
      if (c != null && c.mounted) Scrollable.ensureVisible(c, duration: Motion.slow, curve: Motion.curve, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
    });
  }

  @override
  Widget build(BuildContext context) {
    // a paper that was added or changed here has been seen here
    ref.listen(vaultAlertsProvider, (_, now) {
      if (now.hasValue && TickerMode.valuesOf(context).enabled) ref.read(vaultSeenProvider.notifier).look();
    });
    final v = widget.v, c = context.colors, today = ref.watch(vaultClockProvider)();
    final papers = v.active..sort((a, b) => byUrgency(a, b, today));
    final looking = _q.text.trim().isNotEmpty || _filter != null;
    return PopScope(
      // back closes the search first
      canPop: !looking,
      onPopInvokedWithResult: (did, _) {
        if (did) return;
        setState(() {
          _q.clear();
          _filter = null;
        });
      },
      child: Scaffold(
        backgroundColor: c.bg,
        floatingActionButton: looking || papers.isEmpty
            ? null
            : FloatingActionButton.extended(
                key: const Key('vault-add'),
                backgroundColor: c.accent,
                foregroundColor: c.onAccent,
                shape: const StadiumBorder(),
                onPressed: () => addPaper(context),
                icon: const Icon(Icons.add),
                label: const Text('Add a paper'),
              ),
        body: ListView(
          key: const Key('vault-list'),
          padding: EdgeInsets.zero,
          children: [
            _header(papers, today),
            Narrow(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (v.damaged > 0)
                      _Note('${v.damaged} ${v.damaged == 1 ? 'paper' : 'papers'} could not be opened. Restore your last vault backup in Vault settings to get ${v.damaged == 1 ? 'it' : 'them'} back.', status: PaperStatus.expired),
                    if (looking) ..._results(papers, today) else if (papers.isEmpty) _empty() else ..._home(papers, today),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(List<Paper> papers, DateTime today) {
    int n(PaperStatus s) => papers.where((p) => p.status(today) == s).length;
    final expired = n(PaperStatus.expired), soon = n(PaperStatus.soon);
    Widget round(Key key, IconData i, String tip, VoidCallback f) => IconButton(
      key: key,
      tooltip: tip,
      onPressed: f,
      style: IconButton.styleFrom(backgroundColor: VaultColors.pill, foregroundColor: VaultColors.cream, minimumSize: const Size(48, 48)),
      icon: Icon(i, size: 21),
    );
    Widget chip(String label, Color dot, bool on, VoidCallback f) => Semantics(
      selected: on,
      button: true,
      child: Material(
        color: on ? VaultColors.cream : VaultColors.pill,
        shape: StadiumBorder(side: BorderSide(color: on ? VaultColors.cream : VaultColors.pillEdge)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: f,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, size: 9, color: dot),
                  const SizedBox(width: 8),
                  Flexible(child: Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: on ? VaultColors.onCream : VaultColors.cream))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    void pick(PaperStatus? s) => setState(() {
      _filter = _filter == s ? null : s;
      _q.clear();
    });
    return Container(
      decoration: BoxDecoration(color: VaultColors.header(context), borderRadius: const BorderRadius.vertical(bottom: Radius.circular(22))),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Narrow(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Vault', style: vaultTitle(27, VaultColors.cream)),
                      Text('${papers.length} ${papers.length == 1 ? 'paper' : 'papers'}, only on this phone', style: TextStyle(fontSize: 14, color: VaultColors.creamMuted)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                round(const Key('vault-lock-now'), Icons.lock_outline, 'Lock now', ref.read(vaultProvider.notifier).lock),
                const SizedBox(width: 8),
                round(const Key('vault-settings'), Icons.settings_outlined, 'Vault settings', () => context.push('${Routes.vault}/settings')),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('vault-search'),
              controller: _q,
              onChanged: (_) => setState(() => _filter = null),
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              textInputAction: TextInputAction.search,
              style: const TextStyle(fontSize: 16, color: VaultColors.ink),
              cursorColor: AppPalette.active.light.accent,
              decoration: InputDecoration(
                filled: true,
                fillColor: Colors.white,
                hintText: 'Find by name or words',
                hintStyle: const TextStyle(color: Color(0xFF6F675B)),
                prefixIcon: Icon(Icons.search, color: AppPalette.active.light.accent),
                suffixIcon: _q.text.isEmpty ? null : IconButton(tooltip: 'Clear', icon: const Icon(Icons.close, color: VaultColors.ink), onPressed: () => setState(_q.clear)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: VaultColors.brass, width: 2)),
              ),
            ),
            if (papers.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (expired > 0) chip('Expired $expired', const Color(0xFFE8705C), _filter == PaperStatus.expired, () => pick(PaperStatus.expired)),
                  if (soon > 0) chip('Renew soon $soon', const Color(0xFFE9B13B), _filter == PaperStatus.soon, () => pick(PaperStatus.soon)),
                  chip(expired + soon == 0 ? 'Nothing to renew' : 'Fine ${papers.length - expired - soon}', const Color(0xFF5FB79C), _filter == PaperStatus.valid, () => pick(PaperStatus.valid)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _results(List<Paper> papers, DateTime today) {
    final hits = _filter == null
        ? searchPapers(papers, _q.text, today)
        : [
            for (final p in papers)
              if (_filter == PaperStatus.valid ? p.status(today).index >= PaperStatus.valid.index : p.status(today) == _filter) PaperHit(p),
          ];
    final c = context.colors;
    if (hits.isEmpty) {
      return [
        const SizedBox(height: 40),
        Icon(Icons.search_off, size: 40, color: c.textMuted),
        const SizedBox(height: 10),
        Text('Nothing found for “${_q.text.trim()}”', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text('Try part of the name, a word printed on the paper, or its number.', textAlign: TextAlign.center, style: TextStyle(color: c.textMuted)),
      ];
    }
    return [
      Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Text('${hits.length} ${hits.length == 1 ? 'paper' : 'papers'}${_filter == null ? ', best match first' : ''}', key: const Key('vault-hits'), style: TextStyle(color: c.textMuted)),
      ),
      VaultCard(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        children: [for (final h in hits) PaperRow(paper: h.paper, today: today, query: _q.text, inside: h.inside, onOpen: () => openPaper(context, h.paper), onShare: () => sharePaper(context, h.paper))],
      ),
    ];
  }

  Widget _empty() {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 28),
        Text('Start with the paper you are asked for most', textAlign: TextAlign.center, style: vaultTitle(20, context.colors.text)),
        const SizedBox(height: 6),
        Text('Scan it once. After that it is two taps away.', textAlign: TextAlign.center, style: t.bodyLarge!.copyWith(color: context.colors.textMuted)),
        const SizedBox(height: 18),
        for (final k in const [PaperKind.passport, PaperKind.nationalId, PaperKind.degree, PaperKind.cv])
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: OutlinedButton.icon(style: outlineButton(context), onPressed: () => addPaper(context, kind: k), icon: Icon(k.icon), label: Text('Add ${k == PaperKind.cv ? 'your CV' : 'a ${k.label.toLowerCase()}'}')),
          ),
        const SizedBox(height: 4),
        FilledButton.icon(key: const Key('vault-add'), style: bigButton(context), onPressed: () => addPaper(context), icon: const Icon(Icons.add), label: const Text('Add another paper')),
      ],
    );
  }

  List<Widget> _home(List<Paper> papers, DateTime today) {
    final ids = [for (final p in papers) if (p.section == VaultSection.id) p];
    final big = MediaQuery.textScalerOf(context).scale(1) > 1.7;
    TextButton link(Key key, String t, VoidCallback f) => TextButton(key: key, onPressed: f, child: Text(t));
    return [
      ..._renew(papers, today),
      VaultHeading('Your IDs', trailing: ids.length > 4 ? link(const Key('all-ids'), 'All ${ids.length}', () => context.push('${Routes.vault}/section/id')) : null),
      if (ids.isEmpty)
        OutlinedButton.icon(style: outlineButton(context), onPressed: () => addPaper(context, section: VaultSection.id), icon: const Icon(Icons.badge_outlined), label: const Text('Add an ID'))
      else
        _Grid(columns: big ? 1 : 2, gap: 10, children: [for (final p in ids.take(4)) _IdCard(p, today)]),
      VaultHeading('Drawers', trailing: papers.length > 1 ? link(const Key('send-several'), 'Send several', () => context.push('${Routes.vault}/several')) : null),
      _cabinet(papers, today, big),
      _packs(papers, today),
    ];
  }

  /// What has ended, and what ends soon, before everything else. With none there is nothing here.
  List<Widget> _renew(List<Paper> papers, DateTime today) {
    final due = [for (final p in papers) if (p.status(today) == PaperStatus.expired || p.status(today) == PaperStatus.soon) p];
    final last = widget.v.lastBackup, days = last == null ? null : today.difference(last).inDays;
    return [
      if (due.isNotEmpty) ...[
        const VaultHeading('To renew'),
        VaultCard(
          key: const Key('vault-renew'),
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          children: [
            for (final p in due.take(3)) PaperRow(paper: p, today: today, query: '', inside: null, onOpen: () => openPaper(context, p), onShare: () => sharePaper(context, p)),
            if (due.length > 3)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(key: const Key('vault-renew-all'), onPressed: () => setState(() => _filter = due[3].status(today)), child: Text('${due.length - 3} more')),
              ),
          ],
        ),
      ],
      if (days == null || days >= 14)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(key: const Key('vault-backup-due'), onPressed: () => context.push('${Routes.vault}/settings'), icon: const Icon(Icons.shield_outlined, size: 20), label: Text(days == null ? 'No vault backup yet' : 'Last vault backup $days days ago')),
        ),
    ];
  }

  Widget _cabinet(List<Paper> papers, DateTime today, bool big) {
    final drawers = <(String, String, List<Paper>)>[
      for (final s in VaultSection.values)
        if (s != VaultSection.id) (s.name, s.label, [for (final p in papers) if (p.section == s) p]),
      ('all', 'All papers', papers),
    ];
    final open = drawers.where((d) => d.$1 == widget.v.drawer).firstOrNull;
    return Container(
      decoration: BoxDecoration(color: VaultColors.wood, borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: _Grid(columns: big ? 1 : 2, gap: 9, children: [for (final d in drawers) _drawerLabel(d, open == d, today)]),
          ),
          if (open != null) KeyedSubtree(key: _trayKey, child: _tray(open, today)),
          Container(
            height: 34,
            decoration: BoxDecoration(color: VaultColors.woodLip, border: Border(top: BorderSide(color: VaultColors.woodEdge))),
            alignment: Alignment.center,
            child: Container(width: 42, height: 11, decoration: const BoxDecoration(color: VaultColors.brass, borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)))),
          ),
        ],
      ),
    );
  }

  Widget _drawerLabel((String, String, List<Paper>) d, bool open, DateTime today) {
    final (id, label, list) = d;
    final expired = list.where((p) => p.status(today) == PaperStatus.expired).length;
    final soon = list.where((p) => p.status(today) == PaperStatus.soon).length;
    final count = list.isEmpty ? 'Empty' : '${list.length} ${list.length == 1 ? 'paper' : 'papers'}';
    final warn = id == 'all' ? '' : (expired > 0 ? ', $expired expired' : (soon > 0 ? ', $soon soon' : ''));
    return Semantics(
      expanded: open,
      child: BrassLabel(
        key: Key('drawer-$id'),
        open: open,
        onTap: () => _toggleDrawer(id),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 7, 6, 7),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: const TextStyle(fontSize: 14.5, height: 1.25, fontWeight: FontWeight.w700, color: VaultColors.ink)),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: count),
                            if (warn.isNotEmpty) TextSpan(text: warn, style: TextStyle(fontWeight: FontWeight.w700, color: expired > 0 ? const Color(0xFF8C2A1A) : const Color(0xFF6B4A00))),
                          ],
                        ),
                        style: TextStyle(fontSize: 12.5, height: 1.35, color: open ? VaultColors.ink : VaultColors.inkMuted),
                      ),
                    ],
                  ),
                ),
                Icon(open ? Icons.expand_less : Icons.expand_more, size: 20, color: VaultColors.ink),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tray((String, String, List<Paper>) d, DateTime today) {
    final (id, label, list) = d;
    final section = id == 'all' ? null : VaultSection.of(id);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    const gold = Color(0xFFF0CB73);
    return Container(
      key: Key('tray-$id'),
      margin: const EdgeInsets.symmetric(horizontal: 8),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
      decoration: BoxDecoration(color: VaultColors.woodDeep, borderRadius: const BorderRadius.vertical(top: Radius.circular(8))),
      child: LayoutBuilder(
        builder: (context, box) {
          final cols = math.max(2, (box.maxWidth / (105 * math.max(1.0, scale))).floor());
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(label, style: vaultTitle(17, VaultColors.cream)),
                  if (list.isNotEmpty)
                    TextButton(
                      key: const Key('dates-and-list'),
                      style: TextButton.styleFrom(foregroundColor: gold, padding: EdgeInsets.zero),
                      onPressed: () => context.push('${Routes.vault}/section/$id'),
                      child: const Text('Dates and list'),
                    )
                  else
                    const SizedBox(height: 48),
                ],
              ),
              if (list.isNotEmpty)
                _Grid(
                  columns: cols,
                  gap: 10,
                  runGap: 12,
                  children: [
                    for (final p in list.take(12))
                      Semantics(
                        button: true,
                        label: '${p.name}, ${p.left(today)}',
                        excludeSemantics: true,
                        onTap: () => openPaper(context, p),
                        child: InkWell(
                          key: Key('tray-paper-${p.id}'),
                          onTap: () => openPaper(context, p),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(height: 92 * math.min(scale, 1.4), child: PaperThumb(paper: p, today: today, big: true)),
                              const SizedBox(height: 5),
                              Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.w600, color: VaultColors.cream)),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              if (list.length > 12)
                TextButton(style: TextButton.styleFrom(foregroundColor: gold), onPressed: () => context.push('${Routes.vault}/section/$id'), child: Text('See all ${list.length}')),
              if (list.isEmpty)
                OutlinedButton.icon(
                  key: const Key('tray-add'),
                  style: OutlinedButton.styleFrom(foregroundColor: VaultColors.cream, side: const BorderSide(color: VaultColors.brass), minimumSize: const Size(0, 48)),
                  onPressed: () => addPaper(context, section: section),
                  icon: const Icon(Icons.add),
                  label: Text('Add to $label'),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _packs(List<Paper> papers, DateTime today) {
    final c = context.colors, t = Theme.of(context).textTheme;
    return VaultCard(
      title: 'Ready to send',
      children: [
        for (final pack in PaperPack.values)
          () {
            final s = packState(pack, papers, today);
            return InkWell(
              key: Key('pack-${pack.name}'),
              onTap: () => context.push('${Routes.vault}/several?pack=${pack.name}'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Container(width: 40, height: 40, decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(10)), child: Icon(pack.icon, color: c.accent, size: 20)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(pack.label, style: t.titleMedium!.copyWith(fontSize: 15.5)),
                          Text(s.line, style: t.bodyMedium!.copyWith(fontSize: 13.5, color: s.ready ? c.accent : c.textMuted)),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              for (var i = 0; i < pack.kinds.length; i++)
                                Expanded(child: Container(height: 5, margin: const EdgeInsets.only(right: 3), decoration: BoxDecoration(color: i < s.papers.length ? c.accent : c.border, borderRadius: BorderRadius.circular(3)))),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(Icons.chevron_right, color: c.textMuted),
                  ],
                ),
              ),
            );
          }(),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text, {required this.status});
  final String text;
  final PaperStatus status;
  @override
  Widget build(BuildContext context) {
    final look = StatusLook.of(context, status);
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: look.bg, borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(look.icon, color: look.fg), const SizedBox(width: 10), Expanded(child: Text(text, style: TextStyle(color: look.fg)))]),
    );
  }
}

/// Rows of equal width whose cells share the tallest one's height.
class _Grid extends StatelessWidget {
  const _Grid({required this.columns, required this.gap, required this.children, this.runGap});
  final int columns;
  final double gap;
  final double? runGap;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var r = 0; r < children.length; r += columns) ...[
        if (r > 0) SizedBox(height: runGap ?? gap),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = r; i < r + columns; i++) ...[
                if (i > r) SizedBox(width: gap),
                Expanded(child: i < children.length ? children[i] : const SizedBox()),
              ],
            ],
          ),
        ),
      ],
    ],
  );
}

class _IdCard extends StatelessWidget {
  const _IdCard(this.paper, this.today);
  final Paper paper;
  final DateTime today;

  static const _extra = [Color(0xFF5B4A9C), Color(0xFF3F6212), Color(0xFF7A3E12)];
  Color get _color => switch (paper.kind) {
    PaperKind.passport => const Color(0xFF1F6B57),
    PaperKind.nationalId => const Color(0xFF8A5A12),
    PaperKind.licence => const Color(0xFF2B5C8A),
    PaperKind.domicile => const Color(0xFF8A3B4A),
    _ => _extra[paper.name.length % _extra.length],
  };

  @override
  Widget build(BuildContext context) {
    final st = paper.status(today), urgent = st == PaperStatus.expired || st == PaperStatus.soon, look = StatusLook.of(context, st);
    final e = paper.expires;
    final far = e != null && daysBetween(today, e) > 730;
    return Material(
      color: _color,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('id-${paper.id}'),
        onTap: () => openPaper(context, paper),
        child: CustomPaint(
          painter: const _RingPainter(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 116),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Padding(padding: const EdgeInsets.only(left: 13), child: Icon(paper.kind.icon, color: Colors.white, size: 22)),
                    const Spacer(),
                    IconButton(key: Key('id-share-${paper.id}'), tooltip: 'Share ${paper.name}', onPressed: () => sharePaper(context, paper), icon: const Icon(Icons.ios_share, color: Colors.white, size: 20)),
                  ],
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.fromLTRB(13, 0, 10, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(paper.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15.5, height: 1.25, fontWeight: FontWeight.w700, color: Colors.white)),
                      const SizedBox(height: 3),
                      Container(
                        padding: urgent ? const EdgeInsets.symmetric(horizontal: 6, vertical: 1) : EdgeInsets.zero,
                        decoration: urgent ? BoxDecoration(color: look.bg, borderRadius: BorderRadius.circular(5)) : null,
                        child: Text(
                          far ? 'Valid until ${e.year}' : paper.left(today),
                          style: TextStyle(fontSize: 13, height: 1.35, fontWeight: urgent ? FontWeight.w700 : FontWeight.w500, color: urgent ? look.fg : Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The fine interlaced rings printed on official papers.
class _RingPainter extends CustomPainter {
  const _RingPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..color = Colors.white.withValues(alpha: .2);
    final o = Offset(size.width * .8, size.height * .48);
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi / 6;
      canvas.drawOval(Rect.fromCenter(center: o + Offset(math.cos(a), math.sin(a)) * 24, width: 82, height: 82), p);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => false;
}
