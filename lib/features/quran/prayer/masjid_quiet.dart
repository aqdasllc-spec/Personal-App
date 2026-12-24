import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class Masjid {
  const Masjid({required this.id, required this.name, this.own = false, this.off = false});
  final String id, name;

  /// Added by hand, while standing there.
  final bool own;

  /// The phone keeps its sound here.
  final bool off;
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
    this.problem,
  });
  final bool enabled, silent, fine, background, policy;
  final int radius;
  final List<Masjid> masjids;

  /// Where the phone is quiet now, if it is.
  final String? quietAt;

  /// "place": the phone could not say where it is. "net": the map could not be reached.
  final String? problem;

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
    masjids: [
      for (final j in (jsonDecode((m['list'] as String?) ?? '[]') as List).cast<Map<String, dynamic>>())
        Masjid(id: j['id'] as String, name: (j['name'] as String?) ?? '', own: j['own'] == true, off: j['off'] == true),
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
  Future<bool> addHere(String name) => _do('addHere', {'name': name});
  Future<bool> setOff(String id, bool off) => _do('off', {'id': id, 'off': off});
  Future<bool> remove(String id) => _do('remove', {'id': id});
  Future<bool> askFine() => _do('askFine');
  Future<bool> askBackground() => _do('askBackground');
  Future<bool> askPolicy() => _do('askPolicy');
}

final masjidQuietProvider = NotifierProvider<MasjidQuietController, MasjidQuietState>(MasjidQuietController.new);
