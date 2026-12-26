import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../design_system/theme.dart';
import '../features/auth/auth_repository.dart';
import '../features/library/application/book_sync.dart';
import 'appearance.dart';
import 'book_show.dart';
import 'providers.dart';
import '../features/quran/prayer/occasion.dart' show occasionProvider;
import '../features/quran/prayer/prayer_providers.dart' show applyPrayerAnswersProvider, prayerWidgetProvider;
import '../features/quran/prayer/masjid_quiet.dart';
import '../features/quran/prayer/my_home.dart';
import '../features/quran/prayer/prayer_ringer.dart';
import '../features/quran/prayer/ringing_overlay.dart';
import '../features/library/application/open_with.dart';
import 'notification_taps.dart';
import 'quick_actions.dart';
import '../features/vault/application/vault_controller.dart';
import 'router.dart';

class AuraaqApp extends ConsumerStatefulWidget {
  const AuraaqApp({super.key});
  @override
  ConsumerState<AuraaqApp> createState() => _AuraaqAppState();
}

class _AuraaqAppState extends ConsumerState<AuraaqApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Kick off sync once the first frame is up (no-op in local-only mode).
    WidgetsBinding.instance.addPostFrameCallback(
      (_) {
        ref.read(syncControllerProvider.notifier).start();
        ref
            .read(quickActionsProvider)
            .start(QuickAction.values, (t) {
              ref.read(bookShowProvider.notifier).turn(); // asked for something: go straight there
              handleQuickAction(ref, t);
            });
        final router = ref.read(routerProvider);
        void place() => ref.read(vaultProvider.notifier).setVisible(router.routerDelegate.currentConfiguration.uri.path.startsWith(Routes.vault));
        router.routerDelegate.addListener(() {
          if (mounted) place();
        });
        place();
        followNotificationTaps(ref);
        followOpenWith(ref);
        unawaited(ref.read(applyPrayerAnswersProvider)().catchError((Object _) => 0));
        unawaited(ref.read(occasionProvider.notifier).follow());
        unawaited(ref.read(prayerRingerProvider).start());
        ref.read(homePlaceProvider);
        ref.read(masjidQuietProvider); // Android forgets the masjids it watches when location was off
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = ref.read(appLockProvider.notifier);
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        lock.onBackgrounded();
        ref.read(vaultProvider.notifier).onBackgrounded();
      case AppLifecycleState.resumed:
        lock.onResumed();
        ref.read(vaultProvider.notifier).onResumed();
        unawaited(ref.read(applyPrayerAnswersProvider)().catchError((Object _) => 0)); // answered from a notification
        unawaited(ref.read(occasionProvider.notifier).follow());
        ref.read(syncControllerProvider.notifier).syncNow();
        ref.invalidate(
          cloudOnlyCountProvider,
        ); // books may have been added to the cloud from another device
      default:
    }
  }

  @override
  Widget build(BuildContext context) {
    // Start syncing the moment the user signs in.
    ref.listen(sessionProvider, (prev, next) {
      if (next.value is SignedInSession && prev?.value is! SignedInSession) {
        ref.read(syncControllerProvider.notifier).syncNow();
        ref.invalidate(cloudOnlyCountProvider);
      }
    });
    final look = ref.watch(appearanceProvider);
    ref.listen(appearanceProvider, (_, _) => ref.read(prayerWidgetProvider)()); // the widget wears the same colours
    return MaterialApp.router(
      title: 'Auraaq',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light, look.palette),
      darkTheme: buildTheme(Brightness.dark, look.palette),
      themeMode: look.mode,
      routerConfig: ref.watch(routerProvider),
      // the phone's own buttons follow the app's light or dark, not the phone's
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: _bars(Theme.of(context).brightness == Brightness.dark ? Brightness.light : Brightness.dark, Theme.of(context).scaffoldBackgroundColor),
        child: RingingOverlay(child: BookStage(child: child ?? const SizedBox())),
      ),
    );
  }
}

SystemUiOverlayStyle _bars(Brightness icons, Color behind) => SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: icons,
  statusBarBrightness: icons == Brightness.light ? Brightness.dark : Brightness.light,
  systemNavigationBarColor: behind,
  systemNavigationBarIconBrightness: icons,
  systemNavigationBarContrastEnforced: false, // else Android lays its own grey over the bar
);
