import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

  /// Opens the way there in the phone's map app, on foot.
  Uri? get directions => lat == null || lng == null ? null : Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng&travelmode=walking');
}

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
    this.quietAt,
    this.here,
    this.visits = const [],
    this.problem,
  });
  final bool enabled, silent, fine, background, policy;
  final int radius;
  final List<Masjid> masjids;

  /// Where the phone is quiet now, if it is.
  final String? quietAt;

  /// "place": the phone could not say where it is. "net": the map could not be reached.
  final String? problem;

  /// Where the phone is, if it was asked in the last minutes.
  final (double, double)? here;

  /// Newest first.
  final List<MasjidVisit> visits;

  /// Nearest first, once the phone knows where it is.
  List<Masjid> get byDistance => here == null ? masjids : ([...masjids]..sort((a, b) => (a.from(here) ?? double.infinity).compareTo(b.from(here) ?? double.infinity)));

  bool get allowed => fine && background;

  static MasjidQuietState fromMap(Map<String, Object?> m) => MasjidQuietState(
    enabled: m['enabled'] == true,
    silent: m['silent'] == true,
    radius: (m['radius'] as int?) ?? 100,
    fine: m['fine'] == true,
    background: m['background'] == true,
    policy: m['policy'] == true,
    quietAt: m['quietAt'] as String?,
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

final masjidPortProvider = Provider<MasjidPort>((_) => AndroidMasjidPort());

class MasjidQuietController extends Notifier<MasjidQuietState> {
  MasjidPort get _port => ref.read(masjidPortProvider);

  @override
  MasjidQuietState build() {
    if (_port.available) refresh();
    return const MasjidQuietState();
  }

  /// False when the phone gave no answer.
  Future<bool> _do(String method, [Map<String, Object?> args = const {}]) async {
    final s = await _port.call(method, args);
    if (s == null || !ref.mounted) return false;
    state = s;
    return true;
  }

  /// Also has Android watch again: it forgets when location is switched off.
  Future<bool> refresh() => _do('refresh');

  Future<bool> set({bool? enabled, bool? silent, int? radius}) =>
      _do('configure', {'enabled': enabled ?? state.enabled, 'silent': silent ?? state.silent, 'radius': radius ?? state.radius});
  Future<bool> find() => _do('find');
  Future<bool> where() => _do('where');
  Future<bool> clearVisits() => _do('clearVisits');
  Future<bool> addHere(String name) => _do('addHere', {'name': name});
  Future<bool> setOff(String id, bool off) => _do('off', {'id': id, 'off': off});
  Future<bool> remove(String id) => _do('remove', {'id': id});
  Future<bool> askFine() => _do('askFine');
  Future<bool> askBackground() => _do('askBackground');
  Future<bool> askPolicy() => _do('askPolicy');
}

final masjidQuietProvider = NotifierProvider<MasjidQuietController, MasjidQuietState>(MasjidQuietController.new);
