import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../design_system/tokens.dart';
import 'appearance.dart';
import 'providers.dart';

const calmKey = 'calm_look';

/// The simple and calm look: warm paper, one gold, one typeface, and Home with the sky of the hour. Off until it is switched
/// on; switching it off brings back the look chosen before, exactly as it was. Kept on this device.
class CalmLook extends Notifier<bool> {
  CalmLook([this.initial = false]);

  /// Read before the first frame, as the appearance is.
  final bool initial;

  @override
  bool build() {
    if (initial) AppPalette.active = AppPalette.calm;
    return initial;
  }

  void set(bool on) {
    if (on == state) return;
    AppPalette.active = on ? AppPalette.calm : ref.read(appearanceProvider).palette;
    state = on;
    ref.read(syncedStoreProvider).setState(calmKey, on ? '1' : '0');
    redrawAll();
  }
}

final calmProvider = NotifierProvider<CalmLook, bool>(CalmLook.new);

/// The deep cards read their colours directly, not through the theme: draws everything once more.
void redrawAll() {
  void again(Element e) {
    e.markNeedsBuild();
    e.visitChildren(again);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(again);
}
