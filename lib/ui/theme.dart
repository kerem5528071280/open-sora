import 'package:flutter/material.dart';

const Color kAccentViolet = Color(0xFF8B7CFF);
const Color kAccentPink = Color(0xFFFF6BB5);
const Color kAccentTeal = Color(0xFF3EE0C4);
const Color kAccentAmber = Color(0xFFFFB45E);

const LinearGradient kBrandGradient = LinearGradient(
  colors: [Color(0xFF7C6BFF), Color(0xFFE86BB5)],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

const LinearGradient kBrandGradientHorizontal = LinearGradient(
  colors: [Color(0xFF7C6BFF), Color(0xFFE86BB5), Color(0xFFFFA36B)],
  begin: Alignment.centerLeft,
  end: Alignment.centerRight,
);

/// Background palettes for the full-screen player, chosen deterministically
/// from the track id so every song has its own mood.
const List<List<Color>> kPlayerPalettes = [
  [Color(0xFF2B1B5A), Color(0xFF6D2E6B), Color(0xFF120E1C)],
  [Color(0xFF0E2F3F), Color(0xFF1D4E5C), Color(0xFF0B131C)],
  [Color(0xFF4A1D3A), Color(0xFF7A2B4E), Color(0xFF160D16)],
  [Color(0xFF24305E), Color(0xFF3E5C9A), Color(0xFF0D1220)],
  [Color(0xFF3D2A14), Color(0xFF7A4B2A), Color(0xFF160F0B)],
  [Color(0xFF173F35), Color(0xFF2C6B58), Color(0xFF0B1512)],
];

LinearGradient playerGradient(String seedId) {
  final palette = kPlayerPalettes[seedId.hashCode.abs() % kPlayerPalettes.length];
  return LinearGradient(
    colors: palette,
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

ThemeData buildAppTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final base = ColorScheme.fromSeed(
    seedColor: const Color(0xFF7C6BFF),
    brightness: brightness,
  );
  final scheme = isDark
      ? base.copyWith(
          primary: const Color(0xFFA79BFF),
          onPrimary: const Color(0xFF150D3F),
          primaryContainer: const Color(0xFF3A2F86),
          onPrimaryContainer: const Color(0xFFE7E2FF),
          secondary: const Color(0xFFFF8FCB),
          onSecondary: const Color(0xFF400B28),
          secondaryContainer: const Color(0xFF55234A),
          onSecondaryContainer: const Color(0xFFFFD9EC),
          tertiary: const Color(0xFF4CE3C8),
          onTertiary: const Color(0xFF00382F),
          tertiaryContainer: const Color(0xFF0A5246),
          onTertiaryContainer: const Color(0xFFB5F5E8),
          surface: const Color(0xFF0D0C13),
          onSurface: const Color(0xFFEDEBF5),
          onSurfaceVariant: const Color(0xFFB9B4C8),
          surfaceContainerLowest: const Color(0xFF08070D),
          surfaceContainerLow: const Color(0xFF121019),
          surfaceContainer: const Color(0xFF17151F),
          surfaceContainerHigh: const Color(0xFF1F1C2B),
          surfaceContainerHighest: const Color(0xFF292536),
          outline: const Color(0xFF8A8499),
          outlineVariant: const Color(0xFF343043),
          error: const Color(0xFFFF8A8A),
          onError: const Color(0xFF3B0909),
        )
      : base.copyWith(
          surface: const Color(0xFFFAF9FE),
          onSurface: const Color(0xFF1A1823),
          surfaceContainerLowest: const Color(0xFFFFFFFF),
          surfaceContainerLow: const Color(0xFFF4F2FB),
          surfaceContainer: const Color(0xFFEFEDF8),
          surfaceContainerHigh: const Color(0xFFE9E6F4),
          surfaceContainerHighest: const Color(0xFFE2DFEF),
        );

  final isDarkTheme = brightness == Brightness.dark;
  final trackColor = scheme.onSurface.withValues(alpha: 0.16);
  final textTheme = ThemeData(brightness: brightness).textTheme.apply(
        bodyColor: scheme.onSurface,
        displayColor: scheme.onSurface,
      );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    textTheme: textTheme,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: _SoftPageTransitionsBuilder(),
        TargetPlatform.iOS: _SoftPageTransitionsBuilder(),
        TargetPlatform.linux: _DesktopPageTransitionsBuilder(),
        TargetPlatform.windows: _DesktopPageTransitionsBuilder(),
        TargetPlatform.macOS: _SoftPageTransitionsBuilder(),
        TargetPlatform.fuchsia: _SoftPageTransitionsBuilder(),
      },
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 4,
      activeTrackColor: isDarkTheme ? Colors.white : scheme.primary,
      inactiveTrackColor: isDarkTheme ? Colors.white.withValues(alpha: 0.18) : trackColor,
      disabledActiveTrackColor: scheme.primary.withValues(alpha: 0.3),
      thumbColor: isDarkTheme ? Colors.white : scheme.primary,
      overlayColor: (isDarkTheme ? Colors.white : scheme.primary).withValues(alpha: 0.12),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, disabledThumbRadius: 4),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      trackShape: const RoundedRectSliderTrackShape(),
      padding: const EdgeInsets.symmetric(horizontal: 0),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: isDark ? const Color(0xFF2C2839) : const Color(0xFF262232),
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w500),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      width: 520,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      hintStyle: TextStyle(color: scheme.onSurfaceVariant.withValues(alpha: 0.85), fontWeight: FontWeight.w400),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: scheme.primary.withValues(alpha: 0.65), width: 1.4),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primary.withValues(alpha: 0.18),
      height: 64,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11.5,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 24,
          color: states.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surfaceContainerLowest,
      indicatorColor: scheme.primary.withValues(alpha: 0.18),
      indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      selectedIconTheme: IconThemeData(color: scheme.primary, size: 24),
      unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant, size: 24),
      selectedLabelTextStyle: TextStyle(color: scheme.primary, fontWeight: FontWeight.w700, fontSize: 12),
      unselectedLabelTextStyle: TextStyle(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w500, fontSize: 12),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainer,
      modalBackgroundColor: scheme.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: Colors.black.withValues(alpha: 0.55),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      showDragHandle: false,
      clipBehavior: Clip.antiAlias,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: scheme.onSurface),
      contentTextStyle: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
    ),
    dividerTheme: DividerThemeData(color: scheme.onSurface.withValues(alpha: 0.08), thickness: 1, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.onSurface.withValues(alpha: 0.1),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      selectedColor: scheme.primary.withValues(alpha: 0.24),
      side: BorderSide.none,
      labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: scheme.onSurface),
      secondaryLabelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: scheme.primary),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
      showCheckmark: false,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        side: BorderSide(color: scheme.outlineVariant),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: scheme.onSurfaceVariant,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
}

/// Shared route transition: a quick fade with a subtle rise and scale, used for
/// album/artist/playlist pages on every platform.
class _SoftPageTransitionsBuilder extends PageTransitionsBuilder {
  const _SoftPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: Tween<double>(begin: 0, end: 1).animate(curved),
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 0.028), end: Offset.zero).animate(curved),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.985, end: 1).animate(curved),
          child: child,
        ),
      ),
    );
  }
}

/// Desktop-only (Linux/Windows) route transition: the incoming page rises and
/// scales in with a soft fade, while the page underneath gently recedes.
class _DesktopPageTransitionsBuilder extends PageTransitionsBuilder {
  const _DesktopPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final incoming = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutQuart,
      reverseCurve: Curves.easeInCubic,
    );
    final outgoing = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: Tween<double>(begin: 0, end: 1).animate(incoming),
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0.024, 0.02), end: Offset.zero).animate(incoming),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.972, end: 1).animate(incoming),
          child: FadeTransition(
            opacity: Tween<double>(begin: 1, end: 0.72).animate(outgoing),
            child: ScaleTransition(
              scale: Tween<double>(begin: 1, end: 0.975).animate(outgoing),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
