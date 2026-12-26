import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the phone may hold Auraaq's alarms back to save battery, and the way to the setting that stops it.
abstract class BatteryPort {
  /// True when Auraaq is exempt (or the phone has no such limit); null when unknown.
  Future<bool?> isUnrestricted();

  /// Opens the phone's battery setting for Auraaq. False if no screen could be opened.
  Future<bool> askUnrestricted();

  /// Opens Auraaq's page in the phone's settings (for "Autostart" and similar on some brands).
  Future<bool> openAppSettings();
}

class AndroidBattery implements BatteryPort {
  static const _ch = MethodChannel('auraaq/battery');
  bool get _android => defaultTargetPlatform == TargetPlatform.android && !kIsWeb;

  @override
  Future<bool?> isUnrestricted() async {
    if (!_android) return true;
    try {
      return await _ch.invokeMethod<bool>('isUnrestricted');
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> askUnrestricted() async {
    if (!_android) return false;
    try {
      return await _ch.invokeMethod<bool>('askUnrestricted') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> openAppSettings() async {
    if (!_android) return false;
    try {
      return await _ch.invokeMethod<bool>('openAppSettings') ?? false;
    } catch (_) {
      return false;
    }
  }
}

final batteryPortProvider = Provider<BatteryPort>((_) => AndroidBattery());

/// Re-read after coming back from the settings screen.
final batteryUnrestrictedProvider = FutureProvider.autoDispose<bool?>((ref) => ref.watch(batteryPortProvider).isUnrestricted());

/// Sends the Android home-screen widget what it shows (nothing elsewhere).
final prayerWidgetUpdaterProvider = Provider<Future<void> Function(String data)>((_) => (data) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await const MethodChannel('auraaq/battery').invokeMethod<bool>('widget', {'data': data});
  } catch (_) {}
});

/// The ticks made on the widget since the last time, as (prayed or clear, "check:asr:2026-12-26").
Future<List<(String, String)>> takeWidgetTicks() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return const [];
  try {
    final all = await const MethodChannel('auraaq/battery').invokeListMethod<String>('widgetTicks') ?? const <String>[];
    return [
      for (final e in all)
        if (e.indexOf('|') case final i when i > 0) (e.substring(0, i), e.substring(i + 1)),
    ];
  } catch (_) {
    return const [];
  }
}
