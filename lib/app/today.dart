import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The day it is. Looked at again when the app comes back to the screen, so yesterday does not stay on Home.
class Today extends Notifier<DateTime> {
  @override
  DateTime build() {
    final life = AppLifecycleListener(
      onResume: () {
        final d = _now();
        if (d != state) state = d;
      },
    );
    ref.onDispose(life.dispose);
    return _now();
  }

  static DateTime _now() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }
}

final todayProvider = NotifierProvider<Today, DateTime>(Today.new);
