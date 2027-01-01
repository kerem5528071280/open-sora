import 'dart:io';

import 'package:flutter/material.dart';

/// GNOME desktop (Linux/Windows) builds use the Adwaita design language and
/// follow the system light/dark preference by default.
bool get isAdwaitaDesktop => Platform.isLinux || Platform.isWindows;

const Color kAdwaitaBlue = Color(0xFF3584E4);
const Color kAdwaitaBlueHover = Color(0xFF62A0EA);
const Color kAdwaitaLightLink = Color(0xFF1C71D8);
const Color kLinerMint = Color(0xFF9FF5D2);
const Color kLinerMintDeep = Color(0xFF6EE7B7);
const Color kLinerMintInk = Color(0xFF052419);
const Color kLinerNight = Color(0xFF0C1110);

const LinearGradient kAdwaitaBrandGradient = LinearGradient(
  colors: [Color(0xFF3584E4), Color(0xFF62A0EA)],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

const LinearGradient kLinerBrandGradient = LinearGradient(
  colors: [Color(0xFF9FF5D2), Color(0xFF5ED6B0)],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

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

LinearGradient brandGradientFor(BuildContext context) {
  if (!isAdwaitaDesktop) return kBrandGradient;
  return Theme.of(context).brightness == Brightness.dark ? kLinerBrandGradient : kAdwaitaBrandGradient;
}

Color brandAccentFor(BuildContext context) {
  if (!isAdwaitaDesktop) return kAccentViolet;
  return Theme.of(context).brightness == Brightness.dark ? kLinerMint : kAdwaitaBlue;
}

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
  if (isAdwaitaDesktop) return _buildAdwaitaTheme(brightness);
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

ThemeData _buildAdwaitaTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  // GNOME Adwaita light uses blue; the dark desktop variant adopts the
  // Liner-inspired deep green + mint accent palette.
  final accentBg = dark ? kLinerMint : kAdwaitaBlue;
  final accentFg = dark ? kLinerMintInk : Colors.white;
  final scheme = ColorScheme.fromSeed(seedColor: accentBg, brightness: brightness).copyWith(
    primary: accentBg,
    onPrimary: accentFg,
    primaryContainer: dark ? const Color(0xFF173D30) : const Color(0xFFD6E6FA),
    onPrimaryContainer: dark ? const Color(0xFFC8FFE9) : const Color(0xFF0B356B),
    secondary: dark ? const Color(0xFF7CE0BD) : accentBg,
    onSecondary: accentFg,
    secondaryContainer: dark ? const Color(0xFF173D30) : const Color(0xFFD6E6FA),
    onSecondaryContainer: dark ? const Color(0xFFC8FFE9) : const Color(0xFF0B356B),
    tertiary: dark ? const Color(0xFFFFD58A) : const Color(0xFF26A269),
    onTertiary: dark ? const Color(0xFF3B2600) : Colors.white,
    tertiaryContainer: dark ? const Color(0xFF4A3510) : const Color(0xFFD8F0E4),
    onTertiaryContainer: dark ? const Color(0xFFFFE3B0) : const Color(0xFF0B3B29),
    error: dark ? const Color(0xFFFF7B72) : const Color(0xFFE01B24),
    onError: dark ? const Color(0xFF4A0B0B) : Colors.white,
    errorContainer: dark ? const Color(0xFF5C1A1C) : const Color(0xFFFADBDC),
    onErrorContainer: dark ? const Color(0xFFFFDADA) : const Color(0xFF5C1A1C),
    surface: dark ? const Color(0xFF0C1110) : const Color(0xFFFAFAFA),
    onSurface: dark ? const Color(0xFFECF6F1) : const Color(0xFF1D1D1D),
    onSurfaceVariant: dark ? const Color(0xFFA9BCB3) : const Color(0xFF5E5C64),
    surfaceContainerLowest: dark ? const Color(0xFF080D0B) : const Color(0xFFFFFFFF),
    surfaceContainerLow: dark ? const Color(0xFF121B17) : const Color(0xFFFFFFFF),
    surfaceContainer: dark ? const Color(0xFF16231D) : const Color(0xFFF2F2F2),
    surfaceContainerHigh: dark ? const Color(0xFF1C2C25) : const Color(0xFFEBEBEB),
    surfaceContainerHighest: dark ? const Color(0xFF24372E) : const Color(0xFFE0E0E0),
    outline: dark ? const Color(0xFF6F8A7D) : const Color(0xFF8C8C8C),
    outlineVariant: dark ? const Color(0xFF24362E) : const Color(0xFFD6D6D6),
    surfaceTint: Colors.transparent,
  );

  final headerBg = dark ? const Color(0xFF101915) : const Color(0xFFEBEBEB);
  final sidebarBg = dark ? const Color(0xFF090E0C) : const Color(0xFFEBEBEB);
  final dialogBg = dark ? const Color(0xFF17241E) : const Color(0xFFFFFFFF);
  final inputBg = dark ? const Color(0xFF0D1411) : const Color(0xFFFFFFFF);
  final accentText = dark ? kLinerMint : kAdwaitaLightLink;
  final borderColor = scheme.outlineVariant.withValues(alpha: dark ? 0.8 : 0.9);
  final hoverColor = scheme.onSurface.withValues(alpha: dark ? 0.08 : 0.055);
  final fontFamily = 'Adwaita Sans';
  const fontFallback = <String>['Cantarell', 'Inter', 'Ubuntu', 'Segoe UI', 'sans-serif'];

  final baseText = ThemeData(brightness: brightness).textTheme.apply(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
        bodyColor: scheme.onSurface,
        displayColor: scheme.onSurface,
      );

  final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
  final controlText = TextStyle(fontFamily: fontFamily, fontFamilyFallback: fontFallback, fontSize: 13.5, fontWeight: FontWeight.w600);

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    canvasColor: scheme.surface,
    fontFamily: fontFamily,
    fontFamilyFallback: fontFallback,
    visualDensity: VisualDensity.standard,
    splashFactory: NoSplash.splashFactory,
    hoverColor: hoverColor,
    highlightColor: scheme.primary.withValues(alpha: 0.10),
    textTheme: baseText,
    primaryTextTheme: baseText.apply(bodyColor: Colors.white, displayColor: Colors.white),
    iconTheme: IconThemeData(color: scheme.onSurfaceVariant, size: 22),
    appBarTheme: AppBarTheme(
      backgroundColor: headerBg,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: true,
      toolbarHeight: 52,
      iconTheme: IconThemeData(color: scheme.onSurface, size: 22),
      actionsIconTheme: IconThemeData(color: scheme.onSurface, size: 22),
      titleTextStyle: TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
        fontSize: 15.5,
        fontWeight: FontWeight.w700,
        color: scheme.onSurface,
      ),
      shape: Border(bottom: BorderSide(color: borderColor, width: 1)),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: sidebarBg,
      indicatorColor: accentBg.withValues(alpha: dark ? 0.18 : 0.16),
      indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      selectedIconTheme: IconThemeData(color: accentText, size: 22),
      unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant, size: 22),
      selectedLabelTextStyle: TextStyle(fontFamily: fontFamily, fontFamilyFallback: fontFallback, color: accentText, fontWeight: FontWeight.w600, fontSize: 13),
      unselectedLabelTextStyle: TextStyle(fontFamily: fontFamily, fontFamilyFallback: fontFallback, color: scheme.onSurfaceVariant, fontWeight: FontWeight.w500, fontSize: 13),
      minWidth: 72,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: sidebarBg,
      surfaceTintColor: Colors.transparent,
      indicatorColor: accentBg.withValues(alpha: dark ? 0.18 : 0.16),
      height: 64,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: fontFamily,
          fontFamilyFallback: fontFallback,
          fontSize: 11.5,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? accentText : scheme.onSurfaceVariant,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 22,
          color: states.contains(WidgetState.selected) ? accentText : scheme.onSurfaceVariant,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: inputBg,
      hintStyle: TextStyle(fontFamily: fontFamily, fontFamilyFallback: fontFallback, color: scheme.onSurfaceVariant.withValues(alpha: 0.75), fontWeight: FontWeight.w400),
      labelStyle: TextStyle(fontFamily: fontFamily, fontFamilyFallback: fontFallback, color: scheme.onSurfaceVariant),
      floatingLabelStyle: TextStyle(fontFamily: fontFamily, fontFamilyFallback: fontFallback, color: accentText),
      prefixIconColor: scheme.onSurfaceVariant,
      suffixIconColor: scheme.onSurfaceVariant,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: borderColor)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: borderColor)),
      disabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: borderColor.withValues(alpha: 0.5))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: accentBg, width: 2)),
      errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: scheme.error)),
      focusedErrorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: scheme.error, width: 2)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? accentBg.withValues(alpha: 0.45) : accentBg,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? accentFg.withValues(alpha: 0.6) : accentFg,
        ),
        overlayColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.pressed) ? Colors.black.withValues(alpha: 0.14) : Colors.white.withValues(alpha: 0.12),
        ),
        elevation: const WidgetStatePropertyAll(0),
        shadowColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(buttonShape),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16, vertical: 9)),
        minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: WidgetStatePropertyAll(controlText),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStatePropertyAll(accentBg),
        foregroundColor: WidgetStatePropertyAll(accentFg),
        overlayColor: WidgetStatePropertyAll(Colors.white.withValues(alpha: 0.12)),
        elevation: const WidgetStatePropertyAll(0),
        shadowColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(buttonShape),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16, vertical: 9)),
        minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: WidgetStatePropertyAll(controlText),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.pressed)) return scheme.primary.withValues(alpha: 0.14);
          if (states.contains(WidgetState.hovered)) return scheme.onSurface.withValues(alpha: 0.07);
          return scheme.onSurface.withValues(alpha: dark ? 0.05 : 0.035);
        }),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? scheme.onSurface.withValues(alpha: 0.45) : scheme.onSurface,
        ),
        overlayColor: WidgetStatePropertyAll(scheme.primary.withValues(alpha: 0.08)),
        side: WidgetStatePropertyAll(BorderSide(color: borderColor)),
        shape: WidgetStatePropertyAll(buttonShape),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16, vertical: 9)),
        minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: WidgetStatePropertyAll(controlText),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? scheme.onSurface.withValues(alpha: 0.4) : accentText,
        ),
        overlayColor: WidgetStatePropertyAll(accentBg.withValues(alpha: 0.10)),
        shape: WidgetStatePropertyAll(buttonShape),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
        minimumSize: const WidgetStatePropertyAll(Size(0, 34)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: WidgetStatePropertyAll(controlText),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? scheme.onSurface.withValues(alpha: 0.35) : scheme.onSurface,
        ),
        overlayColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.hovered) ? hoverColor : accentBg.withValues(alpha: 0.12),
        ),
        shape: WidgetStatePropertyAll(buttonShape),
        minimumSize: const WidgetStatePropertyAll(Size(34, 34)),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(5)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? accentBg.withValues(alpha: dark ? 0.30 : 0.15) : Colors.transparent,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? accentText : scheme.onSurface,
        ),
        overlayColor: WidgetStatePropertyAll(accentBg.withValues(alpha: 0.10)),
        side: WidgetStatePropertyAll(BorderSide(color: borderColor)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
        elevation: const WidgetStatePropertyAll(0),
        textStyle: WidgetStatePropertyAll(controlText),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled) ? scheme.onSurface.withValues(alpha: 0.5) : (dark ? kLinerMintInk : Colors.white),
      ),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return scheme.onSurface.withValues(alpha: 0.08);
        if (states.contains(WidgetState.selected)) return accentBg;
        return dark ? Colors.white.withValues(alpha: 0.15) : Colors.black.withValues(alpha: 0.12);
      }),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? accentBg : Colors.transparent),
      checkColor: WidgetStatePropertyAll(accentFg),
      side: BorderSide(color: scheme.outline, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? accentBg : scheme.outline),
      overlayColor: WidgetStatePropertyAll(accentBg.withValues(alpha: 0.10)),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 4,
      activeTrackColor: accentBg,
      inactiveTrackColor: dark ? Colors.white.withValues(alpha: 0.18) : Colors.black.withValues(alpha: 0.12),
      disabledActiveTrackColor: accentBg.withValues(alpha: 0.3),
      thumbColor: accentBg,
      disabledThumbColor: accentBg.withValues(alpha: 0.4),
      overlayColor: accentBg.withValues(alpha: 0.14),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7, disabledThumbRadius: 5),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      trackShape: const RoundedRectSliderTrackShape(),
      padding: const EdgeInsets.symmetric(horizontal: 0),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      selectedColor: accentBg.withValues(alpha: dark ? 0.30 : 0.15),
      disabledColor: scheme.onSurface.withValues(alpha: 0.05),
      side: BorderSide(color: borderColor),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      labelStyle: TextStyle(fontFamily: fontFamily, fontFamilyFallback: fontFallback, fontSize: 13, fontWeight: FontWeight.w500, color: scheme.onSurface),
      secondaryLabelStyle: TextStyle(fontFamily: fontFamily, fontFamilyFallback: fontFallback, fontSize: 13, fontWeight: FontWeight.w600, color: accentText),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      showCheckmark: false,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: dialogBg,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: borderColor)),
      titleTextStyle: TextStyle(fontFamily: fontFamily, fontFamilyFallback: fontFallback, fontSize: 15.5, fontWeight: FontWeight.w700, color: scheme.onSurface),
      contentTextStyle: TextStyle(fontFamily: fontFamily, fontFamilyFallback: fontFallback, fontSize: 13.5, height: 1.4, color: scheme.onSurfaceVariant),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: dialogBg,
      modalBackgroundColor: dialogBg,
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: Colors.black.withValues(alpha: 0.35),
      elevation: 0,
      modalElevation: 0,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(12))),
      clipBehavior: Clip.antiAlias,
      showDragHandle: false,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? const Color(0xFF36363A) : const Color(0xFF2D2D31),
      contentTextStyle: TextStyle(fontFamily: fontFamily, fontFamilyFallback: fontFallback, color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w500),
      actionTextColor: dark ? kLinerMint : const Color(0xFFA8CCFF),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: Colors.white.withValues(alpha: 0.10))),
      elevation: 4,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      width: 440,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: dialogBg,
      surfaceTintColor: Colors.transparent,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: borderColor)),
      textStyle: TextStyle(fontFamily: fontFamily, fontFamilyFallback: fontFallback, color: scheme.onSurface, fontSize: 13.5),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(dialogBg),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(4),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: borderColor))),
        side: WidgetStatePropertyAll(BorderSide(color: borderColor)),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF1A1A1E) : const Color(0xFF2D2D31),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      textStyle: TextStyle(fontFamily: fontFamily, fontFamilyFallback: fontFallback, color: Colors.white, fontSize: 12),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      waitDuration: const Duration(milliseconds: 350),
    ),
    dividerTheme: DividerThemeData(color: borderColor, thickness: 1, space: 1),
    listTileTheme: ListTileThemeData(
      iconColor: scheme.onSurfaceVariant,
      textColor: scheme.onSurface,
      selectedColor: accentText,
      selectedTileColor: accentBg.withValues(alpha: 0.12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      titleTextStyle: TextStyle(fontFamily: fontFamily, fontFamilyFallback: fontFallback, fontSize: 14, fontWeight: FontWeight.w500, color: scheme.onSurface),
      subtitleTextStyle: TextStyle(fontFamily: fontFamily, fontFamilyFallback: fontFallback, fontSize: 12.5, height: 1.3, color: scheme.onSurfaceVariant),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: accentBg,
      linearTrackColor: scheme.outlineVariant.withValues(alpha: dark ? 0.55 : 0.8),
      circularTrackColor: scheme.outlineVariant.withValues(alpha: 0.5),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: accentBg,
      selectionColor: accentBg.withValues(alpha: 0.28),
      selectionHandleColor: accentBg,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(6),
      radius: const Radius.circular(3),
      crossAxisMargin: 2,
      mainAxisMargin: 2,
      thumbColor: WidgetStatePropertyAll(scheme.onSurface.withValues(alpha: 0.25)),
      interactive: false,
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
