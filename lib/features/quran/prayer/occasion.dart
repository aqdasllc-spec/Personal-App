import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../planner/application/planner_controller.dart' show reminderSchedulerProvider;
import '../application/quran_providers.dart';
import 'my_home.dart';
import 'prayer.dart';
import 'prayer_providers.dart';

/// A place the prayer times are for.
typedef SafarHome = ({double lat, double lng, String place, Map<Prayer, int> offsets});

/// "In safar" and "In meeting": while either is on, only a short sound comes at each adhan and once more half an hour
/// before the next. A meeting ends by itself; a journey when its owner says so.
class Occasion {
  const Occasion({this.safar = false, this.meetingUntil, this.home});
  final bool safar;
  final DateTime? meetingUntil;

  /// Where the prayer times were for before the journey; they come back to it afterwards.
  final SafarHome? home;

  static const meetingLasts = Duration(hours: 2);
  static final _always = DateTime(9999);

  bool meeting(DateTime now) => meetingUntil != null && meetingUntil!.isAfter(now);
  bool on(DateTime now) => safar || meeting(now);

  /// Reminders before this moment are short ones; null: all as usual.
  DateTime? shortUntil(DateTime now) => safar ? _always : (meeting(now) ? meetingUntil : null);

  String encode() => jsonEncode({
    'safar': safar,
    'meeting': meetingUntil?.millisecondsSinceEpoch,
    if (home case final h?) 'home': {'lat': h.lat, 'lng': h.lng, 'place': h.place, 'offsets': {for (final e in h.offsets.entries) e.key.name: e.value}},
  });

  static Occasion decode(String? raw) {
    try {
      final j = jsonDecode(raw!) as Map<String, dynamic>, h = j['home'], m = j['meeting'];
      return Occasion(
        safar: j['safar'] == true,
        meetingUntil: m is int ? DateTime.fromMillisecondsSinceEpoch(m) : null,
        home: h is! Map
            ? null
            : (
                lat: (h['lat'] as num).toDouble(),
                lng: (h['lng'] as num).toDouble(),
                place: h['place'] as String? ?? '',
                offsets: {for (final p in Prayer.values) if ((h['offsets'] as Map?)?[p.name] case final num v) p: v.toInt()},
              ),
      );
    } catch (_) {
      return const Occasion();
    }
  }
}

/// What the phone found out on the journey.
typedef SafarNews = ({bool over, double? lat, double? lng, bool allowed});

/// Looks where the phone is every half hour while a journey is on (Android).
abstract class SafarPort {
  bool get available;
  Future<void> set({required bool on, String home = '', String placed = ''});

  /// Looks once more and tells what is known.
  Future<SafarNews> news();

  /// The phone's page for Auraaq's permissions.
  Future<void> allow();
}

class PhoneSafar implements SafarPort {
  static const _ch = MethodChannel('auraaq/safar');
  @override
  bool get available => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  @override
  Future<void> set({required bool on, String home = '', String placed = ''}) => _ch.invokeMethod<void>('set', {'on': on, 'home': home, 'placed': placed});
  @override
  Future<SafarNews> news() async {
    final m = await _ch.invokeMapMethod<String, Object?>('news') ?? const {};
    final at = (m['at'] as String?)?.split(',').map(double.tryParse).toList();
    return (over: m['over'] == true, lat: at?.first, lng: at?.last, allowed: m['allowed'] == true);
  }

  @override
  Future<void> allow() => _ch.invokeMethod<void>('allow');
}

final safarPortProvider = Provider<SafarPort>((_) => PhoneSafar());

/// The phone may look where it is while Auraaq is closed; null: not known.
class SafarAllowed extends Notifier<bool?> {
  @override
  bool? build() => null;
  void put(bool v) => state = v;
}

final safarAllowedProvider = NotifierProvider<SafarAllowed, bool?>(SafarAllowed.new);

/// Kilometres between two places.
double kmBetween(double aLat, double aLng, double bLat, double bLng) {
  const r = math.pi / 180;
  final h = math.pow(math.sin((bLat - aLat) * r / 2), 2) + math.cos(aLat * r) * math.cos(bLat * r) * math.pow(math.sin((bLng - aLng) * r / 2), 2);
  return 12742 * math.asin(math.sqrt(h));
}

class OccasionController extends Notifier<Occasion> {
  static const key = 'occasion';
  static const awayPlace = 'On your journey';

  /// This near (km) it is home; the times move along once they are this far (km) off.
  static const _homeKm = 25, _moveKm = 15;

  /// The saved choice has been read: before that no reminder may be planned.
  late Future<void> ready;

  @override
  Occasion build() {
    Future<void> load() async {
      try {
        state = Occasion.decode(await ref.read(syncedStoreProvider).state(key));
      } catch (_) {}
    }

    ready = Future.microtask(load);
    reloadOnRemote(ref, key, () async {
      await load();
      if (ref.mounted) _plan();
    });
    return const Occasion();
  }

  void _save(Occasion o) {
    state = o;
    try {
      ref.read(syncedStoreProvider).setState(key, o.encode());
    } catch (_) {}
  }

  void _plan() {
    ref.read(prayerSettingsProvider.notifier).resync(); // the other prayer reminders follow
    unawaited(ref.read(dailyAyahNotifyProvider.notifier).resync().catchError((Object _) {}));
  }

  Future<void> _askNotifications() async {
    final s = ref.read(reminderSchedulerProvider);
    if (!await s.hasPermission()) await s.requestPermission();
  }

  Future<void> meeting(bool on) async {
    await ready;
    _save(Occasion(safar: state.safar, home: state.home, meetingUntil: on ? DateTime.now().add(Occasion.meetingLasts) : null));
    _plan();
    if (on) await _askNotifications();
  }

  Future<void> safar(bool on) async {
    await ready;
    await ref.read(prayerSettingsProvider.notifier).ready;
    final p = ref.read(prayerSettingsProvider), home = state.home;
    if (on) {
      if (!state.safar) _save(Occasion(safar: true, meetingUntil: state.meetingUntil, home: p.hasLocation ? (lat: p.lat!, lng: p.lng!, place: p.place, offsets: p.offsets) : null));
      _plan();
      await _askNotifications();
      await follow();
    } else {
      _save(Occasion(meetingUntil: state.meetingUntil));
      if (home != null) {
        ref.read(prayerSettingsProvider.notifier).set(p.copyWith(lat: home.lat, lng: home.lng, place: home.place, offsets: home.offsets));
      }
      _plan();
      final port = ref.read(safarPortProvider);
      if (port.available) await port.set(on: false).catchError((Object _) {});
    }
  }

  /// On a journey, whenever Auraaq is opened: ends it if that was the answer, or else brings the prayer times along.
  Future<void> follow() async {
    try {
      await ready;
      await ref.read(prayerSettingsProvider.notifier).ready;
      final port = ref.mounted ? ref.read(safarPortProvider) : null;
      if (port == null || !port.available || !state.safar) return;
      await ref.read(homePlaceProvider.notifier).ready;
      if (!ref.mounted) return;
      await _tell(port);
      final n = await port.news();
      if (!ref.mounted || !state.safar) return;
      ref.read(safarAllowedProvider.notifier).put(n.allowed);
      if (n.over) return await safar(false);
      final h = state.home, p = ref.read(prayerSettingsProvider);
      if (h == null || !p.hasLocation || n.lat == null || n.lng == null) return;
      final mine = ref.read(homePlaceProvider);
      final atHome = kmBetween(mine?.$1 ?? h.lat, mine?.$2 ?? h.lng, n.lat!, n.lng!) <= _homeKm;
      final off = atHome ? (p.lat != h.lat || p.lng != h.lng) : kmBetween(p.lat!, p.lng!, n.lat!, n.lng!) > _moveKm;
      if (!off) return;
      ref.read(prayerSettingsProvider.notifier).set(
        atHome
            ? p.copyWith(lat: h.lat, lng: h.lng, place: h.place, offsets: h.offsets)
            // the minutes that matched the mosque at home do not belong here
            : p.copyWith(lat: n.lat, lng: n.lng, place: awayPlace, offsets: const {}),
      );
      await _tell(port);
    } catch (_) {} // tried again when Auraaq is next opened
  }

  Future<void> _tell(SafarPort port) {
    final p = ref.read(prayerSettingsProvider), h = state.home, mine = ref.read(homePlaceProvider);
    return port.set(on: true, home: mine != null ? '${mine.$1},${mine.$2}' : (h == null ? '' : '${h.lat},${h.lng}'), placed: p.hasLocation ? '${p.lat},${p.lng}' : '');
  }
}

final occasionProvider = NotifierProvider<OccasionController, Occasion>(OccasionController.new);
