import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../design_system/tokens.dart';
import '../application/vault_controller.dart';
import '../data/copy_maker.dart';
import '../domain/paper.dart';
import 'vault_gate.dart';
import 'vault_page.dart';
import 'vault_style.dart';

/// Every paper of a drawer with its dates: what needs action first.
class VaultSectionPage extends StatelessWidget {
  const VaultSectionPage({super.key, required this.section});

  /// A [VaultSection] name, or 'all'.
  final String section;
  @override
  Widget build(BuildContext context) => VaultGate(builder: (c, v) => _Section(section == 'all' ? null : VaultSection.of(section), v));
}

class _Section extends ConsumerWidget {
  const _Section(this.section, this.v);
  final VaultSection? section;
  final VaultState v;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(vaultClockProvider)(), c = context.colors;
    final papers = [for (final p in v.active) if (section == null || p.section == section) p]..sort((a, b) => byUrgency(a, b, today));
    List<Paper> of(PaperStatus s) => [for (final p in papers) if (p.status(today) == s) p];
    final action = [...of(PaperStatus.expired), ...of(PaperStatus.soon)], valid = of(PaperStatus.valid), none = of(PaperStatus.noExpiry);
    Widget plain(Paper p) => PaperRow(paper: p, today: today, thumb: false, onOpen: () => openPaper(context, p), onShare: () => sharePaper(context, p));
    return Scaffold(
      appBar: AppBar(
        backgroundColor: VaultColors.wood,
        surfaceTintColor: Colors.transparent,
        foregroundColor: VaultColors.cream,
        centerTitle: true,
        toolbarHeight: 60 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.7),
        title: BrassLabel(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(section?.label ?? 'All papers', maxLines: 1, overflow: TextOverflow.ellipsis, style: vaultTitle(17, VaultColors.ink)),
                Text('${papers.length} ${papers.length == 1 ? 'paper' : 'papers'}', style: const TextStyle(fontSize: 12, color: VaultColors.inkMuted)),
              ],
            ),
          ),
        ),
        actions: [IconButton(key: const Key('section-add'), tooltip: 'Add a paper', icon: const Icon(Icons.add), onPressed: () => addPaper(context, section: section))],
      ),
      body: Narrow(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            if (papers.isEmpty) Padding(padding: const EdgeInsets.all(40), child: Text('This drawer is empty.', textAlign: TextAlign.center, style: TextStyle(color: c.textMuted))),
            if (action.isNotEmpty) const VaultHeading('Needs action'),
            for (final p in action) _ActionBox(p, today),
            if (valid.isNotEmpty) VaultCard(title: 'Valid', children: [for (final p in valid) plain(p)]),
            if (none.isNotEmpty) VaultCard(title: 'No expiry', children: [for (final p in none) plain(p)]),
          ],
        ),
      ),
    );
  }
}

class _ActionBox extends StatelessWidget {
  const _ActionBox(this.paper, this.today);
  final Paper paper;
  final DateTime today;
  @override
  Widget build(BuildContext context) {
    final st = paper.status(today), look = StatusLook.of(context, st), c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: look.bg,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('paper-${paper.id}'),
          onTap: () => openPaper(context, paper),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(look.icon, color: look.fg, size: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(paper.left(today), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: look.fg)),
                          Text(paper.name, style: Theme.of(context).textTheme.titleMedium),
                          Text('${st == PaperStatus.expired ? 'Ended' : 'Ends'} ${longDate(paper.expires!)}', style: TextStyle(fontSize: 13.5, color: c.text)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        key: Key('renew-${paper.id}'),
                        style: FilledButton.styleFrom(backgroundColor: c.surface, foregroundColor: c.text, shape: const StadiumBorder(), minimumSize: const Size(0, 48)),
                        onPressed: () => addPaper(context, kind: paper.kind, section: paper.section, replaces: paper.id),
                        child: const Text('Add the new one'),
                      ),
                    ),
                    IconButton(tooltip: 'Share ${paper.name}', onPressed: () => sharePaper(context, paper), icon: Icon(Icons.ios_share, color: look.fg)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A page of a paper, drawn from the encrypted file when it is needed.
class PageImageView extends ConsumerStatefulWidget {
  const PageImageView({super.key, required this.paper, required this.index, this.width = 1100, this.covers = const [], this.words = '', this.fit = BoxFit.contain, this.onSize});
  final Paper paper;
  final int index, width;
  final List<Cover> covers;
  final String words;
  final BoxFit fit;
  final void Function(double aspect)? onSize;
  @override
  ConsumerState<PageImageView> createState() => _PageImageViewState();
}

class _PageImageViewState extends ConsumerState<PageImageView> {
  PagePicture? _pic;
  bool _failed = false;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PageImageView old) {
    super.didUpdateWidget(old);
    if (old.paper.id != widget.paper.id || old.index != widget.index || old.words != widget.words || !identical(old.covers, widget.covers) && old.covers.join() != widget.covers.join()) _load();
  }

  Future<void> _load() async {
    final run = ++_run;
    PagePicture? p;
    try {
      p = await ref.read(vaultProvider.notifier).page(widget.paper, widget.index, width: widget.width, covers: widget.covers, words: widget.words);
    } catch (_) {}
    if (!mounted || run != _run) return;
    setState(() {
      _pic = p ?? _pic;
      _failed = p == null;
    });
    if (p != null) widget.onSize?.call(p.aspect);
  }

  @override
  Widget build(BuildContext context) {
    final p = _pic;
    if (_failed) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('This page could not be shown.', style: TextStyle(color: context.colors.danger))));
    if (p == null) return const Center(child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.4)));
    return Image.memory(p.jpeg, fit: widget.fit, gaplessPlayback: true, semanticLabel: '${widget.paper.name}, page ${widget.index + 1}');
  }
}

class PaperPage extends StatelessWidget {
  const PaperPage({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context) => VaultGate(
    builder: (c, v) {
      final p = v.paper(id);
      return p == null ? const VaultScaffold(title: 'Paper', children: [Padding(padding: EdgeInsets.all(40), child: Text('This paper is no longer in the vault.', textAlign: TextAlign.center))]) : _Paper(p);
    },
  );
}

class _Paper extends ConsumerStatefulWidget {
  const _Paper(this.p);
  final Paper p;
  @override
  ConsumerState<_Paper> createState() => _PaperState();
}

class _PaperState extends ConsumerState<_Paper> {
  bool _number = false;

  void _full(int page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => VaultGate(builder: (_, _) => _FullPage(widget.p, page))));

  Future<void> _delete() async {
    final p = widget.p, look = StatusLook.of(context, PaperStatus.expired);
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Delete ${p.name}?'),
        content: const Text('It stays in the vault bin for 30 days. After that nobody can get it back.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Keep it')),
          FilledButton(key: const Key('paper-delete-yes'), style: FilledButton.styleFrom(backgroundColor: look.fg, foregroundColor: look.bg), onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final v = ref.read(vaultProvider.notifier), messenger = ScaffoldMessenger.of(context);
    await v.toBin(p);
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text('${p.name} is in the vault bin.'), action: SnackBarAction(label: 'Undo', onPressed: () => v.bringBack(p))));
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p, today = ref.watch(vaultClockProvider)(), c = context.colors, t = Theme.of(context).textTheme;
    final st = p.status(today), look = StatusLook.of(context, st), n = p.number;
    final urgent = st == PaperStatus.expired || st == PaperStatus.soon;
    final last = p.shares.lastOrNull;
    Widget fact(String label, String value, {Widget? trailing}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: t.bodyMedium!.copyWith(fontSize: 13, color: c.textMuted)), Text(value, style: t.bodyLarge)])),
          ?trailing,
        ],
      ),
    );
    return VaultScaffold(
      title: p.name,
      actions: [
        PopupMenuButton<String>(
          key: const Key('paper-menu'),
          tooltip: 'More',
          onSelected: (x) async {
            final v = ref.read(vaultProvider.notifier);
            switch (x) {
              case 'edit':
                context.push('${Routes.vault}/edit/${p.id}');
              case 'archive':
                await v.update(p.copyWith(archivedAt: () => p.archivedAt == null ? DateTime.now() : null));
              case 'back':
                await v.bringBack(p);
              case 'delete':
                await _delete();
            }
          },
          itemBuilder: (_) => [
            if (p.deletedAt == null) const PopupMenuItem(value: 'edit', child: Text('Change details')),
            if (p.deletedAt == null) PopupMenuItem(value: 'archive', child: Text(p.archivedAt == null ? 'Move to the archive' : 'Take out of the archive')),
            if (p.deletedAt != null) const PopupMenuItem(value: 'back', child: Text('Put back')) else const PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
      ],
      bottom: p.deletedAt != null
          ? null
          : FilledButton.icon(key: const Key('paper-share'), style: bigButton(context), onPressed: () => sharePaper(context, p), icon: const Icon(Icons.ios_share, size: 20), label: const Text('Share a copy')),
      children: [
        SizedBox(
          height: 240,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: p.pageCount,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) => LayoutBuilder(
              builder: (context, box) => Semantics(
                button: true,
                label: 'Open page ${i + 1} of ${p.pageCount} full screen',
                excludeSemantics: true,
                onTap: () => _full(i),
                child: InkWell(
                  key: Key('page-$i'),
                  onTap: () => _full(i),
                  child: Container(
                    width: p.pageCount == 1 ? MediaQuery.sizeOf(context).width.clamp(0, 720) - 32 : 190,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: c.surface, border: Border.all(color: c.border), borderRadius: BorderRadius.circular(12)),
                    child: PageImageView(paper: p, index: i),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (!p.active)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              p.deletedAt != null ? 'In the vault bin. It is deleted for good after 30 days.' : 'In the archive: kept, but it does not remind you.',
              style: TextStyle(color: c.textMuted, fontWeight: FontWeight.w600),
            ),
          )
        else if (urgent) ...[
          const SizedBox(height: 14),
          Container(
            key: const Key('paper-status'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: look.bg, borderRadius: BorderRadius.circular(16)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(look.icon, color: look.fg),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.left(today), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: look.fg)),
                      Text('${st == PaperStatus.expired ? 'Ended' : 'Ends'} ${longDate(p.expires!)}', style: TextStyle(color: look.fg)),
                      if (p.kind == PaperKind.passport && st == PaperStatus.soon) Text('Many countries want six months left when you travel.', style: TextStyle(color: look.fg)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton(key: const Key('paper-renew'), style: outlineButton(context), onPressed: () => addPaper(context, kind: p.kind, section: p.section, replaces: p.id), child: const Text('Add the new one')),
        ],
        VaultCard(
          children: [
            if (!urgent || !p.active) fact('Ends', p.expires == null ? 'No expiry' : '${longDate(p.expires!)}, ${p.left(today).toLowerCase()}'),
            fact('Drawer', p.section.label),
            if (n.isNotEmpty)
              fact('Number', _number ? n : '•••••• ${n.length > 5 ? n.substring(n.length - 3) : ''}', trailing: TextButton(key: const Key('paper-number'), onPressed: () => setState(() => _number = !_number), child: Text(_number ? 'Hide' : 'Show'))),
            if (p.expires != null && p.active) fact('Reminders', st == PaperStatus.expired ? 'The Vault icon stays red until you replace or archive it' : p.kind.leadLabel),
            fact('Last shared', last == null ? 'Never' : '${longDate(last.at)}, ${last.purpose}'),
          ],
        ),
      ],
    );
  }
}

class _FullPage extends StatelessWidget {
  const _FullPage(this.paper, this.start);
  final Paper paper;
  final int start;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text(paper.name)),
    body: PageView.builder(
      controller: PageController(initialPage: start),
      itemCount: paper.pageCount,
      itemBuilder: (_, i) => InteractiveViewer(maxScale: 6, child: Center(child: PageImageView(paper: paper, index: i, width: 2000))),
    ),
  );
}
