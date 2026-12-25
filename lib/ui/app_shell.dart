import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../player/audio_handler.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'widgets/cover_art.dart';
import 'widgets/mini_player.dart';

/// Top-level navigation: bottom bar on phones, navigation rail on desktop.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  static const _destinations = <NavigationDestination>[
    NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Ana sayfa'),
    NavigationDestination(icon: Icon(Icons.search_rounded), selectedIcon: Icon(Icons.search_rounded), label: 'Ara'),
    NavigationDestination(icon: Icon(Icons.library_music_outlined), selectedIcon: Icon(Icons.library_music_rounded), label: 'Kitaplık'),
    NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded), label: 'Ayarlar'),
  ];

  static const _railDestinations = <NavigationRailDestination>[
    NavigationRailDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: Text('Ana sayfa')),
    NavigationRailDestination(icon: Icon(Icons.search_rounded), selectedIcon: Icon(Icons.search_rounded), label: Text('Ara')),
    NavigationRailDestination(icon: Icon(Icons.library_music_outlined), selectedIcon: Icon(Icons.library_music_rounded), label: Text('Kitaplık')),
    NavigationRailDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded), label: Text('Ayarlar')),
  ];

  Widget _pages() => IndexedStack(
        index: _index,
        children: const [
          HomeScreen(),
          SearchScreen(),
          LibraryScreen(),
          SettingsScreen(),
        ],
      );

  void _select(int value) {
    if (_index == value) return;
    setState(() => _index = value);
    FocusManager.instance.primaryFocus?.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final hasTrack = context.select<AuraAudioHandler, bool>((h) => h.current != null);
    final width = MediaQuery.sizeOf(context).width;
    final isDesktopLayout = width >= 1000;

    if (!isDesktopLayout) {
      return Scaffold(
        body: Column(
          children: [
            Expanded(child: _pages()),
            if (hasTrack) const MiniPlayer(),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _select,
          destinations: _destinations,
        ),
      );
    }

    final extended = width >= 1220;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _index,
            onDestinationSelected: _select,
            extended: extended,
            minExtendedWidth: 208,
            labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
            groupAlignment: -0.7,
            leading: Padding(
              padding: EdgeInsets.symmetric(vertical: 14, horizontal: extended ? 20 : 0),
              child: extended
                  ? const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [BrandGlyph(size: 34), SizedBox(width: 10), BrandWordmark(fontSize: 21)],
                    )
                  : const BrandGlyph(size: 38),
            ),
            destinations: _railDestinations,
          ),
          VerticalDivider(width: 1, thickness: 1, color: scheme.onSurface.withValues(alpha: 0.07)),
          Expanded(
            child: Column(
              children: [
                Expanded(child: _pages()),
                if (hasTrack) const _DesktopMiniPlayerBar(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Keeps the mini player a comfortable width on wide desktop windows.
class _DesktopMiniPlayerBar extends StatelessWidget {
  const _DesktopMiniPlayerBar();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.onSurface.withValues(alpha: 0.07))),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
          child: MiniPlayer(),
        ),
      ),
    );
  }
}
