import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/providers.dart';
import '../../../design_system/tokens.dart';
import 'masjid_bank.dart' show parsePlace;
import 'masjid_quiet.dart';
import 'prayer_providers.dart';
import 'prayer_ui.dart';

/// Where its owner lives, as they marked it: the phone is not made quiet there, and a journey ends there.
class HomePlace extends Notifier<(double, double)?> {
  static const key = 'my_home';

  /// The saved place has been read.
  late Future<void> ready;

  @override
  (double, double)? build() {
    Future<void> load() async {
      try {
        final kept = parsePlace(await ref.read(syncedStoreProvider).state(key) ?? '');
        if (!ref.mounted) return;
        state = kept;
        if (kept != null) await _tell(); // a phone that was set up from a backup does not know it yet
      } catch (_) {}
    }

    ready = Future.microtask(load);
    reloadOnRemote(ref, key, () => unawaited(load()));
    return null;
  }

  String get _text => state == null ? '' : '${state!.$1.toStringAsFixed(6)},${state!.$2.toStringAsFixed(6)}';

  Future<void> _tell() async {
    final port = ref.read(masjidPortProvider);
    if (port.available) await port.call('home', {'place': _text});
  }

  Future<void> set((double, double)? place) async {
    await ready;
    state = place;
    await ref.read(syncedStoreProvider).setState(key, _text);
    await _tell();
  }
}

final homePlaceProvider = NotifierProvider<HomePlace, (double, double)?>(HomePlace.new);

/// Mark where home is, look at it on a map, change or remove it.
class MyHomePage extends ConsumerStatefulWidget {
  const MyHomePage({super.key});
  @override
  ConsumerState<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends ConsumerState<MyHomePage> {
  bool _busy = false;
  String? _said;
  bool _wrong = false;

  void _tell(String s, {bool wrong = false}) {
    if (!mounted) return;
    setState(() {
        _said = s;
        _wrong = wrong;
      });
  }

  Future<void> _here() async {
    setState(() {
      _busy = true;
      _said = null;
    });
    String? why;
    (double, double)? at;
    if (ref.read(masjidPortProvider).available && ref.read(masjidQuietProvider).fine) {
      // the more exact of the two
      await ref.read(masjidQuietProvider.notifier).where();
      at = ref.read(masjidQuietProvider).here;
    }
    if (at == null) {
      final p = await ref.read(locationPortProvider).current((w) => why = w);
      if (p != null) at = (p.lat, p.lng);
    }
    if (!mounted) return;
    if (at != null) await ref.read(homePlaceProvider.notifier).set(at);
    if (!mounted) return;
    setState(() => _busy = false);
    at == null ? _tell(why ?? 'The phone could not tell where it is. Try again near a window.', wrong: true) : _tell('Marked. Look on the map whether it is right.');
  }

  Future<void> _type() async {
    final at = await showDialog<(double, double)>(context: context, builder: (_) => const _TypePlace());
    if (at == null) return;
    await ref.read(homePlaceProvider.notifier).set(at);
    _tell('Saved.');
  }

  Future<void> _map((double, double) h) async {
    final at = '${h.$1},${h.$2}';
    try {
      if (await launchUrl(Uri.parse('geo:$at?q=$at(${Uri.encodeComponent('My home')})'))) return;
    } catch (_) {}
    _tell('No map app is on this phone.', wrong: true);
  }

  Future<void> _remove() async {
    await ref.read(homePlaceProvider.notifier).set(null);
    _tell('Removed.');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, t = Theme.of(context).textTheme, home = ref.watch(homePlaceProvider);
    return PrayerScaffold(
      title: 'My home',
      children: [
        Group(
          children: [
            Padding(
              padding: const EdgeInsets.all(Space.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(home == null ? Icons.home_outlined : Icons.home, size: 44, color: c.accent),
                  const SizedBox(height: Space.s8),
                  Text(home == null ? 'Not marked yet' : 'Your home is marked', key: const Key('home-state'), textAlign: TextAlign.center, style: t.titleMedium),
                  const SizedBox(height: Space.s4),
                  Text(
                    'At home your phone does not go quiet for a masjid next door, and In safar knows when you are back.',
                    textAlign: TextAlign.center,
                    style: t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted),
                  ),
                  const SizedBox(height: Space.s16),
                  FilledButton.icon(
                    key: const Key('home-here'),
                    onPressed: _busy ? null : _here,
                    icon: const Icon(Icons.my_location),
                    label: Text(_busy ? 'Looking…' : (home == null ? 'I am at home now' : 'Change: I am at home now')),
                  ),
                  if (_said != null) Padding(padding: const EdgeInsets.only(top: Space.s12), child: Text(_said!, key: const Key('home-said'), textAlign: TextAlign.center, style: t.bodySmall?.copyWith(fontSize: 13, color: _wrong ? c.danger : c.accent))),
                ],
              ),
            ),
          ],
        ),
        Group(
          children: [
            LinkRow(key: const Key('home-type'), icon: Icons.pin_drop_outlined, title: 'Enter its coordinates', subtitle: 'When you are not at home now', onTap: _type),
            if (home != null) ...[
              LinkRow(key: const Key('home-map'), icon: Icons.map_outlined, title: 'See it on the map', onTap: () => _map(home)),
              LinkRow(key: const Key('home-remove'), icon: Icons.delete_outline, title: 'Remove', onTap: _remove),
            ],
          ],
        ),
        Text('It stays on this phone and in your own backup file.', textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: c.textMuted)),
      ],
    );
  }
}

class _TypePlace extends StatefulWidget {
  const _TypePlace();
  @override
  State<_TypePlace> createState() => _TypePlaceState();
}

class _TypePlaceState extends State<_TypePlace> {
  final _place = TextEditingController();
  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = parsePlace(_place.text);
    return AlertDialog(
      title: const Text('My home'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Most maps show two numbers when you hold your finger on a place. Type or paste them here.'),
            const SizedBox(height: Space.s12),
            TextField(
              key: const Key('home-field'),
              controller: _place,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: 'Coordinates', hintText: '24.71360, 46.67530', errorMaxLines: 3, errorText: _place.text.trim().isEmpty || p != null ? null : 'Two numbers with a comma between them'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(key: const Key('home-save'), onPressed: p == null ? null : () => Navigator.pop(context, p), child: const Text('Save')),
      ],
    );
  }
}
