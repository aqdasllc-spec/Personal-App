import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../design_system/brand.dart';
import '../../design_system/tokens.dart';
import '../../features/home/sky/sky_view.dart' show skyOpenProvider;
import '../../features/vault/presentation/vault_icon.dart';
import '../calm.dart';
import 'quran_button.dart';

class _Dest {
  const _Dest(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon, selectedIcon;
}

/// Places in the bar. The Quran opens as a book over everything, so it is no branch of the router.
const quranPlace = 2, vaultPlace = 3;

const _dests = [
  _Dest('Home', Icons.home_outlined, Icons.home),
  _Dest('Library', Icons.auto_stories_outlined, Icons.auto_stories),
  _Dest('Quran', Icons.menu_book_outlined, Icons.menu_book),
  _Dest('Vault', Icons.lock_outline, Icons.lock),
  _Dest('Settings', Icons.settings_outlined, Icons.settings),
];

Widget _icon(_Dest d, bool selected, {double? size, Color? color}) {
  final i = selected ? d.selectedIcon : d.icon;
  return d == _dests[vaultPlace] ? VaultIcon(icon: i, size: size, color: color) : Icon(i, size: size, color: color);
}

/// Sidebar (expanded) · rail (medium) · bottom bar (compact). Settings sits in the bottom
/// bar's overflow on compact screens (profile button in the top bar).
class AdaptiveShell extends ConsumerWidget {
  const AdaptiveShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  void _go(int i, WidgetRef ref) => i == quranPlace ? QuranButton.open(ref) : shell.goBranch(i < quranPlace ? i : i - 1, initialLocation: i == _lit);

  int get _lit => shell.currentIndex < quranPlace ? shell.currentIndex : shell.currentIndex + 1;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final idx = shell.currentIndex, sky = ref.watch(skyOpenProvider);
    return PopScope(
      // Back leaves the app only from Home; from any other section it goes Home first.
      // The open sky closes first.
      canPop: idx == 0 && !sky,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        sky ? ref.read(skyOpenProvider.notifier).set(false) : shell.goBranch(0);
      },
      child: _layout(context, ref),
    );
  }

  Widget _layout(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final wc = WindowClass.of(width);
    final c = context.colors;
    final body = shell;

    switch (wc) {
      case WindowClass.expanded:
        return Scaffold(
          body: Row(
            children: [
              Container(
                width: 240,
                decoration: BoxDecoration(
                  color: c.surface,
                  border: Border(right: BorderSide(color: c.border)),
                ),
                child: SafeArea(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          Space.s24,
                          Space.s24,
                          Space.s16,
                          Space.s16,
                        ),
                        child: Row(
                          children: [
                            const BrandLogo(size: 32),
                            const SizedBox(width: Space.s12),
                            Expanded(child: Text('Auraaq', style: Theme.of(context).textTheme.headlineSmall)),
                          ],
                        ),
                      ),
                      for (var i = 0; i < _dests.length; i++)
                        _SidebarItem(
                          dest: _dests[i],
                          selected: i == _lit,
                          onTap: () => _go(i, ref),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(child: body),
            ],
          ),
        );
      case WindowClass.medium:
        // Landscape phones are wide but short: six labelled destinations would overflow, so drop the
        // labels when height is tight and let the rail scroll if it still doesn't fit.
        final short = MediaQuery.sizeOf(context).height < 560;
        return Scaffold(
          body: SafeArea(
            child: Row(
              children: [
                LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight),
                      child: IntrinsicHeight(
                        child: NavigationRail(
                          selectedIndex: _lit,
                          onDestinationSelected: (i) => _go(i, ref),
                          labelType: short
                              ? NavigationRailLabelType.none
                              : NavigationRailLabelType.all,
                          destinations: [
                            for (final d in _dests)
                              NavigationRailDestination(
                                icon: Tooltip(
                                  message: d.label,
                                  child: _icon(d, false),
                                ),
                                selectedIcon: Tooltip(message: d.label, child: _icon(d, true)),
                                label: Text(
                                  d.label,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                VerticalDivider(color: c.border),
                Expanded(child: body),
              ],
            ),
          ),
        );
      case WindowClass.compact:
        return Scaffold(
          body: SafeArea(top: !(shell.currentIndex == 0 && ref.watch(calmProvider)), child: body), // the sky goes up to the edge
          // while typing it would sit on the keyboard
          floatingActionButton: MediaQuery.viewInsetsOf(context).bottom > 0 ? null : QuranButton(key: QuranButton.place),
          floatingActionButtonLocation: const QuranButtonPlace(),
          floatingActionButtonAnimator: FloatingActionButtonAnimator.noAnimation,
          bottomNavigationBar: NavigationBar(
            selectedIndex: _lit,
            onDestinationSelected: (i) => _go(i, ref),
            destinations: [
              for (final (i, d) in _dests.indexed)
                NavigationDestination(
                  icon: i == quranPlace ? const SizedBox(height: 24) : _icon(d, false),
                  selectedIcon: _icon(d, true),
                  label: d.label.split(' ').first,
                ),
            ],
          ),
        );
    }
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.dest,
    required this.selected,
    required this.onTap,
  });
  final _Dest dest;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.s12, vertical: 1),
      child: Material(
        color: selected ? c.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Semantics(
            selected: selected,
            button: true,
            excludeSemantics: true, // announce once ("Home, selected, button"), not label + child text
            label: dest.label,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.s12,
                vertical: Space.s12,
              ),
              child: Row(
                children: [
                  _icon(dest, selected, size: 20, color: selected ? c.accent : c.textMuted),
                  const SizedBox(width: Space.s12),
                  Expanded(
                    child: Text(
                      dest.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: selected ? c.accent : c.textMuted,
                        fontWeight: selected ? FontWeight.w600 : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
