import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/tokens.dart';
import '../../library/application/export_notes.dart' show shareFileProvider;
import 'masjid_bank.dart';
import 'masjid_quiet.dart';
import 'masjid_quiet_page.dart';
import 'prayer_ui.dart';

/// The masjids its owner added: all of them, wherever they are; share them, or add those of family.
class MasjidBankPage extends ConsumerStatefulWidget {
  const MasjidBankPage({super.key});
  @override
  ConsumerState<MasjidBankPage> createState() => _MasjidBankPageState();
}

class _MasjidBankPageState extends ConsumerState<MasjidBankPage> {
  bool _busy = false;

  MasjidQuietController get _n => ref.read(masjidQuietProvider.notifier);

  void _say(String s) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  Future<void> _run(Future<void> Function() act) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await act();
    } catch (_) {
      _say('That did not work. Please try again.');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _share() => _run(() async {
    final dir = await ref.read(bankDirProvider)();
    await dir.create(recursive: true);
    final f = File('${dir.path}/auraaq-masjids.json');
    await f.writeAsString(encodeBank(ref.read(masjidQuietProvider).own));
    await ref.read(shareFileProvider)(f, 'Auraaq masjid bank');
  });

  Future<void> _import() => _run(() async {
    final text = await ref.read(bankPickerProvider)();
    if (text == null) return;
    final list = decodeBank(text);
    if (list == null) return _say('This is not a masjid bank file.');
    await _add(list);
  });

  Future<void> _add(List<Map<String, Object?>> list) async {
    final before = ref.read(masjidQuietProvider).own.length;
    if (!await _n.addAll(list)) return _say('That did not work. Please try again.');
    if (!mounted) return;
    final n = ref.read(masjidQuietProvider).own.length - before;
    _say(switch (n) {
      0 => 'Nothing new: you have ${list.length == 1 ? 'it' : 'them'} already.',
      1 => '1 masjid added.',
      _ => '$n masjids added.',
    });
  }

  Future<void> _byPlace() async {
    final m = await showDialog<Map<String, Object?>>(context: context, builder: (_) => const _PlaceDialog());
    if (m != null) await _run(() => _add([m]));
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(masjidQuietProvider), own = s.own;
    final t = Theme.of(context).textTheme, c = context.colors;
    final small = t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted);
    return PrayerScaffold(
      title: 'My masjid bank',
      listKey: const Key('bank-page'),
      children: [
        Group(
          children: [
            LinkRow(key: const Key('bank-place'), icon: Icons.add_location_alt_outlined, title: 'Add a masjid from afar', subtitle: 'With its coordinates and its name', onTap: _byPlace),
            LinkRow(key: const Key('bank-import'), icon: Icons.file_open_outlined, title: 'Add a bank file', subtitle: 'One that family sent you. No masjid comes in twice', onTap: _import),
            if (own.isNotEmpty) LinkRow(key: const Key('bank-share'), icon: Icons.ios_share, title: 'Share my bank', subtitle: 'The names and places of these masjids, nothing else', onTap: _share),
          ],
        ),
        Group(
          title: own.isEmpty ? 'No masjids yet' : (own.length == 1 ? '1 masjid' : '${own.length} masjids'),
          children: [
            if (own.isEmpty)
              Padding(
                padding: const EdgeInsets.all(Space.s16),
                child: Text('Every masjid you add comes here: with "I am at one now", or with Yes when your phone asks "Are you at a masjid?"', style: small),
              ),
            for (final m in own)
              ListTile(
                key: Key('bank-${m.id}'),
                contentPadding: const EdgeInsets.only(left: Space.s16, right: Space.s4),
                title: Text(masjidName(m.name), style: t.titleSmall?.copyWith(fontSize: 15)),
                subtitle: switch (m.from(s.here)) {
                  final d? => Text(distanceText(d), style: small),
                  _ => null,
                },
                trailing: PopupMenuButton<String>(
                  key: Key('bank-more-${m.id}'),
                  tooltip: 'More for ${masjidName(m.name)}',
                  onSelected: (v) async {
                    if (v == 'remove') {
                      await _n.remove(m.id);
                      return;
                    }
                    final name = await showDialog<String>(context: context, builder: (_) => MasjidNameDialog(old: m.name));
                    if (name != null) await _n.rename(m.id, name);
                  },
                  itemBuilder: (_) => const [PopupMenuItem(value: 'rename', child: Text('Rename')), PopupMenuItem(value: 'remove', child: Text('Remove'))],
                ),
              ),
          ],
        ),
        Text('Your bank stays on your phone and goes into your backup. The big list that comes with Auraaq is made anew from the open maps each month, and your phone fetches it by itself.', style: t.bodySmall?.copyWith(color: c.textMuted)),
      ],
    );
  }
}

class _PlaceDialog extends StatefulWidget {
  const _PlaceDialog();
  @override
  State<_PlaceDialog> createState() => _PlaceDialogState();
}

class _PlaceDialogState extends State<_PlaceDialog> {
  final _place = TextEditingController(), _name = TextEditingController();

  @override
  void dispose() {
    _place.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = parsePlace(_place.text);
    return AlertDialog(
      title: const Text('Add a masjid'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Type or paste the two numbers of its place. Most maps show them when you hold your finger on the masjid.'),
            const SizedBox(height: Space.s12),
            TextField(
              key: const Key('place-field'),
              controller: _place,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: 'Coordinates', hintText: '24.71360, 46.67530', errorMaxLines: 3, errorText: _place.text.trim().isEmpty || p != null ? null : 'Two numbers with a comma between them'),
            ),
            const SizedBox(height: Space.s12),
            TextField(key: const Key('place-name'), controller: _name, maxLength: 80, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Name of the masjid')),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(key: const Key('place-save'), onPressed: p == null ? null : () => Navigator.pop(context, {'name': _name.text.trim(), 'lat': p.$1, 'lng': p.$2}), child: const Text('Save')),
      ],
    );
  }
}
