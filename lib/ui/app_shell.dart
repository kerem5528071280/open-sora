import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../player/audio_handler.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';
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

  static const _tabPages = <Widget>[
    HomeScreen(),
    SearchScreen(),
    LibraryScreen(),
    SettingsScreen(),
  ];

  /// All tabs stay mounted (state/scroll positions are preserved); the active
  /// one slides in while the previous one fades away.
  Widget _pages() => Stack(
        fit: StackFit.expand,
        children: [
          for (var i = 0; i < _tabPages.length; i++)
            _TabPage(
              active: i == _index,
              restingOffset: i < _index ? -0.025 : 0.025,
              child: _tabPages[i],
            ),
        ],
      );

  Widget _miniPlayerSlot(bool hasTrack, Widget child) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 340),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      clipBehavior: Clip.hardEdge,
      child: hasTrack ? _MiniPlayerReveal(child: child) : const SizedBox(width: double.infinity, height: 0),
    );
  }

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
            _miniPlayerSlot(hasTrack, const MiniPlayer()),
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
            minExtendedWidth: 216,
            labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
            groupAlignment: -0.78,
            leading: Padding(
              padding: EdgeInsets.symmetric(vertical: 16, horizontal: extended ? 18 : 0),
              child: extended
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        BrandGlyph(size: isAdwaitaDesktop ? 30 : 34),
                        const SizedBox(width: 10),
                        BrandWordmark(fontSize: isAdwaitaDesktop ? 20 : 21),
                      ],
                    )
                  : BrandGlyph(size: isAdwaitaDesktop ? 34 : 38),
            ),
            destinations: _railDestinations,
          ),
          VerticalDivider(width: 1, thickness: 1, color: scheme.outlineVariant.withValues(alpha: 0.75)),
          Expanded(
            child: Column(
              children: [
                Expanded(child: _pages()),
                _miniPlayerSlot(hasTrack, const _DesktopMiniPlayerBar()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TabPage extends StatelessWidget {
  const _TabPage({required this.active, required this.restingOffset, required this.child});

  final bool active;
  final double restingOffset;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !active,
      child: ExcludeSemantics(
        excluding: !active,
        child: AnimatedOpacity(
          opacity: active ? 1 : 0,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
          child: AnimatedSlide(
            offset: active ? Offset.zero : Offset(restingOffset, 0),
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            // Only the page content pauses while hidden; the tab transition
            // itself must keep ticking so the outgoing page can fade away.
            child: TickerMode(enabled: active, child: child),
          ),
        ),
      ),
    );
  }
}

class _MiniPlayerReveal extends StatelessWidget {
  const _MiniPlayerReveal({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 18 * (1 - t)), child: child),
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
        border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.75))),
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
