import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../theme.dart';

/// Shared Hero tag for the currently playing track's artwork (mini player ↔
/// full player flight).
String trackArtHeroTag(String videoId) => 'track-art-$videoId';

/// Custom Hero flight: scales the destination/source artwork with a FittedBox
/// so the fixed-size cover fits the interpolated flight rect smoothly.
Widget coverHeroFlightShuttleBuilder(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection flightDirection,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  final hero = (flightDirection == HeroFlightDirection.push ? toHeroContext.widget : fromHeroContext.widget) as Hero;
  return FittedBox(fit: BoxFit.cover, child: hero.child);
}

/// Album art with a graceful gradient fallback while loading / on errors.
class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    required this.url,
    required this.size,
    this.radius = 12,
    this.circle = false,
    this.fit = BoxFit.cover,
    this.fallbackIcon = Icons.music_note_rounded,
  });

  final String url;
  final double size;
  final double radius;
  final bool circle;
  final BoxFit fit;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheSize = (size * dpr).clamp(64, 1024).toDouble().round();
    final fallback = _CoverFallback(seed: url, size: size, icon: fallbackIcon, scheme: scheme);
    return ClipRRect(
      borderRadius: BorderRadius.circular(circle ? size / 2 : radius),
      child: SizedBox(
        width: size,
        height: size,
        child: url.trim().isEmpty
            ? fallback
            : CachedNetworkImage(
                imageUrl: url,
                fit: fit,
                memCacheWidth: cacheSize,
                memCacheHeight: cacheSize,
                fadeInDuration: const Duration(milliseconds: 240),
                fadeOutDuration: const Duration(milliseconds: 120),
                placeholder: (_, __) => fallback,
                errorWidget: (_, __, ___) => fallback,
              ),
      ),
    );
  }
}

class _CoverFallback extends StatelessWidget {
  const _CoverFallback({
    required this.seed,
    required this.size,
    required this.icon,
    required this.scheme,
  });

  final String seed;
  final double size;
  final IconData icon;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final hue = (seed.hashCode.abs() % 360).toDouble();
    final c1 = HSLColor.fromAHSL(1, hue, 0.42, 0.34).toColor();
    final c2 = HSLColor.fromAHSL(1, (hue + 48) % 360, 0.46, 0.2).toColor();
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [c1, c2], begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      child: Center(
        child: Icon(icon, size: (size * 0.38).clamp(14, 120).toDouble(), color: Colors.white.withValues(alpha: 0.6)),
      ),
    );
  }
}

/// OpenSora wordmark with a gradient on "Sora".
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({super.key, this.fontSize = 22});

  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.5,
      color: Theme.of(context).colorScheme.onSurface,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Open', style: style),
        ShaderMask(
          shaderCallback: (bounds) => brandGradientFor(context).createShader(bounds),
          blendMode: BlendMode.srcIn,
          child: Text('Sora', style: style.copyWith(color: Colors.white)),
        ),
      ],
    );
  }
}

/// Small gradient app glyph (used in the rail, splash and empty states).
class BrandGlyph extends StatelessWidget {
  const BrandGlyph({super.key, this.size = 36});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: brandGradientFor(context),
        borderRadius: BorderRadius.circular(isAdwaitaDesktop ? size * 0.24 : size * 0.3),
        boxShadow: [
          BoxShadow(
            color: brandAccentFor(context).withValues(alpha: isAdwaitaDesktop ? 0.28 : 0.35),
            blurRadius: size * (isAdwaitaDesktop ? 0.25 : 0.4),
            offset: Offset(0, size * (isAdwaitaDesktop ? 0.08 : 0.12)),
          ),
        ],
      ),
      child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: size * 0.62),
    );
  }
}
