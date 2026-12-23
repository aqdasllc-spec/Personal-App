import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/tokens.dart';
import 'prayer.dart';
import 'prayer_cards.dart';
import 'prayer_providers.dart';
import 'prayer_ui.dart';

/// Finds the place with the phone's location, or asks for it; used by the first question and by the settings.
mixin PlaceFinder<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool locating = false;
  String? problem;

  Future<void> locate() async {
    setState(() {
      locating = true;
      problem = null;
    });
    final pos = await ref.read(locationPortProvider).current((why) => problem = why);
    if (!mounted) return;
    setState(() => locating = false);
    if (pos != null) {
      final s = ref.read(prayerSettingsProvider);
      ref.read(prayerSettingsProvider.notifier).set(s.copyWith(lat: pos.lat, lng: pos.lng, place: s.place.isEmpty ? 'My location' : s.place));
    }
  }

  Future<void> enterPlace() async {
    final s = ref.read(prayerSettingsProvider);
    final r = await showDialog<({double lat, double lng, String place})>(
      context: context,
      builder: (_) => PlaceDialog(lat: s.lat, lng: s.lng, place: s.place),
    );
    if (r != null && mounted) {
      final cur = ref.read(prayerSettingsProvider);
      ref.read(prayerSettingsProvider.notifier).set(cur.copyWith(lat: r.lat, lng: r.lng, place: r.place));
    }
  }
}

/// Where you are and how the times are worked out.
class PrayerPlacePage extends ConsumerStatefulWidget {
  const PrayerPlacePage({super.key});
  @override
  ConsumerState<PrayerPlacePage> createState() => _PrayerPlacePageState();
}

class _PrayerPlacePageState extends ConsumerState<PrayerPlacePage> with PlaceFinder {
  @override
  Widget build(BuildContext context) {
    final s = ref.watch(prayerSettingsProvider);
    final t = Theme.of(context).textTheme, c = context.colors;
    void set(PrayerSettings v) => ref.read(prayerSettingsProvider.notifier).set(v);
    PrayerSettings cur() => ref.read(prayerSettingsProvider);
    return PrayerScaffold(
      title: 'Place and method',
      listKey: const Key('prayer-place-page'),
      children: [
        Group(
          title: 'Place',
          children: [
            Padding(
              key: const Key('prayer-place'),
              padding: const EdgeInsets.all(Space.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(s.place.isEmpty ? 'Your place' : s.place, style: t.titleMedium),
                  Text('${s.lat?.toStringAsFixed(3)}, ${s.lng?.toStringAsFixed(3)}', style: t.bodySmall),
                  const SizedBox(height: Space.s12),
                  Wrap(
                    spacing: Space.s8,
                    runSpacing: Space.s8,
                    children: [
                      FilledButton.tonalIcon(onPressed: locating ? null : locate, icon: const Icon(Icons.my_location, size: 18), label: Text(locating ? 'Looking…' : 'Find me again')),
                      OutlinedButton(onPressed: enterPlace, child: const Text('Enter by hand')),
                    ],
                  ),
                  if (problem != null) Padding(padding: const EdgeInsets.only(top: Space.s8), child: Text(problem!, style: t.bodySmall?.copyWith(color: c.danger))),
                ],
              ),
            ),
          ],
        ),
        Group(
          title: 'How the times are worked out',
          children: [
            Padding(
              padding: const EdgeInsets.all(Space.s16),
              child: DropdownButtonFormField<PrayerMethod>(
                key: const Key('prayer-method'),
                initialValue: s.method,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Method'),
                items: [for (final m in PrayerMethod.values) DropdownMenuItem(value: m, child: Text(m.label, overflow: TextOverflow.ellipsis))],
                onChanged: (m) => m == null ? null : set(cur().copyWith(method: m)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(Space.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Asr', style: t.titleSmall?.copyWith(fontSize: 15)),
                  const SizedBox(height: Space.s8),
                  SegmentedButton<bool>(
                    key: const Key('prayer-asr'),
                    showSelectedIcon: false,
                    segments: const [ButtonSegment(value: true, label: Text('Hanafi')), ButtonSegment(value: false, label: Text('Other schools'))],
                    selected: {s.hanafi},
                    onSelectionChanged: (v) => set(cur().copyWith(hanafi: v.first)),
                  ),
                ],
              ),
            ),
            LinkRow(
              key: const Key('mosque-times'),
              icon: Icons.tune,
              title: 'Match my mosque',
              subtitle: s.offsets.isEmpty ? 'Move a time by a few minutes' : [for (final e in s.offsets.entries) '${e.key.english} ${e.value > 0 ? '+' : ''}${e.value} min'].join(', '),
              onTap: () async {
                final o = await showDialog<Map<Prayer, int>>(context: context, builder: (_) => MosqueTimesDialog(offsets: cur().offsets));
                if (o != null) set(cur().copyWith(offsets: o));
              },
            ),
          ],
        ),
        Text('Worked out on your phone. Your place is not sent to a map or weather service.', style: t.bodySmall),
      ],
    );
  }
}

class PlaceDialog extends StatefulWidget {
  const PlaceDialog({super.key, this.lat, this.lng, this.place = ''});
  final double? lat, lng;
  final String place;
  @override
  State<PlaceDialog> createState() => PlaceDialogState();
}

class PlaceDialogState extends State<PlaceDialog> {
  late final _place = TextEditingController(text: widget.place);
  late final _lat = TextEditingController(text: widget.lat?.toString() ?? '');
  late final _lng = TextEditingController(text: widget.lng?.toString() ?? '');
  String? _error;

  @override
  void dispose() {
    _place.dispose();
    _lat.dispose();
    _lng.dispose();
    super.dispose();
  }

  void _save() {
    final lat = double.tryParse(_lat.text.trim().replaceAll(',', '.'));
    final lng = double.tryParse(_lng.text.trim().replaceAll(',', '.'));
    if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) {
      setState(() => _error = 'Latitude is -90 to 90 and longitude -180 to 180, e.g. 31.5204 and 74.3587 for Lahore.');
      return;
    }
    Navigator.pop(context, (lat: lat, lng: lng, place: _place.text.trim()));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Enter the place'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('place-name'),
            controller: _place,
            decoration: const InputDecoration(labelText: 'Name (for you), e.g. Lahore'),
          ),
          TextField(
            key: const Key('place-lat'),
            controller: _lat,
            keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
            decoration: const InputDecoration(labelText: 'Latitude'),
          ),
          TextField(
            key: const Key('place-lng'),
            controller: _lng,
            keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
            decoration: const InputDecoration(labelText: 'Longitude'),
          ),
          const SizedBox(height: 8),
          Text(
            _error ?? 'You can copy them from a map app: press and hold on the place.',
            style: TextStyle(fontSize: 12, color: _error == null ? null : Theme.of(context).colorScheme.error),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(key: const Key('place-save'), onPressed: _save, child: const Text('Save')),
    ],
  );
}
