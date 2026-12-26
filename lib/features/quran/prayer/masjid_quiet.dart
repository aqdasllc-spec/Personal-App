import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import 'islamic.dart';
import 'prayer.dart';

class Masjid {
  const Masjid({required this.id, required this.name, this.own = false, this.off = false, this.lat, this.lng});
  final String id, name;

  /// Added by hand, while standing there.
  final bool own;

  /// The phone keeps its sound here.
  final bool off;
  final double? lat, lng;

  /// Metres from [here], as the crow flies.
  double? from((double, double)? here) {
    final a = lat, b = lng;
    if (here == null || a == null || b == null) return null;
    double r(double d) => d * math.pi / 180;
    final h = math.pow(math.sin(r(a - here.$1) / 2), 2) + math.cos(r(here.$1)) * math.cos(r(a)) * math.pow(math.sin(r(b - here.$2) / 2), 2);
    return 2 * 6371000 * math.asin(math.sqrt(h));
  }

  /// " · north-east": which way it is from [here]; tells those without a name apart.
  String way((double, double)? here) {
    final d = from(here);
    if (d == null || d < 30) return '';
    final a = math.atan2((lng! - here!.$2) * math.cos(here.$1 * math.pi / 180), lat! - here.$1) * 4 / math.pi;
    return ' · ${const ['north', 'north-east', 'east', 'south-east', 'south', 'south-west', 'west', 'north-west'][(a.round() + 8) % 8]}';
  }

  /// Opens this place in whichever map app the phone has.
  Uri? get onMap => lat == null || lng == null ? null : Uri.parse('geo:$lat,$lng?q=$lat,$lng(${Uri.encodeComponent(name.isEmpty ? 'Masjid' : name)})');

  /// The way there on foot in the browser, for a phone without a map app.
  Uri? directions((double, double)? here) =>
      lat == null || lng == null ? null : Uri.parse('https://www.openstreetmap.org/directions?engine=fossgis_osrm_foot&route=${here == null ? '' : '${here.$1},${here.$2}'};$lat,$lng');
}

/// Farther masjids are not listed.
const nearMetres = 500;

/// "80 m", "1.4 km".
String distanceText(double metres) => metres < 1000 ? '${(metres / 10).round() * 10} m' : '${(metres / 1000).toStringAsFixed(metres < 9950 ? 1 : 0)} km';

/// One stay at a masjid, as the phone noticed it. Kept on this phone only.
class MasjidVisit {
  const MasjidVisit({required this.name, required this.arrived, this.left, this.how = ''});
  final String name;
  final DateTime arrived;

  /// Null while still there.
  final DateTime? left;

  /// What the phone did: "vibrate", "silent", "already" (it was quiet before) or "refused".
  final String how;
}

/// What the phone knows about "Quiet at the masjid". The work itself is done by Android (MasjidQuiet.kt), so that it
/// goes on with the app closed.
class MasjidQuietState {
  const MasjidQuietState({
    this.enabled = false,
    this.silent = false,
    this.radius = 100,
    this.masjids = const [],
    this.fine = false,
    this.background = false,
    this.policy = false,
    this.notes = true,
    this.quietAt,
    this.watch = '',
    this.ask = true,
    this.here,
    this.visits = const [],
    this.problem,
  });

  final bool enabled, silent, fine, background, policy;

  /// Auraaq may show notifications.
  final bool notes;
  final int radius;
  final List<Masjid> masjids;

  /// Where the phone is quiet now, if it is.
  final String? quietAt;

  /// "ok": Android is watching. "waits": until the next adhan. "times": it knows no prayer times. "location": it cannot, location is switched off. "error": it refused for now.
  final String watch;

  /// "place": the phone could not say where it is. "net": the map could not be reached.
  final String? problem;

  /// Where the phone is, if it was asked in the last minutes.
  final (double, double)? here;

  /// Asks "Are you at a masjid?" at a place it does not know.
  final bool ask;

  /// Newest first.
  final List<MasjidVisit> visits;

  /// Nearest first, once the phone knows where it is.
  List<Masjid> get byDistance => here == null ? masjids : ([...masjids]..sort((a, b) => (a.from(here) ?? double.infinity).compareTo(b.from(here) ?? double.infinity)));

  /// Those within [nearMetres], nearest first, at most ten; more only when added by hand.
  List<Masjid> get around {
    var n = 0;
    return [
      for (final m in byDistance)
        if ((m.from(here) ?? 0) <= nearMetres && (m.own || n++ < 10)) m,
    ];
  }

  /// The masjids its owner added, wherever they are.
  List<Masjid> get own => [
    for (final m in byDistance)
      if (m.own) m,
  ];

  bool get allowed => fine && background;

  static MasjidQuietState fromMap(Map<String, Object?> m) => MasjidQuietState(
    enabled: m['enabled'] == true,
    silent: m['silent'] == true,
    radius: (m['radius'] as int?) ?? 100,
    fine: m['fine'] == true,
    background: m['background'] == true,
    policy: m['policy'] == true,
    notes: m['notes'] != false,
    quietAt: m['quietAt'] as String?,
    watch: (m['watch'] as String?) ?? '',
    ask: m['ask'] != false,
    problem: m['problem'] as String?,
    here: switch (m['here']) {
      [final num a, final num b] => (a.toDouble(), b.toDouble()),
      _ => null,
    },
    visits: [
      for (final j in (jsonDecode((m['visits'] as String?) ?? '[]') as List).cast<Map<String, dynamic>>().reversed)
        MasjidVisit(
          name: (j['name'] as String?) ?? '',
          arrived: DateTime.fromMillisecondsSinceEpoch(j['in'] as int),
          left: j['out'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['out'] as int),
          how: (j['how'] as String?) ?? '',
        ),
    ],
    masjids: [
      for (final j in (jsonDecode((m['list'] as String?) ?? '[]') as List).cast<Map<String, dynamic>>())
        Masjid(id: j['id'] as String, name: (j['name'] as String?) ?? '', own: j['own'] == true, off: j['off'] == true, lat: (j['lat'] as num?)?.toDouble(), lng: (j['lng'] as num?)?.toDouble()),
    ],
  );
}

/// The phone's side; null answers where the phone cannot do it (not Android).
abstract class MasjidPort {
  bool get available;
  Future<MasjidQuietState?> call(String method, [Map<String, Object?> args = const {}]);
}

class AndroidMasjidPort implements MasjidPort {
  static const _ch = MethodChannel('auraaq/masjid');
  @override
  bool get available => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<MasjidQuietState?> call(String method, [Map<String, Object?> args = const {}]) async {
    if (!available) return null;
    try {
      final m = await _ch.invokeMapMethod<String, Object?>(method, args);
      return m == null ? null : MasjidQuietState.fromMap(m);
    } catch (e) {
      debugPrint('Quiet at the masjid: $e');
      return null;
    }
  }
}

/// When to watch for arriving at a masjid, as [start, end] pairs: from each adhan for an hour, longer where the user's
/// iqamah is later. On Friday from 11 to 2 instead of Dhuhr (longer if the khutbah is later), marked with a third number, 1.
List<List<int>> masjidWindows(PrayerSettings p, IslamicSettings s, DateTime now, {int days = 45}) {
  if (!p.hasLocation) return const [];
  final out = <List<int>>[];
  for (var d = -1; d < days; d++) {
    final day = DateTime(now.year, now.month, now.day + d), t = prayerDay(p, day).times;
    for (final pr in Prayer.values.where((x) => x.isPrayer)) {
      final friday = pr == Prayer.dhuhr && day.weekday == DateTime.friday;
      var from = t[pr]!, to = from.add(Duration(minutes: math.max(60, p.iqamahAfter(pr) + 30)));
      if (friday) {
        final k = DateTime(day.year, day.month, day.day, s.khutbahAt.hour, s.khutbahAt.minute), a = k.subtract(const Duration(minutes: 30)), b = k.add(const Duration(minutes: 60));
        if (a.isBefore(from)) from = a;
        if (b.isAfter(to)) to = b;
        final eleven = DateTime(day.year, day.month, day.day, 11), two = DateTime(day.year, day.month, day.day, 14);
        if (eleven.isBefore(from)) from = eleven;
        if (two.isAfter(to)) to = two;
      }
      // when those who prayed at the masjid begin to leave
      final over = friday
          ? DateTime(day.year, day.month, day.day, s.khutbahAt.hour, s.khutbahAt.minute + 25)
          : t[pr]!.add(Duration(minutes: p.iqamahAfter(pr) + 5));
      if (to.isAfter(now)) out.add([from.millisecondsSinceEpoch, to.millisecondsSinceEpoch, friday ? 1 : 0, over.millisecondsSinceEpoch]);
    }
  }
  return out..sort((a, b) => a[0].compareTo(b[0]));
}

final masjidPortProvider = Provider<MasjidPort>((_) => AndroidMasjidPort());

class MasjidQuietController extends Notifier<MasjidQuietState> {
  MasjidPort get _port => ref.read(masjidPortProvider);

  @override
  MasjidQuietState build() {
    if (_port.available) {
      refresh().then((_) => _restored());
      reloadOnRemote(ref, restoredKey, _restored);
    }
    return const MasjidQuietState();
  }

  /// The bank as the backup takes it, and one that a backup brought and that is still to be added.
  static const bankKey = 'masjid_bank', restoredKey = 'masjid_bank_restored';
  String? _kept;

  Future<void> _keep() async {
    final own = state.own;
    final json = own.isEmpty ? '' : jsonEncode([for (final m in own) if (m.lat != null && m.lng != null) {'name': m.name, 'lat': m.lat, 'lng': m.lng, if (m.off) 'off': true}]);
    if (json == _kept) return;
    _kept = json;
    try {
      await ref.read(syncedStoreProvider).setState(bankKey, json);
    } catch (_) {
      _kept = null; // tried again with the next answer
    }
  }

  Future<void> _restored() async {
    try {
      final store = ref.read(syncedStoreProvider);
      final json = await store.state(restoredKey) ?? '';
      if (json.isEmpty || !await _do('addAll', {'list': json})) return;
      await store.setState(restoredKey, '');
    } catch (_) {}
  }

  Future<bool> addAll(List<Map<String, Object?>> masjids) => _do('addAll', {'list': jsonEncode(masjids)});

  /// False when the phone gave no answer.
  Future<bool> _do(String method, [Map<String, Object?> args = const {}]) async {
    final s = await _port.call(method, args);
    if (s == null || !ref.mounted) return false;
    state = s;
    _keep();
    return true;
  }

  /// Also has Android watch again: it forgets when location is switched off.
  Future<bool> refresh() => _do('refresh');

  Future<bool> set({bool? enabled, bool? silent, int? radius}) =>
      _do('configure', {'enabled': enabled ?? state.enabled, 'silent': silent ?? state.silent, 'radius': radius ?? state.radius});
  Future<bool> find() => _do('find');

  Future<bool> where() => _do('where');

  /// Quiet for five seconds, to see that the phone allows it: null when it did, else "already" or "refused".
  Future<String?> tryIt() async => await _do('try') ? state.problem : 'refused';
  Future<bool> clearVisits() => _do('clearVisits');
  Future<bool> addHere(String name) => _do('addHere', {'name': name});
  Future<bool> setOff(String id, bool off) => _do('off', {'id': id, 'off': off});
  Future<bool> setAsk(bool on) => _do('ask', {'on': on});
  Future<bool> rename(String id, String name) => _do('rename', {'id': id, 'name': name});
  Future<bool> remove(String id) => _do('remove', {'id': id});
  Future<bool> askFine() => _do('askFine');
  Future<bool> askBackground() => _do('askBackground');
  Future<bool> askPolicy() => _do('askPolicy');
}

final masjidQuietProvider = NotifierProvider<MasjidQuietController, MasjidQuietState>(MasjidQuietController.new);
