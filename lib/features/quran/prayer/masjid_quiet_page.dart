import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/tokens.dart';
import '../../library/application/read_aloud.dart' show urlOpenerProvider;
import 'battery.dart';
import 'masjid_quiet.dart';
import 'prayer_place_page.dart';
import 'prayer_ui.dart';

/// "Masjid": the nearest one, the switch for a quiet phone, your visits, and which masjids are known.
class MasjidQuietPage extends ConsumerStatefulWidget {
  const MasjidQuietPage({super.key});
  @override
  ConsumerState<MasjidQuietPage> createState() => _MasjidQuietPageState();
}

class _MasjidQuietPageState extends ConsumerState<MasjidQuietPage> with WidgetsBindingObserver {
  bool _trying = false;
  String? _tried;
  bool _busy = false, _allVisits = false, _placing = false;
  String? _problem;

  MasjidQuietController get _n => ref.read(masjidQuietProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _back());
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
    ref.invalidate(batteryUnrestrictedProvider);
    final s = ref.read(masjidQuietProvider);
    if (_busy || !s.fine) return;
    if (_wanted) {
      _wanted = false;
      return _run(_n.find);
    }
    if (s.enabled && s.allowed && s.masjids.isEmpty) return _run(_n.find);
    if (s.masjids.isNotEmpty) await _where();
  }

  /// Where is the phone now? Quietly: the page works without the answer. Far from every known masjid, it looks again.
  Future<void> _where() async {
    if (_placing) return;
    setState(() => _placing = true);
    await _n.where();
    if (!mounted) return;
    setState(() => _placing = false);
  }

  /// "Find the nearest": works without the quiet phone, so it only needs the location while the app is open.
  Future<void> _nearest() async {
    if (!ref.read(masjidQuietProvider).fine) {
      if (!await _explain('To show the masjids around you, Auraaq asks OpenStreetMap and Photon (a map search) about your area, to about 1 km. Your exact place stays on your phone.')) return;
      _wanted = true;
      await _n.askFine();
      return;
    }
    await _run(_n.find);
  }

  /// "Find the nearest" was tapped, and the phone is still asking for permission.
  bool _wanted = false;

  Future<bool> _explain(String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Your location'),
          content: SingleChildScrollView(child: Text(text)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
            FilledButton(key: const Key('masjid-agree'), onPressed: () => Navigator.pop(c, true), child: const Text('Continue')),
          ],
        ),
      ) ==
      true;

  Future<void> _go(Masjid m) async {
    final to = m.directions;
    if (to == null) return;
    final ok = await ref.read(urlOpenerProvider)(to);
    if (!ok && mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No map app or browser could be opened.')));
  }

  Future<void> _forget() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Clear your visits?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(key: const Key('visits-clear-yes'), onPressed: () => Navigator.pop(c, true), child: const Text('Clear')),
        ],
      ),
    );
    if (yes == true) await _n.clearVisits();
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
        (_, 'google') => 'Google did not accept your key, so the free map was used. In Google Cloud, check that Places API (New) and billing are on.',
        (_, 'net') => 'The map did not answer. Check your internet and try again in a minute, or add the masjid you are standing at.',
        _ => null,
      };
    });
  }

  Future<void> _switch(bool on) async {
    final s = ref.read(masjidQuietProvider);
    if (on && !s.allowed) {
      // say what is used and why before Android asks
      final yes = await _explain(
        'Auraaq uses your location to notice when you arrive at a masjid and when you leave, even when the app is closed or not in use.\n\n'
        'To find masjids it asks OpenStreetMap and Photon (a map search) about your area, to about 1 km. Your exact place stays on your phone, and so does the list of your visits.',
      );
      if (!yes || !mounted) return;
    }
    await _run(() => _n.set(enabled: on));
    if (!mounted || !on) return;
    if (!ref.read(masjidQuietProvider).fine) {
      await _n.askFine();
    } else {
      await _back();
    }
  }

  Future<void> _try() async {
    if (_trying) return;
    setState(() => _trying = true);
    final said = await _n.tryIt();
    if (!mounted) return;
    setState(() {
      _trying = false;
      _tried = switch (said) {
        'already' => 'Your phone is already quiet. Turn the sound on, then try',
        'refused' => 'Your phone did not allow it',
        _ => 'It works: your phone went quiet, and the sound is back',
      };
    });
    if (said == 'refused' && !ref.read(masjidQuietProvider).policy) await _n.askPolicy();
  }

  Future<void> _maps() async {
    final ok = await ref.read(urlOpenerProvider)(Uri.parse('https://www.google.com/maps/search/?api=1&query=mosque'));
    if (!ok && mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No map app or browser could be opened.')));
  }

  Future<void> _key() async {
    final key = await showDialog<String>(context: context, builder: (_) => _KeyDialog(on: ref.read(masjidQuietProvider).google));
    if (key != null && mounted) await _run(() => _n.setKey(key));
  }

  Future<void> _addHere() async {
    final name = await showDialog<String>(context: context, builder: (_) => const _NameDialog());
    if (name != null && mounted) await _run(() => _n.addHere(name));
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(masjidQuietProvider);
    final t = Theme.of(context).textTheme, c = context.colors;
    final sorted = s.byDistance, shown = s.around;
    final nearest = s.here == null ? null : sorted.where((m) => m.lat != null).firstOrNull;
    final how = s.silent ? 'silent' : 'on vibrate';
    return PrayerScaffold(
      title: 'Masjid',
      listKey: const Key('masjid-page'),
      children: [
        _Nearest(masjid: nearest, metres: nearest?.from(s.here), others: s.masjids.length, busy: _busy, placing: _placing, onGo: _go, onFind: s.masjids.isEmpty || !s.fine ? _nearest : _where),
        if (_problem != null) Padding(padding: const EdgeInsets.only(bottom: Space.s16), child: Text(_problem!, style: t.bodySmall?.copyWith(color: c.danger))),
        Group(
          children: [
            SwitchRow(
              switchKey: const Key('masjid-switch'),
              title: 'Quiet at the masjid',
              subtitle: s.quietAt != null ? 'Quiet now, at ${s.quietAt}' : 'At prayer times your phone goes $how at a masjid, and your sound comes back when you leave.',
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
              )
            else if (s.enabled && s.watch == 'times')
              LinkRow(key: const Key('masjid-times'), icon: Icons.schedule, title: 'Set your place', subtitle: 'It works at prayer times, and they are not known yet', alert: true, onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PrayerPlacePage())))
            else if (s.enabled && (s.watch == 'location' || s.watch == 'error'))
              LinkRow(
                key: const Key('masjid-not-watching'),
                icon: Icons.location_off_outlined,
                title: 'Not watching now',
                subtitle: s.watch == 'location' ? 'Switch on Location, and Google Location Accuracy in its settings. Then tap here' : 'The phone refused for now. Tap to try again',
                alert: true,
                onTap: _back,
              ),
            if (s.enabled && !s.policy && s.visits.firstOrNull?.how == 'refused' && !s.silent)
              LinkRow(key: const Key('masjid-policy-refused'), icon: Icons.do_not_disturb_on_outlined, title: 'Allow Do Not Disturb access', subtitle: 'Your phone did not let Auraaq turn the sound off', alert: true, onTap: _n.askPolicy),
            if (s.enabled && !s.notes)
              LinkRow(
                key: const Key('masjid-notes'),
                icon: Icons.notifications_off_outlined,
                title: 'Allow notifications',
                subtitle: 'Without them you get no message on arriving and leaving',
                alert: true,
                onTap: () async {
                  await ref.read(batteryPortProvider).openAppSettings();
                },
              ),
            if (s.enabled && ref.watch(batteryUnrestrictedProvider).value == false)
              LinkRow(
                key: const Key('masjid-battery'),
                icon: Icons.battery_alert_outlined,
                title: 'Allow it to work in the background',
                subtitle: 'Battery saving can stop it from noticing the masjid',
                alert: true,
                onTap: () async {
                  await ref.read(batteryPortProvider).askUnrestricted();
                },
              ),
            if (s.enabled)
              LinkRow(key: const Key('masjid-try'), icon: Icons.vibration, title: _trying ? 'Quiet for 5 seconds…' : 'Try it now', subtitle: _tried ?? 'Quiet for 5 seconds, then your sound comes back', onTap: _try),
          ],
        ),
        if (s.enabled || s.visits.isNotEmpty)
          Group(
            title: 'Your visits',
            children: [
              if (s.visits.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(Space.s16),
                  child: Text('Each visit is written here by itself: which masjid, when you came and when you left.', style: t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted)),
                ),
              for (final v in _allVisits ? s.visits : s.visits.take(4)) _VisitRow(v),
              if (s.visits.isNotEmpty)
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    TextButton(key: const Key('visits-clear'), onPressed: _forget, child: const Text('Clear')),
                    if (s.visits.length > 4 && !_allVisits) TextButton(key: const Key('visits-all'), onPressed: () => setState(() => _allVisits = true), child: Text('Show all ${s.visits.length}')),
                  ],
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
            title: shown.isEmpty ? 'Within $nearMetres m' : 'Within $nearMetres m (${shown.length})',
            children: [
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.s16, Space.s16, Space.s16, 0),
                  child: Text('The map shows none this close to you. Look in Google Maps, or add one when you are there.', key: const Key('masjid-none'), style: t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted)),
                ),
              for (final m in shown)
                SwitchListTile(
                  key: Key('masjid-${m.id}'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: Space.s16),
                  title: Text(masjidName(m.name), style: t.titleSmall?.copyWith(fontSize: 15)),
                  subtitle: m.own
                      ? Row(
                          children: [
                            if (m.from(s.here) case final d?) Text(distanceText(d), style: t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted)),
                            TextButton(onPressed: () => _n.remove(m.id), child: const Text('Remove')),
                          ],
                        )
                      : switch (m.from(s.here)) {
                          final d? => Text(distanceText(d), style: t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted)),
                          _ => null,
                        },
                  value: !m.off,
                  onChanged: (v) => _n.setOff(m.id, !v),
                ),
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
                        OutlinedButton.icon(key: const Key('masjid-gmaps'), onPressed: _maps, icon: const Icon(Icons.map_outlined, size: 18), label: const Text('Look in Google Maps')),
                      ],
                    ),
                    if (_problem != null) Padding(padding: const EdgeInsets.only(top: Space.s8), child: Text(_problem!, style: t.bodySmall?.copyWith(color: c.danger))),
                  ],
                ),
              ),
              LinkRow(key: const Key('masjid-google'), icon: Icons.key_outlined, title: 'Google Maps list', subtitle: s.google ? 'On, with your own key' : 'More complete. Needs your own key from Google', onTap: _busy ? () {} : _key),
            ],
          ),
          Text(
            'At each prayer time (on Friday from 11 to 2) it checks every few minutes where you are, and closely only when you come near a masjid. Android shows a small silent notification while it does. You get one message when you arrive and one when you leave, once a prayer. Between prayers nothing runs.\n\n'
            'In a new area it finds the masjids there by itself. Live or work next to one? Switch that masjid off, or choose 50 m.\n\n'
            'Auraaq\'s own adhan waits while you are inside. Other alarms still ring.\n\nYour visits stay on this phone. Times are right to a few minutes.\n\n${s.google ? 'Masjids: Google Maps.' : 'Masjids: © OpenStreetMap contributors.'}',
            style: t.bodySmall?.copyWith(color: c.textMuted),
          ),
        ],
      ],
    );
  }
}

String masjidName(String name) => name.isEmpty ? 'Masjid (no name on the map)' : name;

/// The masjid closest to the phone, how far it is, and the way there.
class _Nearest extends StatelessWidget {
  const _Nearest({required this.masjid, required this.metres, required this.others, required this.busy, required this.placing, required this.onGo, required this.onFind});
  final Masjid? masjid;
  final double? metres;
  final int others;
  final bool busy, placing;
  final void Function(Masjid) onGo;
  final VoidCallback onFind;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, t = Theme.of(context).textTheme;
    final m = masjid, d = metres, wait = busy || placing;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s16),
      child: Material(
        key: const Key('masjid-nearest'),
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(Radii.sheet),
        child: Padding(
          padding: const EdgeInsets.all(Space.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Nearest masjid', style: t.titleSmall?.copyWith(color: c.accent)),
              const SizedBox(height: Space.s4),
              if (m != null && d != null) ...[
                Text(masjidName(m.name), key: const Key('nearest-name'), style: t.titleLarge?.copyWith(fontFamily: 'Fraunces')),
                const SizedBox(height: 2),
                // people walk about 80 m a minute, and streets are never straight
                Text(d < 60 ? 'You are there' : '${distanceText(d)} in a straight line${d < 4000 ? ' · about ${(d * 1.3 / 80).ceil()} min on foot' : ''}', key: const Key('nearest-far'), style: t.bodyMedium?.copyWith(color: c.textMuted)),
              ] else
                Text(wait ? 'Looking where you are…' : (others > 0 ? 'Your phone has not said where you are yet.' : 'See which masjid is closest to you and how to get there.'), style: t.bodyMedium?.copyWith(color: c.textMuted)),
              const SizedBox(height: Space.s12),
              Wrap(
                spacing: Space.s8,
                runSpacing: Space.s8,
                children: [
                  if (m != null) FilledButton.icon(key: const Key('nearest-go'), onPressed: () => onGo(m), icon: const Icon(Icons.directions_walk, size: 18), label: const Text('Directions')),
                  if (m != null)
                    TextButton(key: const Key('nearest-find'), onPressed: wait ? null : onFind, child: Text(wait ? 'Looking…' : 'Update'))
                  else
                    FilledButton.icon(key: const Key('nearest-find'), onPressed: wait ? null : onFind, icon: const Icon(Icons.near_me_outlined, size: 18), label: Text(wait ? 'Looking…' : 'Find the nearest')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VisitRow extends StatelessWidget {
  const _VisitRow(this.visit);
  final MasjidVisit visit;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, t = Theme.of(context).textTheme, v = visit;
    final now = DateTime.now(), days = DateTime(now.year, now.month, now.day).difference(DateTime(v.arrived.year, v.arrived.month, v.arrived.day)).inHours / 24;
    final day = switch (days.round()) {
      0 => 'Today',
      1 => 'Yesterday',
      _ => MaterialLocalizations.of(context).formatMediumDate(v.arrived),
    };
    final left = v.left;
    final stay = left?.difference(v.arrived);
    final did = switch (v.how) {
      'vibrate' => 'Phone went on vibrate',
      'silent' => 'Phone went silent',
      'already' => 'Phone was already quiet',
      'refused' => 'The phone did not allow it to go quiet',
      _ => '',
    };
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.s16),
      leading: Icon(left == null ? Icons.place : Icons.check_circle_outline, color: left == null ? c.accent : c.textMuted),
      title: Text(masjidName(v.name), style: t.titleSmall?.copyWith(fontSize: 15)),
      subtitle: Text(
        [
          left == null ? '$day, ${hm(context, v.arrived)} · there now' : '$day, ${hm(context, v.arrived)} – ${hm(context, left)} · ${stay!.inMinutes < 1 ? 'under a minute' : leftText(Duration(minutes: stay.inMinutes) - const Duration(seconds: 59), false)}',
          if (did.isNotEmpty) did,
        ].join('\n'),
        style: t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted),
      ),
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

/// Asks for the owner's own Google key; "" takes it away.
class _KeyDialog extends ConsumerStatefulWidget {
  const _KeyDialog({required this.on});
  final bool on;
  @override
  ConsumerState<_KeyDialog> createState() => _KeyDialogState();
}

class _KeyDialogState extends ConsumerState<_KeyDialog> {
  final _text = TextEditingController();
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Google Maps list'),
    content: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Google gives its list of masjids only to apps with a key, and the key needs a payment card at Google.\n\n'
            '1. In Google Cloud, make a project and turn on billing.\n2. Turn on Places API (New).\n3. Make an API key, limit it to Places API (New), and set a daily limit.\n4. Paste it here.\n\n'
            'Google is then told your exact place when the list is renewed. The key stays on this phone.',
          ),
          TextButton(key: const Key('google-open'), onPressed: () => ref.read(urlOpenerProvider)(Uri.parse('https://console.cloud.google.com/apis/library/places.googleapis.com')), child: const Text('Open Google Cloud')),
          TextField(key: const Key('google-key'), controller: _text, autocorrect: false, enableSuggestions: false, decoration: const InputDecoration(labelText: 'Your key')),
        ],
      ),
    ),
    actions: [
      if (widget.on) TextButton(key: const Key('google-off'), onPressed: () => Navigator.pop(context, ''), child: const Text('Remove key')),
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(
        key: const Key('google-save'),
        onPressed: () {
          final k = _text.text.trim();
          Navigator.pop(context, k.isEmpty ? null : k);
        },
        child: const Text('Save'),
      ),
    ],
  );
}
