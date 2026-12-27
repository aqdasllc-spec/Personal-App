import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quick_actions/quick_actions.dart';

import '../features/library/application/library_controller.dart';
import 'router.dart';

/// The shortcuts shown when you long-press the app icon.
enum QuickAction {
  continueReading('continue', 'Continue reading', 'ic_launcher'),
  quran('quran', 'Quran', 'ic_launcher'),
  prayer('prayer', 'Prayer times', 'ic_launcher'),
  library('library', 'Library', 'ic_launcher');

  const QuickAction(this.type, this.label, this.icon);
  final String type, label, icon;
  static QuickAction? of(String type) =>
      values.where((a) => a.type == type).firstOrNull;
}

/// The phone side of shortcuts. An interface so tests need no native plugin.
abstract class QuickActionsPort {
  /// Registers the shortcuts and calls [onAction] with the type of the one that was tapped.
  void start(List<QuickAction> items, void Function(String type) onAction);
}

class PluginQuickActions implements QuickActionsPort {
  @override
  void start(List<QuickAction> items, void Function(String type) onAction) {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return;
    }
    try {
      const qa = QuickActions();
      qa.initialize(onAction);
      qa.setShortcutItems([
        for (final a in items)
          ShortcutItem(type: a.type, localizedTitle: a.label, icon: a.icon),
      ]);
    } catch (_) {
      // shortcuts are a convenience; never stop the app for them
    }
  }
}

final quickActionsProvider = Provider<QuickActionsPort>(
  (ref) => PluginQuickActions(),
);

/// Does what a tapped shortcut asks.
void handleQuickAction(WidgetRef ref, String type) {
  final router = ref.read(routerProvider);
  switch (QuickAction.of(type)) {
    case QuickAction.continueReading:
      final books = ref.read(booksProvider).value ?? const [];
      final recent = recentBooks(books, limit: 1);
      if (recent.isEmpty) {
        router.go(Routes.library);
      } else {
        router.go(Routes.library);
        router.push('${Routes.library}/read/${recent.first.id}');
      }
    case QuickAction.quran || QuickAction.prayer:
      router.go(Routes.home);
      router.push(type == 'quran' ? Routes.quran : Routes.prayer);
    case QuickAction.library:
      router.go(Routes.library);
    case null: // a shortcut of an earlier version, kept on the phone's home screen
      if (type == 'add_task' || type == 'today') router.go(Routes.planner);
  }
}
