import 'dart:async';

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../design_system/tokens.dart';
import '../../library/application/export_notes.dart' show shareFileProvider;
import '../application/vault_controller.dart';
import '../data/copy_maker.dart';
import '../domain/paper.dart';
import 'paper_pages.dart';
import 'vault_gate.dart';
import 'vault_page.dart';
import 'vault_style.dart';

class SharePage extends StatelessWidget {
  const SharePage({super.key, required this.ids, this.purpose});
  final List<String> ids;
  final SharePurpose? purpose;
  @override
  Widget build(BuildContext context) => VaultGate(
    builder: (_, v) {
      final papers = [for (final i in ids) ?v.paper(i)];
      return papers.isEmpty ? const VaultScaffold(title: 'Share a copy', children: [Padding(padding: EdgeInsets.all(40), child: Text('This paper is no longer in the vault.', textAlign: TextAlign.center))]) : _Share(papers, purpose);
    },
  );
}

class _Share extends ConsumerStatefulWidget {
  const _Share(this.papers, this.purpose);
  final List<Paper> papers;
  final SharePurpose? purpose;
  @override
  ConsumerState<_Share> createState() => _ShareState();
}

class _ShareState extends ConsumerState<_Share> {
  SharePurpose? _purpose;
  final _words = TextEditingController(), _pass = TextEditingController();
  bool _mark = false, _hide = false, _lock = false, _covering = false, _busy = false;
  String _shownWords = '';
  Timer? _debounce;
  String? _error, _progress;
  int _at = 0;
  final _aspect = <int, double>{};

  /// Boxes drawn by hand: paper id -> covers.
  final _hand = <String, List<Cover>>{};
  Offset? _from, _to;

  late final _pages = [for (final p in widget.papers) for (var i = 0; i < p.pageCount; i++) (p, i)];

  @override
  void initState() {
    super.initState();
    if (widget.purpose != null) _choose(widget.purpose!);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _words.dispose();
    _pass.dispose();
    super.dispose();
  }

  void _choose(SharePurpose p) {
    _purpose = p;
    _mark = p.mark;
    _hide = p.hide;
    _lock = p.password;
    _words.text = p.words;
    _shownWords = _stamp;
    _error = null;
  }

  /// The words with today's date, so an old copy can be told from a new one.
  String get _stamp => !_mark || _words.text.trim().isEmpty ? '' : '${_words.text.trim()}, ${longDate(ref.read(vaultClockProvider)())}';

  void _wordsChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _shownWords = _stamp);
    });
  }

  List<Cover> _covers(Paper p) => [if (_hide) ...numberCovers(p), ...?_hand[p.id]];

  /// Papers that show a number Auraaq could not find on the page, so the switch alone would hide nothing.
  List<Paper> get _uncovered => !_hide ? const [] : [for (final p in widget.papers) if ((p.number.isNotEmpty || p.section == VaultSection.id && p.kind.look == PaperLook.card) && _covers(p).isEmpty) p];

  Future<void> _send() async {
    if (_busy) return;
    final un = _uncovered;
    String? err;
    if (un.isNotEmpty) {
      err = 'Auraaq could not find the number on ${un.map((p) => p.name).join(', ')}. Cover it by hand on the picture above, or switch off “Black out the number”.';
    } else if (_lock && _pass.text.length < 6) {
      err = 'Choose a password of at least 6 characters.';
    }
    setState(() => _error = err);
    if (err != null) return;
    setState(() => _busy = true);
    final v = ref.read(vaultProvider.notifier);
    try {
      final file = await v.makeCopy(
        widget.papers,
        words: _stamp,
        covers: {for (final p in widget.papers) p.id: _covers(p)},
        password: _lock ? _pass.text : '',
        onProgress: (d, n) {
          if (mounted && n > 1) setState(() => _progress = 'Making page $d of $n');
        },
      );
      // the name of the file is what the other person sees; the subject says no more than that
      final sent = await v.outside(() => ref.read(shareFileProvider)(file, file.uri.pathSegments.last));
      if (sent) await v.noteShared(widget.papers, _purpose!.note);
      if (!mounted) return;
      if (sent) {
        final m = ScaffoldMessenger.of(context);
        Navigator.of(context).pop();
        m.showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text(_lock ? 'Copy handed over. Send the password in a separate message.' : 'Copy handed over.')));
      } else {
        vaultSay(context, 'Nothing was sent.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e is StateError ? e.message : 'The copy could not be made. Nothing was sent.');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  Widget _preview() {
    final c = context.colors;
    final (paper, index) = _pages[_at];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.all(8),
          height: 300,
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: _covering ? c.accent : c.border, width: _covering ? 2 : 1)),
          child: Center(
            child: AspectRatio(
              aspectRatio: _aspect[_at] ?? 1.4,
              child: LayoutBuilder(
                builder: (context, box) {
                  final size = box.biggest;
                  Offset clamp(Offset o) => Offset(o.dx.clamp(0, size.width), o.dy.clamp(0, size.height));
                  final view = PageImageView(
                    key: ValueKey('preview-$_at'),
                    paper: paper,
                    index: index,
                    width: 900,
                    covers: _covers(paper),
                    words: _shownWords,
                    fit: BoxFit.fill,
                    onSize: (a) {
                      if (mounted && _aspect[_at] != a) setState(() => _aspect[_at] = a);
                    },
                  );
                  if (!_covering) return view;
                  return GestureDetector(
                    key: const Key('cover-area'),
                    behavior: HitTestBehavior.opaque,
                    // the box starts exactly where the finger went down
                    dragStartBehavior: DragStartBehavior.down,
                    onPanStart: (d) => setState(() => _from = _to = clamp(d.localPosition)),
                    onPanUpdate: (d) => setState(() => _to = clamp(d.localPosition)),
                    onPanEnd: (_) {
                      final r = Rect.fromPoints(_from!, _to!);
                      setState(() {
                        if (r.width > 6 && r.height > 4) {
                          (_hand[paper.id] ??= []).add((page: index, l: r.left / size.width, t: r.top / size.height, r: r.right / size.width, b: r.bottom / size.height));
                          _error = null;
                        }
                        _from = _to = null;
                      });
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        view,
                        if (_from != null) Positioned.fromRect(rect: Rect.fromPoints(_from!, _to!), child: const ColoredBox(color: Color(0xCC000000))),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (_pages.length > 1)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(tooltip: 'Previous page', onPressed: _at == 0 ? null : () => setState(() => _at--), icon: const Icon(Icons.chevron_left)),
                  Text('${_at + 1} of ${_pages.length}'),
                  IconButton(key: const Key('preview-next'), tooltip: 'Next page', onPressed: _at == _pages.length - 1 ? null : () => setState(() => _at++), icon: const Icon(Icons.chevron_right)),
                ],
              ),
            TextButton.icon(
              key: const Key('cover-by-hand'),
              onPressed: () => setState(() => _covering = !_covering),
              icon: Icon(_covering ? Icons.check : Icons.format_color_fill, size: 18),
              label: Text(_covering ? 'Done covering' : 'Cover something'),
            ),
            if (_hand[paper.id]?.isNotEmpty ?? false) TextButton.icon(key: const Key('cover-undo'), onPressed: () => setState(() => _hand[paper.id]!.removeLast()), icon: const Icon(Icons.undo, size: 18), label: const Text('Undo')),
          ],
        ),
        if (_covering) Text('Drag across anything the other person should not see. It is removed from the copy, not just hidden.', style: TextStyle(color: c.textMuted)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, t = Theme.of(context).textTheme, today = ref.watch(vaultClockProvider)();
    final expired = [for (final p in widget.papers) if (p.status(today) == PaperStatus.expired) p.name];
    final p = _purpose;
    Widget toggle(Key key, String title, String sub, bool v, ValueChanged<bool> f) => SwitchListTile(key: key, contentPadding: EdgeInsets.zero, title: Text(title, style: t.titleMedium), subtitle: Text(sub), value: v, onChanged: f);
    return VaultScaffold(
      title: 'Share a copy',
      // while covering, a drag draws on the picture and does not move the page
      physics: _covering ? const NeverScrollableScrollPhysics() : null,
      bottom: p == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(_error!, key: const Key('share-error'), style: TextStyle(color: c.danger, fontWeight: FontWeight.w600))),
                FilledButton.icon(
                  key: const Key('share-send'),
                  style: bigButton(context),
                  onPressed: _busy ? null : _send,
                  icon: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)) : const Icon(Icons.ios_share, size: 20),
                  label: Text(_progress ?? 'Share copy'),
                ),
              ],
            ),
      children: [
        Text(widget.papers.length == 1 ? widget.papers.single.name : '${widget.papers.length} papers, as one PDF: ${widget.papers.map((p) => p.name).join(', ')}', style: t.bodyLarge!.copyWith(color: c.textMuted)),
        if (expired.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${expired.join(', ')} ${expired.length == 1 ? 'has' : 'have'} expired. The other side may not accept ${expired.length == 1 ? 'it' : 'them'}.', style: TextStyle(color: c.danger, fontWeight: FontWeight.w600)),
          ),
        const VaultHeading('What is it for?'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final x in SharePurpose.values)
              ChoiceChip(
                key: Key('purpose-${x.name}'),
                label: Text(x.label),
                selected: p == x,
                showCheckmark: false,
                selectedColor: VaultColors.header(context),
                labelStyle: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: p == x ? VaultColors.cream : c.text),
                shape: StadiumBorder(side: BorderSide(color: p == x ? VaultColors.brass : c.textMuted)),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                onSelected: (_) => setState(() => _choose(x)),
              ),
          ],
        ),
        if (p == null)
          Padding(padding: const EdgeInsets.only(top: 16), child: Text('This decides what is written on the copy and what is hidden. You can change both.', style: TextStyle(color: c.textMuted)))
        else ...[
          _preview(),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.verified_user_outlined, size: 20, color: c.accent),
              const SizedBox(width: 10),
              Expanded(child: Text(_hide == p.hide ? p.why : (_hide ? 'Number hidden.' : 'Number shown.'), style: t.bodyMedium)),
            ],
          ),
          VaultCard(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  toggle(const Key('share-mark'), 'Write the purpose across it', 'So it cannot be reused for something else', _mark, (v) => setState(() => (_mark = v, _shownWords = _stamp))),
                  if (_mark)
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 10),
                      child: TextField(key: const Key('share-words'), controller: _words, maxLength: 60, onChanged: (_) => _wordsChanged(), decoration: const InputDecoration(labelText: 'Words on the copy', helperText: "Today's date is added", counterText: '')),
                    ),
                ],
              ),
              toggle(const Key('share-hide'), 'Black out the number', 'It cannot be uncovered in the copy', _hide, (v) => setState(() => (_hide = v, _error = null))),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  toggle(const Key('share-lock'), 'Ask for a password', 'You send the password separately', _lock, (v) => setState(() => (_lock = v, _error = null))),
                  if (_lock)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: TextField(key: const Key('share-pass'), controller: _pass, autocorrect: false, enableSuggestions: false, enableIMEPersonalizedLearning: false, decoration: const InputDecoration(labelText: 'Password for this copy', helperText: 'Not your vault passphrase')),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text('A sent copy cannot be taken back. Auraaq notes the purpose and date, but cannot see who you pick.', style: t.bodyMedium!.copyWith(color: c.textMuted)),
        ],
      ],
    );
  }
}

/// Choose papers to send as one PDF, or open a pack with its papers chosen.
class SeveralPage extends StatelessWidget {
  const SeveralPage({super.key, this.pack});
  final PaperPack? pack;
  @override
  Widget build(BuildContext context) => VaultGate(builder: (_, v) => _Several(v, pack));
}

class _Several extends ConsumerStatefulWidget {
  const _Several(this.v, this.pack);
  final VaultState v;
  final PaperPack? pack;
  @override
  ConsumerState<_Several> createState() => _SeveralState();
}

class _SeveralState extends ConsumerState<_Several> {
  late final Set<String> _on;

  @override
  void initState() {
    super.initState();
    final pack = widget.pack, today = ref.read(vaultClockProvider)();
    _on = {if (pack != null) for (final p in packState(pack, widget.v.active, today).papers) p.id};
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, t = Theme.of(context).textTheme, today = ref.watch(vaultClockProvider)(), pack = widget.pack;
    final state = pack == null ? null : packState(pack, widget.v.active, today);
    final papers = [...widget.v.active]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    int rank(Paper p) => pack == null || !pack.kinds.contains(p.kind) ? 99 : pack.kinds.indexOf(p.kind);
    // a pack's own papers first, in the order they are usually asked for
    if (pack != null) papers.sort((a, b) => rank(a) != rank(b) ? rank(a).compareTo(rank(b)) : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final chosen = [for (final p in papers) if (_on.contains(p.id)) p.id];
    return VaultScaffold(
      title: pack?.label ?? 'Send several',
      bottom: FilledButton(
        key: const Key('several-next'),
        style: bigButton(context),
        onPressed: chosen.isEmpty
            ? null
            : () => context.push('${Routes.vault}/share?ids=${chosen.join(',')}${switch (pack) {
                PaperPack.job => '&for=job',
                PaperPack.visa => '&for=visa',
                PaperPack.university => '&for=university',
                null => '',
              }}'),
        child: Text(chosen.isEmpty ? 'Choose papers' : 'Continue with ${chosen.length}'),
      ),
      children: [
        Text('They go as one PDF, in this order.', style: TextStyle(color: c.textMuted)),
        if (state != null && !state.ready)
          VaultCard(
            title: 'Still needed',
            children: [
              for (final p in state.expired)
                ListTile(contentPadding: EdgeInsets.zero, leading: Icon(p.kind.icon), title: Text(p.name), subtitle: Text(p.left(today)), trailing: TextButton(onPressed: () => addPaper(context, kind: p.kind, section: p.section, replaces: p.id), child: const Text('Renew'))),
              for (final k in state.missing)
                ListTile(contentPadding: EdgeInsets.zero, leading: Icon(k.icon), title: Text(k.label), trailing: TextButton(key: Key('need-${k.name}'), onPressed: () => addPaper(context, kind: k), child: const Text('Add'))),
            ],
          ),
        VaultCard(
          children: [
            for (final p in papers)
              CheckboxListTile(
                key: Key('pick-${p.id}'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _on.contains(p.id),
                title: Text(p.name, style: t.titleMedium),
                subtitle: Text('${p.left(today)}, ${p.section.label}', style: TextStyle(color: p.status(today) == PaperStatus.expired ? c.danger : c.textMuted)),
                onChanged: (v) => setState(() => v! ? _on.add(p.id) : _on.remove(p.id)),
              ),
          ],
        ),
      ],
    );
  }
}
