import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The app that brings a phone's messages to a watch: what it is called and where its switch for Auraaq is.
@immutable
class WatchApp {
  const WatchApp(this.package, this.name, this.steps, {this.note});
  final String package, name;

  /// After opening the app.
  final List<String> steps;

  /// For when nothing arrives.
  final String? note;
}

const _usual = ['Choose your watch.', 'Open Notifications, or App notifications, and switch it on.', 'Switch on Auraaq in the list of apps.'];

/// The apps of the common watches (checked with the makers' help pages; menus differ a little by watch and version).
const watchApps = [
  WatchApp('com.huawei.health', 'Huawei Health', ['Tap Devices, then your watch.', 'Tap Notifications and switch it on.', 'Switch on Auraaq in the list of apps.'],
      note: 'On the watch, in Settings, Notifications: "Only show notifications when worn" stops them while it is off your wrist.'),
  WatchApp('com.samsung.android.app.watchmanager', 'Galaxy Wearable', ['Tap Watch settings, then Notifications.', 'Show all apps in the list.', 'Switch on Auraaq.'],
      note: 'To get them also while you use the phone: Advanced notification settings, Always show on both.'),
  WatchApp('com.xiaomi.wearable', 'Mi Fitness', ['Open the Device tab.', 'Tap App notifications and switch it on.', 'Choose Auraaq, or all apps.'],
      note: 'If "only when the phone is locked" is chosen there, lock the phone for the test.'),
  WatchApp('com.huami.watch.hmwatchmanager', 'Zepp', ['Open your watch, then App alerts or App notifications.', 'Allow the notification access it asks for.', 'Tap Manage apps and choose Auraaq.'],
      note: 'If "only when the screen is off" is chosen there, lock the phone for the test.'),
  WatchApp('com.xiaomi.hm.health', 'Zepp Life', _usual),
  WatchApp('com.garmin.android.apps.connectmobile', 'Garmin Connect', _usual),
  WatchApp('com.fitbit.FitbitMobile', 'Google Health (Fitbit)', _usual),
  WatchApp('com.google.android.apps.wear.companion', 'Google Pixel Watch', _usual),
  WatchApp('com.google.android.wearable.app', 'Wear OS', _usual),
  WatchApp('com.hihonor.health', 'Honor Health', _usual),
  WatchApp('com.heytap.health.international', 'OHealth', _usual),
];

/// For a watch whose app is not known here.
const otherWatch = WatchApp('', 'another app', ['Open the app you set your watch up with.', 'Choose your watch, then Notifications or App notifications.', 'Switch on Auraaq in the list of apps.']);

/// Which of [watchApps] are on the phone, and the way to open one.
abstract class WatchPort {
  Future<List<String>> installed();
  Future<bool> open(String package);
}

class AndroidWatch implements WatchPort {
  static const _ch = MethodChannel('auraaq/watch');
  bool get _android => defaultTargetPlatform == TargetPlatform.android && !kIsWeb;

  @override
  Future<List<String>> installed() async {
    if (!_android) return const [];
    try {
      return await _ch.invokeListMethod<String>('installed', [for (final a in watchApps) a.package]) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<bool> open(String package) async {
    if (!_android) return false;
    try {
      return await _ch.invokeMethod<bool>('open', package) ?? false;
    } catch (_) {
      return false;
    }
  }
}

final watchPortProvider = Provider<WatchPort>((ref) => AndroidWatch());

/// The watch apps found on this phone.
final myWatchAppsProvider = FutureProvider.autoDispose<List<WatchApp>>((ref) async {
  final there = await ref.read(watchPortProvider).installed();
  return [for (final a in watchApps) if (there.contains(a.package)) a];
});
