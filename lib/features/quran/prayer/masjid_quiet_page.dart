import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/tokens.dart';
import 'masjid_quiet.dart';
import 'prayer_ui.dart';

/// "Quiet at the masjid": one switch, what the phone should do, and which masjids.
class MasjidQuietPage extends ConsumerStatefulWidget {
  const MasjidQuietPage({super.key});
  @override
  ConsumerState<MasjidQuietPage> createState() => _MasjidQuietPageState();
}

class _MasjidQuietPageState extends ConsumerState<MasjidQuietPage> with WidgetsBindingObserver {
  bool _busy = false, _all = false;
  String? _problem;

  MasjidQuietController get _n => ref.read(masjidQuietProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _n.refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // back from a permission question or the phone's settings
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _back();
  }

  Future<void> _back() async {
    await _n.refresh();
    if (!mounted) return;
    final s = ref.read(masjidQuietProvider);
    if (s.enabled && s.allowed && s.masjids.isEmpty && !_busy) await _run(_n.find);
  }

  Future<void> _run(Future<bool> Function() act) async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    final ok = await act();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = switch ((ok, ref.read(masjidQuietProvider).problem)) {
        (false, _) => 'That did not work. Please try again.',
        (_, 'place') => 'The phone could not tell where it is. Switch location on and try again.',
        (_, 'net') => 'The map did not answer. Check your internet and try again in a minute, or add the masjid you are standing at.',
        _ => null,
      };
    });
  }

  Future<void> _switch(bool on) async {
    final s = ref.read(masjidQuietProvider);
    if (on && !s.allowed) {
      // say what is used and why before Android asks
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Your location'),
          content: const SingleChildScrollView(
            child: Text(
              'Auraaq uses your location to notice when you arrive at a masjid and when you leave, even when the app is closed or not in use.\n\n'
              'To find masjids it asks OpenStreetMap and Photon (a map search) about your area, to about 1 km. Your exact place stays on your phone.',
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
            FilledButton(key: const Key('masjid-agree'), onPressed: () => Navigator.pop(c, true), child: const Text('Continue')),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    await _run(() => _n.set(enabled: on));
    if (!mounted || !on) return;
    if (!ref.read(masjidQuietProvider).fine) {
      await _n.askFine();
    } else {
      await _back();
    }
  }

  Future<void> _addHere() async {
    final name = await showDialog<String>(context: context, builder: (_) => const _NameDialog());
    if (name != null && mounted) await _run(() => _n.addHere(name));
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(masjidQuietProvider);
    final t = Theme.of(context).textTheme, c = context.colors;
    final shown = _all ? s.masjids : s.masjids.take(6).toList();
    final how = s.silent ? 'silent' : 'on vibrate';
    return PrayerScaffold(
      title: 'Quiet at the masjid',
      listKey: const Key('masjid-page'),
      children: [
        Group(
          children: [
            SwitchRow(
              switchKey: const Key('masjid-switch'),
              title: 'Quiet at the masjid',
              subtitle: s.quietAt != null ? 'Quiet now, at ${s.quietAt}' : 'About a minute after you arrive, your phone goes $how. Your sound comes back when you leave.',
              value: s.enabled,
              onChanged: _busy ? (_) {} : _switch,
            ),
            if (s.enabled && !s.fine)
              LinkRow(key: const Key('masjid-fine'), icon: Icons.location_on_outlined, title: 'Allow precise location', subtitle: 'Needed to notice the masjid', alert: true, onTap: _n.askFine)
            else if (s.enabled && !s.background)
              LinkRow(
                key: const Key('masjid-background'),
                icon: Icons.location_on_outlined,
                title: 'Allow location all the time',
                subtitle: 'Choose "Allow all the time", so it works with the app closed',
                alert: true,
                onTap: _n.askBackground,
              ),
          ],
        ),
        if (s.enabled) ...[
          Group(
            title: 'Your phone goes',
            children: [
              Padding(
                padding: const EdgeInsets.all(Space.s16),
                child: SegmentedButton<bool>(
                  key: const Key('masjid-mode'),
                  showSelectedIcon: false,
                  segments: const [ButtonSegment(value: false, label: Text('Vibrate')), ButtonSegment(value: true, label: Text('Silent'))],
                  selected: {s.silent},
                  onSelectionChanged: (v) => _n.set(silent: v.first),
                ),
              ),
              if (s.silent && !s.policy)
                LinkRow(key: const Key('masjid-policy'), icon: Icons.do_not_disturb_on_outlined, title: 'Allow Do Not Disturb access', subtitle: 'Until then the phone vibrates', alert: true, onTap: _n.askPolicy),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.s16, Space.s8, Space.s8, Space.s8),
                child: Row(
                  children: [
                    Expanded(child: Text('How near', style: t.titleSmall?.copyWith(fontSize: 15))),
                    DropdownButton<int>(
                      key: const Key('masjid-radius'),
                      value: s.radius,
                      underline: const SizedBox(),
                      items: [for (final r in const [50, 100, 150]) DropdownMenuItem(value: r, child: Text('$r m'))],
                      onChanged: (v) => v == null ? null : _n.set(radius: v),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Group(
            title: s.masjids.isEmpty ? 'Masjids' : 'Masjids (${s.masjids.length})',
            children: [
              for (final m in shown)
                SwitchListTile(
                  key: Key('masjid-${m.id}'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: Space.s16),
                  title: Text(m.name.isEmpty ? 'Masjid (no name on the map)' : m.name, style: t.titleSmall?.copyWith(fontSize: 15)),
                  subtitle: m.own ? Align(alignment: AlignmentDirectional.centerStart, child: TextButton(onPressed: () => _n.remove(m.id), child: const Text('Remove'))) : null,
                  value: !m.off,
                  onChanged: (v) => _n.setOff(m.id, !v),
                ),
              if (s.masjids.length > shown.length) TextButton(key: const Key('masjid-all'), onPressed: () => setState(() => _all = true), child: Text('Show all ${s.masjids.length}')),
              Padding(
                padding: const EdgeInsets.all(Space.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: Space.s8,
                      runSpacing: Space.s8,
                      children: [
                        FilledButton.tonalIcon(key: const Key('masjid-find'), onPressed: _busy || !s.fine ? null : () => _run(_n.find), icon: const Icon(Icons.search, size: 18), label: Text(_busy ? 'Looking…' : 'Find masjids near me')),
                        OutlinedButton.icon(key: const Key('masjid-here'), onPressed: _busy || !s.fine ? null : _addHere, icon: const Icon(Icons.add, size: 18), label: const Text('I am at one now')),
                      ],
                    ),
                    if (_problem != null) Padding(padding: const EdgeInsets.only(top: Space.s8), child: Text(_problem!, style: t.bodySmall?.copyWith(color: c.danger))),
                  ],
                ),
              ),
            ],
          ),
          Text(
            'In a new area it finds the masjids there by itself. Live or work next to one? Switch that masjid off, or choose 50 m.\n\n'
            'Auraaq\'s own adhan waits while you are inside. Other alarms still ring.\n\nMasjids: © OpenStreetMap contributors.',
            style: t.bodySmall?.copyWith(color: c.textMuted),
          ),
        ],
      ],
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog();
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _text = TextEditingController();
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add this masjid'),
    content: TextField(key: const Key('masjid-name'), controller: _text, autofocus: true, decoration: const InputDecoration(labelText: 'Name'), onSubmitted: (v) => Navigator.pop(context, v.trim())),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(key: const Key('masjid-add'), onPressed: () => Navigator.pop(context, _text.text.trim()), child: const Text('Add')),
    ],
  );
}
