import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/auth_repository.dart';
import '../features/auth/sign_in_page.dart';
import '../features/security/lock_screen.dart';
import '../features/settings/settings_page.dart';
import 'providers.dart';
import '../features/planner/presentation/planner_page.dart';
import 'shell/adaptive_shell.dart';
import '../features/library/presentation/desk_page.dart';
import '../features/library/presentation/library_page.dart';
import '../features/library/presentation/reader_page.dart';
import '../features/quran/presentation/quran_extras.dart';
import '../features/quran/presentation/quran_page.dart';
import '../features/quran/prayer/day_check_page.dart';
import '../features/quran/prayer/prayer_page.dart';
import '../features/quran/prayer/qibla_page.dart';
import '../features/quran/presentation/adhkar_page.dart';
import '../features/quran/presentation/tilawat_page.dart';
import '../features/library/presentation/search_all_page.dart';
import '../features/home/attention.dart';
import '../features/home/home_page.dart';
import '../features/vault/domain/paper.dart' show PaperKind, PaperPack, SharePurpose, VaultSection;
import '../features/vault/presentation/add_page.dart';
import '../features/vault/presentation/paper_pages.dart';
import '../features/vault/presentation/share_pages.dart';
import '../features/vault/presentation/vault_page.dart';
import '../features/vault/presentation/vault_settings_page.dart';

abstract final class Routes {
  static const signIn = '/sign-in';
  static const locked = '/locked';
  static const home = '/home';
  static const library = '/library';
  static const planner = '/planner';
  static const attention = '/home/attention';
  static const vault = '/vault';
  static const settings = '/settings';
  static const quran = '/home/quran';
  static const prayer = '/home/prayer';
  static const prayerDay = '/home/prayer/day';
  static const qibla = '/home/prayer/qibla';
  static const adhkar = '/home/quran/adhkar';
}

final _rootKey = GlobalKey<NavigatorState>();

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(sessionProvider, (_, _) => refresh.value++);
  ref.listen(appLockProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    navigatorKey: _rootKey,
    initialLocation: Routes.home,
    refreshListenable: refresh,
    redirect: (context, state) {
      final lock = ref.read(appLockProvider);
      final session =
          ref.read(sessionProvider).value ??
          ref.read(authRepositoryProvider).current;
      final loc = state.matchedLocation;
      if (lock.enabled && lock.locked) {
        return loc == Routes.locked ? null : Routes.locked;
      }
      if (session is SignedOutSession) {
        return loc == Routes.signIn ? null : Routes.signIn;
      }
      if (loc == Routes.locked || loc == Routes.signIn) return Routes.home;
      return null;
    },
    routes: [
      GoRoute(path: Routes.signIn, builder: (_, _) => const SignInPage()),
      GoRoute(path: Routes.locked, builder: (_, _) => const LockScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AdaptiveShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.home,
                builder: (_, _) => const HomePage(),
                routes: [
                  GoRoute(path: 'attention', parentNavigatorKey: _rootKey, builder: (_, _) => const AttentionPage()),
                  GoRoute(
                    path: 'prayer',
                    parentNavigatorKey: _rootKey,
                    builder: (_, _) => const PrayerPage(),
                    routes: [
                      GoRoute(path: 'day', parentNavigatorKey: _rootKey, builder: (_, st) => DayCheckPage(day: DateTime.tryParse(st.uri.queryParameters['d'] ?? ''))),
                      GoRoute(path: 'qibla', parentNavigatorKey: _rootKey, builder: (_, _) => const QiblaPage()),
                    ],
                  ),
                  GoRoute(
                    path: 'quran',
                    parentNavigatorKey: _rootKey,
                    builder: (_, _) => const QuranHomePage(),
                    routes: [
                      GoRoute(
                        path: 'find',
                        parentNavigatorKey: _rootKey,
                        builder: (_, _) => const QuranSearchPage(),
                      ),
                      GoRoute(
                        path: 'adhkar',
                        parentNavigatorKey: _rootKey,
                        builder: (_, _) => const AdhkarPage(),
                      ),
                      GoRoute(
                        path: ':surah',
                        parentNavigatorKey: _rootKey,
                        builder: (_, s) {
                          final n = (int.tryParse(s.pathParameters['surah'] ?? '') ?? 1).clamp(1, 114);
                          return SurahPage(
                            surah: n,
                            startAyah: int.tryParse(s.uri.queryParameters['ayah'] ?? '') ?? 1,
                          );
                        },
                        routes: [
                          GoRoute(
                            path: 'tilawat',
                            parentNavigatorKey: _rootKey,
                            builder: (_, s) => TilawatPage(
                              surah: (int.tryParse(s.pathParameters['surah'] ?? '') ?? 1).clamp(1, 114),
                              ayah: int.tryParse(s.uri.queryParameters['ayah'] ?? '') ?? 1,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.library,
                builder: (_, _) => const DeskPage(),
                routes: [
                  GoRoute(path: 'all', builder: (_, s) => LibraryPage(find: s.uri.queryParameters['find'] == '1')),
                  GoRoute(
                    path: 'search',
                    parentNavigatorKey: _rootKey,
                    builder: (_, _) => const SearchAllPage(),
                  ),
                  GoRoute(
                    path: 'read/:id',
                    parentNavigatorKey: _rootKey,
                    builder: (_, s) => ReaderPage(
                      bookId: s.pathParameters['id']!,
                      startPage: int.tryParse(s.uri.queryParameters['page'] ?? ''),
                      searchQuery: s.uri.queryParameters['q'],
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.planner,
                builder: (_, _) => const PlannerPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.vault,
                builder: (_, _) => const VaultPage(),
                routes: [
                  GoRoute(
                    path: 'section/:name',
                    parentNavigatorKey: _rootKey,
                    builder: (_, s) => VaultSectionPage(section: s.pathParameters['name']!),
                  ),
                  GoRoute(
                    path: 'paper/:id',
                    parentNavigatorKey: _rootKey,
                    builder: (_, s) => PaperPage(id: s.pathParameters['id']!),
                  ),
                  GoRoute(
                    path: 'edit/:id',
                    parentNavigatorKey: _rootKey,
                    builder: (_, s) => EditPaperPage(id: s.pathParameters['id']!),
                  ),
                  GoRoute(
                    path: 'add',
                    parentNavigatorKey: _rootKey,
                    builder: (_, s) => AddPaperPage(section: VaultSection.values.asNameMap()[s.uri.queryParameters['section']], kind: PaperKind.values.asNameMap()[s.uri.queryParameters['kind']], replaces: s.uri.queryParameters['replaces']),
                  ),
                  GoRoute(
                    path: 'share',
                    parentNavigatorKey: _rootKey,
                    builder: (_, s) => SharePage(ids: (s.uri.queryParameters['ids'] ?? '').split(','), purpose: SharePurpose.values.asNameMap()[s.uri.queryParameters['for']]),
                  ),
                  GoRoute(
                    path: 'several',
                    parentNavigatorKey: _rootKey,
                    builder: (_, s) => SeveralPage(pack: PaperPack.values.asNameMap()[s.uri.queryParameters['pack']]),
                  ),
                  GoRoute(
                    path: 'settings',
                    parentNavigatorKey: _rootKey,
                    builder: (_, _) => const VaultSettingsPage(),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.settings,
                builder: (_, _) => const SettingsPage(),
                routes: [
                  GoRoute(
                    path: ':part',
                    parentNavigatorKey: _rootKey,
                    builder: (_, s) => SettingsPartPage(SettingsPart.values.asNameMap()[s.pathParameters['part']] ?? SettingsPart.appearance),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
});
