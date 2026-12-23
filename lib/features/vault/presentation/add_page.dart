import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../design_system/tokens.dart';
import '../application/vault_controller.dart';
import '../data/vault_ports.dart';
import '../domain/paper.dart';
import 'vault_gate.dart';
import 'vault_style.dart';

/// Scan, pick or photograph a paper, then check what was read from it.
class AddPaperPage extends StatelessWidget {
  const AddPaperPage({super.key, this.section, this.kind, this.replaces});
  final VaultSection? section;
  final PaperKind? kind;
  final String? replaces;
  @override
  Widget build(BuildContext context) => VaultGate(builder: (_, v) => _Add(v, section, kind, replaces));
}

class _Add extends ConsumerStatefulWidget {
  const _Add(this.v, this.section, this.kind, this.replaces);
  final VaultState v;
  final VaultSection? section;
  final PaperKind? kind;
  final String? replaces;
  @override
  ConsumerState<_Add> createState() => _AddState();
}

class _AddState extends ConsumerState<_Add> {
  late PaperKind? _kind = widget.kind;
  PaperDraft? _draft;
  bool _busy = false;
  String? _error;

  Future<void> _get(Future<List<Incoming>> Function() source) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final v = ref.read(vaultProvider.notifier);
    try {
      final got = await v.outside(source);
      if (got.isEmpty) return;
      final d = await v.read(got);
      if (!mounted) return;
      setState(() {
        if (d == null) {
          _error = 'That could not be opened. If it is a PDF with a password, save a copy without the password first.';
        } else {
          _draft = d;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'That did not work. Try again, or add it another way.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final old = widget.replaces == null ? null : widget.v.paper(widget.replaces!);
    final d = _draft;
    if (d != null) {
      return PaperForm(
        title: 'Check the details',
        draft: d,
        name: old?.name ?? (_kind != null && _kind != PaperKind.other ? _kind!.label : d.suggestedName),
        kind: _kind,
        section: widget.section ?? _kind?.section,
        old: old,
      );
    }
    final src = ref.watch(paperSourceProvider), c = context.colors, t = Theme.of(context).textTheme;
    Widget way(Key key, IconData i, String label, bool main, Future<List<Incoming>> Function() f) => Expanded(
      child: Material(
        color: main ? c.accent : c.surface2,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: key,
          onTap: _busy ? null : () => _get(f),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 4),
            child: Column(children: [Icon(i, size: 28, color: main ? c.onAccent : c.text), const SizedBox(height: 8), Text(label, textAlign: TextAlign.center, style: t.titleMedium!.copyWith(color: main ? c.onAccent : c.text))]),
          ),
        ),
      ),
    );
    final have = {for (final p in widget.v.active) p.kind};
    const useful = [PaperKind.passport, PaperKind.nationalId, PaperKind.photo, PaperKind.signature, PaperKind.degree, PaperKind.cv, PaperKind.bank, PaperKind.birth, PaperKind.experience, PaperKind.vaccination, PaperKind.vehicle, PaperKind.licence];
    final missed = [for (final k in useful) if (!have.contains(k)) k].take(5).toList();
    String why(PaperKind k) {
      final packs = [for (final p in PaperPack.values) if (p.kinds.contains(k)) p.label.toLowerCase()];
      return packs.isEmpty ? k.section.label : 'Asked for with: ${packs.join(', ')}';
    }

    return VaultScaffold(
      title: old != null ? 'New ${old.name}' : (_kind == null ? 'Add a paper' : 'Add: ${_kind!.label}'),
      children: [
        Row(
          children: [
            if (src.canScan) ...[way(const Key('add-scan'), Icons.document_scanner_outlined, 'Scan', true, src.scan), const SizedBox(width: 10)],
            way(const Key('add-file'), Icons.insert_drive_file_outlined, 'File', !src.canScan, src.files),
            const SizedBox(width: 10),
            way(const Key('add-photo'), Icons.photo_outlined, 'Photo', false, src.photos),
          ],
        ),
        const SizedBox(height: 10),
        if (_busy)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Row(children: [SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)), SizedBox(width: 12), Expanded(child: Text('Reading the paper on this phone…'))]),
          )
        else if (_error != null)
          Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(_error!, style: TextStyle(color: c.danger, fontWeight: FontWeight.w600)))
        else
          Text(
            (_kind ?? PaperKind.other).look == PaperLook.card && _kind != PaperKind.photo ? 'Take the front and the back in one go: they stay together as one paper.' : 'Several pages can go in together. They stay one paper.',
            style: TextStyle(color: c.textMuted),
          ),
        if (_kind == null && missed.isNotEmpty) ...[
          const VaultHeading('You may have missed'),
          Text('Most people need these sooner or later.', style: TextStyle(color: c.textMuted)),
          VaultCard(
            children: [
              for (final k in missed)
                InkWell(
                  key: Key('missed-${k.name}'),
                  onTap: () => setState(() => _kind = k),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        Icon(k.icon, color: k.section.color == VaultSection.id.color ? c.accent : c.brass),
                        const SizedBox(width: 14),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(k.label, style: t.titleMedium), Text(why(k), style: t.bodyMedium!.copyWith(color: c.textMuted))])),
                        Icon(Icons.add, color: c.accent),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class EditPaperPage extends StatelessWidget {
  const EditPaperPage({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context) => VaultGate(
    builder: (_, v) {
      final p = v.paper(id);
      return p == null ? const VaultScaffold(title: 'Paper', children: []) : PaperForm(title: 'Change details', editing: p, name: p.name, kind: p.kind, section: p.section);
    },
  );
}

/// Name, drawer, end date and number: for a new paper ([draft]) or one already in the vault ([editing]).
class PaperForm extends ConsumerStatefulWidget {
  const PaperForm({super.key, required this.title, this.draft, this.editing, required this.name, this.kind, this.section, this.old});
  final String title, name;
  final PaperDraft? draft;
  final Paper? editing, old;
  final PaperKind? kind;
  final VaultSection? section;
  @override
  ConsumerState<PaperForm> createState() => _PaperFormState();
}

class _PaperFormState extends ConsumerState<PaperForm> {
  late final _name = TextEditingController(text: widget.name);
  late final _number = TextEditingController(text: widget.editing?.number ?? widget.draft?.facts.number ?? '');
  late DateTime? _ends = widget.editing?.expires ?? widget.draft?.facts.expires;
  late bool _never = widget.editing != null ? widget.editing!.expires == null : (_ends == null && !_kind.usuallyEnds);
  late VaultSection? _section = widget.section;
  late bool _fromPaper = widget.draft?.facts.expires != null;
  bool _busy = false;
  String? _nameError, _dateError;

  /// The name says what a paper is; when it does not, what was tapped before counts.
  PaperKind get _kind {
    final g = PaperKind.guess(_name.text);
    return g == PaperKind.other || _name.text == widget.name ? (widget.kind ?? g) : g;
  }

  @override
  void dispose() {
    _name.dispose();
    _number.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final today = ref.read(vaultClockProvider)();
    final d = await showDatePicker(
      context: context,
      helpText: 'The last day it is valid',
      initialDate: _ends ?? DateTime(today.year + 1, today.month, today.day),
      firstDate: DateTime(1990),
      lastDate: DateTime(today.year + 60),
      initialEntryMode: DatePickerEntryMode.input,
    );
    if (d == null || !mounted) return;
    setState(() {
      _ends = d;
      _never = false;
      _fromPaper = false;
      _dateError = null;
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    final name = _name.text.trim();
    setState(() {
      _nameError = name.isEmpty ? 'Give it a name you will search for.' : null;
      _dateError = !_never && _ends == null ? 'Choose the last valid day, or switch on “It never ends”.' : null;
    });
    if (_nameError != null || _dateError != null) return;
    setState(() => _busy = true);
    final v = ref.read(vaultProvider.notifier), nav = Navigator.of(context), messenger = ScaffoldMessenger.of(context), router = GoRouter.of(context);
    final kind = _kind, section = _section ?? kind.section, ends = _never ? null : _ends;
    try {
      final e = widget.editing;
      if (e != null) {
        await v.update(e.copyWith(name: name, number: _number.text.trim(), kind: kind, section: section, expires: () => ends));
      } else {
        await v.add(widget.draft!, name: name, kind: kind, section: section, expires: ends, number: _number.text.trim(), replaces: widget.old?.id);
      }
      nav.pop();
      messenger.showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text(e != null ? 'Saved.' : '$name is in your vault, in ${section.label}.${widget.old != null ? ' The old one is in the archive.' : ''}'),
        // the message lies over the vault's own button for a moment
        action: e != null || widget.old != null ? null : SnackBarAction(label: 'Add another', onPressed: () => router.push('${Routes.vault}/add')),
      ));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      vaultSay(context, 'It could not be saved. Check that the phone has free space, then try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, t = Theme.of(context).textTheme, kind = _kind, today = ref.watch(vaultClockProvider)();
    final past = !_never && _ends != null && daysBetween(today, _ends!) < 0;
    Widget label(String s) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: Text(s, style: t.titleMedium!.copyWith(fontSize: 14.5)));
    return VaultScaffold(
      title: widget.title,
      bottom: FilledButton.icon(
        key: const Key('paper-save'),
        style: bigButton(context),
        onPressed: _busy ? null : _save,
        icon: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)) : const Icon(Icons.lock_outline, size: 20),
        label: Text(widget.editing != null ? 'Save' : 'Save to the vault'),
      ),
      children: [
        if (widget.draft case final d?) Text('${d.pageCount} ${d.pageCount == 1 ? 'page' : 'pages'}${d.lines.isEmpty ? '. No words could be read, so it can be found by its name only.' : ', words read so you can search inside'}', style: TextStyle(color: c.textMuted)),
        label('Name'),
        TextField(
          key: const Key('paper-name'),
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => setState(() => _nameError = null),
          decoration: InputDecoration(errorText: _nameError, hintText: 'Passport, IELTS result, CV…'),
        ),
        label('Drawer'),
        DropdownButtonFormField<VaultSection>(
          key: ValueKey('drawer-${_section ?? kind.section}'),
          initialValue: _section ?? kind.section,
          isExpanded: true,
          items: [for (final s in VaultSection.values) DropdownMenuItem(value: s, child: Text(s.label))],
          onChanged: (s) => setState(() => _section = s),
        ),
        VaultCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('When does it end?', style: t.titleMedium),
                const SizedBox(height: 8),
                Material(
                  color: c.bg,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: _dateError != null ? c.danger : (_never ? c.border : c.accent), width: 1.6)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: const Key('paper-ends'),
                    onTap: _pick,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Expanded(child: Text(_never ? 'No end date' : (_ends == null ? 'Choose the date' : longDate(_ends!)), style: t.bodyLarge!.copyWith(color: _never || _ends == null ? c.textMuted : c.text))),
                          Icon(Icons.calendar_today_outlined, size: 20, color: c.accent),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_dateError != null)
                  Padding(padding: const EdgeInsets.only(top: 6), child: Text(_dateError!, style: TextStyle(color: c.danger)))
                else if (_fromPaper && !_never)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      widget.draft!.facts.sure ? 'Read from your paper. Please check it.' : 'A date found on your paper. Is it the end date?',
                      key: const Key('date-read'),
                      style: TextStyle(color: c.accent, fontWeight: FontWeight.w600),
                    ),
                  ),
                if (past) Padding(padding: const EdgeInsets.only(top: 6), child: Text('This date has passed, so the paper shows as expired.', style: TextStyle(color: c.danger, fontWeight: FontWeight.w600))),
                const SizedBox(height: 6),
              ],
            ),
            SwitchListTile(
              key: const Key('paper-never'),
              contentPadding: EdgeInsets.zero,
              title: Text('It never ends', style: t.titleMedium),
              subtitle: const Text('For degrees, letters and reports'),
              value: _never,
              onChanged: (v) => setState(() {
                _never = v;
                _dateError = null;
              }),
            ),
          ],
        ),
        label('Number (if it has one)'),
        TextField(
          key: const Key('paper-number-field'),
          controller: _number,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          decoration: const InputDecoration(helperText: 'Lets you find it by number, and black the number out when you share.', helperMaxLines: 3),
        ),
        if (!_never || widget.old != null)
          VaultCard(
            children: [
              if (!_never) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Remind me', style: t.bodyMedium!.copyWith(color: c.textMuted)), Text(kind.leadLabel, style: t.bodyLarge)])),
              if (widget.old != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(children: [Icon(Icons.archive_outlined, color: c.textMuted), const SizedBox(width: 12), Expanded(child: Text('Your old ${widget.old!.name} moves to the archive.'))]),
                ),
            ],
          ),
      ],
    );
  }
}
