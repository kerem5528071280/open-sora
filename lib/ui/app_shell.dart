import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/drive_sync_controller.dart';
import '../data/library_controller.dart';
import '../player/audio_handler.dart';
import 'drive_sync_screen.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'widgets/cover_art.dart';
import 'widgets/desktop_player_bar.dart';
import 'widgets/mini_player.dart';
import 'widgets/playlist_cover.dart';

/// Top-level navigation: bottom bar on phones, a Liner/Adwaita-style icon
/// sidebar on desktop and a full-width now-playing bar.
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

    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                _DesktopSidebar(index: _index, onSelect: _select),
                VerticalDivider(width: 1, thickness: 1, color: scheme.outlineVariant.withValues(alpha: 0.75)),
                Expanded(child: _pages()),
              ],
            ),
          ),
          _miniPlayerSlot(hasTrack, const DesktopPlayerBar()),
        ],
      ),
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({required this.index, required this.onSelect});

  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final library = context.watch<LibraryController>();
    final drive = context.watch<DriveSyncController>();
    final background = isAdwaitaDesktop
        ? (dark ? const Color(0xFF080D0B) : const Color(0xFFEBEBEB))
        : scheme.surfaceContainerLowest;

    void open(Widget page) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    }

    final shortcuts = <Widget>[
      _SidebarShortcut(
        tooltip: 'Beğenilen Şarkılar',
        gradient: isAdwaitaDesktop && dark
            ? const LinearGradient(colors: [Color(0xFF5C7CFA), Color(0xFF9B7BFF)])
            : brandGradientFor(context),
        icon: Icons.favorite_rounded,
        onTap: () => open(const LikedTracksScreen()),
      ),
      _SidebarShortcut(
        tooltip: 'Son çalınanlar',
        gradient: const LinearGradient(colors: [Color(0xFF8A4B2D), Color(0xFFD08A4E)]),
        icon: Icons.history_rounded,
        onTap: () => open(const RecentTracksScreen()),
      ),
      for (final playlist in library.playlists.take(6))
        Builder(builder: (context) {
          final hue = (playlist.name.hashCode.abs() % 360).toDouble();
          return _SidebarShortcut(
            tooltip: playlist.name,
            gradient: LinearGradient(
              colors: [
                HSLColor.fromAHSL(1, hue, 0.42, 0.42).toColor(),
                HSLColor.fromAHSL(1, (hue + 42) % 360, 0.48, 0.28).toColor(),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            icon: Icons.queue_music_rounded,
            cover: PlaylistCover(name: playlist.name, tracks: playlist.tracks, size: 42, radius: 11),
            onTap: () => open(LocalPlaylistScreen(playlistId: playlist.id)),
          );
        }),
    ];

    return Container(
      width: 76,
      color: background,
      child: SafeArea(
        right: false,
        child: Column(
          children: [
            const SizedBox(height: 12),
            Tooltip(
              message: 'OpenSora',
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => onSelect(0),
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: BrandGlyph(size: 38),
                ),
              ),
            ),
            const SizedBox(height: 16),
            _SidebarNavButton(
              tooltip: 'Ana sayfa',
              icon: Icons.home_rounded,
              selected: index == 0,
              onTap: () => onSelect(0),
            ),
            _SidebarNavButton(
              tooltip: 'Ara',
              icon: Icons.search_rounded,
              selected: index == 1,
              onTap: () => onSelect(1),
            ),
            _SidebarNavButton(
              tooltip: 'Kitaplık',
              icon: Icons.library_music_rounded,
              selected: index == 2,
              onTap: () => onSelect(2),
            ),
            _SidebarNavButton(
              tooltip: 'Ayarlar',
              icon: Icons.settings_rounded,
              selected: index == 3,
              onTap: () => onSelect(3),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: Divider(color: scheme.outlineVariant.withValues(alpha: 0.85)),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  children: [
                    for (final shortcut in shortcuts)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: shortcut,
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 12, top: 4),
              child: _SidebarNavButton(
                tooltip: drive.isConnected ? 'Google Drive bağlı' : 'Google Drive senkronu',
                icon: drive.isConnected ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
                selected: false,
                highlighted: drive.isConnected,
                onTap: () => open(const DriveSyncScreen()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarNavButton extends StatelessWidget {
  const _SidebarNavButton({
    required this.tooltip,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.highlighted = false,
  });

  final String tooltip;
  final IconData icon;
  final bool selected;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 300),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Material(
          color: selected ? scheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            hoverColor: scheme.onSurface.withValues(alpha: 0.07),
            child: SizedBox(
              width: 46,
              height: 46,
              child: Icon(
                icon,
                size: 23,
                color: selected
                    ? scheme.onPrimary
                    : (highlighted ? scheme.primary : scheme.onSurfaceVariant),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarShortcut extends StatelessWidget {
  const _SidebarShortcut({
    required this.tooltip,
    required this.gradient,
    required this.icon,
    required this.onTap,
    this.cover,
  });

  final String tooltip;
  final Gradient gradient;
  final IconData icon;
  final Widget? cover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 300),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(11),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: cover ??
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  gradient: gradient,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: Colors.white, size: 21),
              ),
        ),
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
