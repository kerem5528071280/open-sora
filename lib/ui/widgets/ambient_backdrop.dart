import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../core/cover_palette.dart';
import 'desktop_motion.dart';

/// Rich animated now-playing backdrop.
///
/// Layers a slowly drifting aurora (album-palette blobs), twinkling particles
/// and reactive wave ribbons over a dark gradient derived from the album art.
/// On Linux and Windows desktop builds the scene is also pointer-reactive:
/// the aurora parallaxes and a soft spotlight follows the cursor.
/// When [effectsEnabled] is false only the static gradient + readability
/// vignette remain, and the ticker is stopped.
class AmbientBackdrop extends StatefulWidget {
  const AmbientBackdrop({
    super.key,
    required this.trackId,
    required this.thumbnail,
    required this.fallbackGradient,
    required this.playing,
    required this.effectsEnabled,
    this.intensity = 1.0,
    this.showWave = true,
    this.darkness = 0.0,
  });

  final String trackId;
  final String thumbnail;
  final LinearGradient fallbackGradient;
  final bool playing;
  final bool effectsEnabled;

  /// Scales glow strength / particle size (1.0 for the player).
  final double intensity;

  /// Draws the flowing wave ribbons near the bottom.
  final bool showWave;

  /// Extra black veil over the ambient layer (0 = vivid, higher = calmer).
  final double darkness;

  @override
  State<AmbientBackdrop> createState() => _AmbientBackdropState();
}

class _AmbientBackdropState extends State<AmbientBackdrop> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  final ValueNotifier<Offset?> _pointer = ValueNotifier<Offset?>(null);
  CoverPaletteColors? _palette;
  String _paletteUrl = '';
  int _paletteGeneration = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(seconds: 18));
    _loadPalette();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant AmbientBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.thumbnail != widget.thumbnail || _paletteUrl != widget.thumbnail) {
      _loadPalette();
    }
    _syncAnimation();
  }

  void _syncAnimation() {
    final shouldRun = widget.effectsEnabled && widget.playing;
    if (shouldRun && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!shouldRun && _controller.isAnimating) {
      _controller.stop();
    }
  }

  void _loadPalette() {
    final url = widget.thumbnail.trim();
    _paletteUrl = url;
    final generation = ++_paletteGeneration;
    final cached = CoverPalette.cached(url);
    if (cached != null) {
      _palette = cached;
      return;
    }
    _palette = null;
    if (url.isEmpty) return;
    CoverPalette.forUrl(url).then((palette) {
      if (!mounted || generation != _paletteGeneration) return;
      if (palette != null) setState(() => _palette = palette);
    });
  }

  @override
  void dispose() {
    _pointer.dispose();
    _controller.dispose();
    super.dispose();
  }

  List<Color> _backgroundColors(BuildContext context) {
    final palette = _palette;
    if (palette != null) return palette.background;
    final colors = widget.fallbackGradient.colors;
    if (colors.length >= 3) return colors.sublist(0, 3);
    return [...colors, ...colors, ...colors].sublist(0, 3);
  }

  List<Color> _glowColors(BuildContext context) {
    final palette = _palette;
    if (palette != null) return palette.glows;
    final scheme = Theme.of(context).colorScheme;
    return [
      for (final c in widget.fallbackGradient.colors)
        HSLColor.fromColor(c).withLightness(0.62).withSaturation(0.84).toColor(),
      scheme.primary,
      scheme.secondary,
      scheme.tertiary,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = _backgroundColors(context);
    final glows = _glowColors(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final effects = widget.effectsEnabled && !reduceMotion;
    final interactive = effects && DesktopMotion.isEnabled;
    final seed = Object.hash(widget.trackId, widget.thumbnail);

    final content = Stack(
      fit: StackFit.expand,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: colors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
        if (effects)
          RepaintBoundary(
            child: CustomPaint(
              painter: _AmbientPainter(
                animation: _controller,
                pointer: interactive ? _pointer : null,
                desktop: interactive,
                glowColors: glows,
                seed: seed,
                intensity: widget.intensity,
                showWave: widget.showWave,
                playing: widget.playing,
              ),
              child: const SizedBox.expand(),
            ),
          ),
        if (widget.darkness > 0)
          IgnorePointer(
            child: ColoredBox(color: Colors.black.withValues(alpha: widget.darkness.clamp(0.0, 1.0))),
          ),
        // Readability vignette so controls and text always stay crisp.
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x00000000), Color(0x14000000), Color(0x6B000000)],
                stops: [0.0, 0.42, 1.0],
              ),
            ),
          ),
        ),
      ],
    );

    if (!interactive) return content;

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return MouseRegion(
          opaque: false,
          onHover: (event) {
            if (!size.isFinite || size.isEmpty) return;
            _pointer.value = Offset(
              (event.localPosition.dx / size.width).clamp(0.0, 1.0).toDouble(),
              (event.localPosition.dy / size.height).clamp(0.0, 1.0).toDouble(),
            );
          },
          onExit: (_) => _pointer.value = null,
          child: content,
        );
      },
    );
  }
}

class _AmbientPainter extends CustomPainter {
  _AmbientPainter({
    required this.animation,
    required this.pointer,
    required this.desktop,
    required this.glowColors,
    required this.seed,
    required this.intensity,
    required this.showWave,
    required this.playing,
  }) : super(repaint: pointer == null ? animation : Listenable.merge([animation, pointer]));

  final Animation<double> animation;

  /// Normalized cursor position (0..1) on desktop; null on touch platforms or
  /// before the pointer enters the scene.
  final ValueListenable<Offset?>? pointer;
  final bool desktop;
  final List<Color> glowColors;
  final int seed;
  final double intensity;
  final bool showWave;
  final bool playing;

  double _hash01(int n) {
    var x = (n * 374761393 + seed * 668265263) & 0x7fffffff;
    x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff;
    return ((x ^ (x >> 16)) & 0xffff) / 65535.0;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0 || glowColors.isEmpty) return;

    final t = animation.value * 2 * math.pi;
    // Soft ~1.1 Hz "heartbeat" pulse; never strobes.
    final pulse = 0.5 + 0.5 * math.sin(t * 20);
    final energy = playing ? 1.0 : 0.45;
    final maxDim = math.max(w, h);

    // Desktop-only pointer reactivity: aurora and dust parallax around the
    // cursor with a soft palette-coloured spotlight following it.
    final cursor = desktop ? pointer?.value : null;
    final parallaxX = cursor == null ? 0.0 : (cursor.dx - 0.5) * 2;
    final parallaxY = cursor == null ? 0.0 : (cursor.dy - 0.5) * 2;

    // 1) Drifting aurora blobs.
    for (var i = 0; i < 5; i++) {
      final color = glowColors[i % glowColors.length];
      final phase = _hash01(i * 7 + 1) * 2 * math.pi;
      final dir = i.isEven ? 1.0 : -1.0;
      final baseX = w * (0.5 + 0.36 * math.sin(t + phase + i * 0.72)) + (i.isEven ? -0.12 : 0.12) * w;
      final baseY = h * (0.45 + 0.33 * math.cos(t * dir + phase * 1.3 + i * 0.5));
      final depth = 0.55 + 0.45 * _hash01(i * 11 + 5);
      final cx = baseX + parallaxX * w * 0.042 * depth;
      final cy = baseY + parallaxY * h * 0.036 * depth;
      final radius = maxDim * (0.34 + 0.09 * math.sin(t * 2 + phase) + 0.05 * pulse) * intensity * (i == 0 ? 1.15 : 1.0);
      final alpha = (i == 0 ? 0.48 : 0.32) * energy * (0.86 + 0.14 * pulse);
      if (radius <= 0) continue;
      final paint = Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          Offset(cx, cy),
          radius,
          [
            color.withValues(alpha: alpha.clamp(0.0, 1.0)),
            color.withValues(alpha: (alpha * 0.45).clamp(0.0, 1.0)),
            color.withValues(alpha: 0),
          ],
          const [0.0, 0.45, 1.0],
        );
      canvas.drawCircle(Offset(cx, cy), radius, paint);
    }

    // 2) Twinkling particles floating through the scene.
    final particleCount = desktop ? 58 : 38;
    for (var i = 0; i < particleCount; i++) {
      final baseX = _hash01(i * 13 + 7);
      final baseY = _hash01(i * 13 + 9);
      final drift = 0.025 + 0.055 * _hash01(i + 77);
      final phase = _hash01(i + 55) * 2 * math.pi;
      final depth = 0.35 + 0.65 * _hash01(i * 17 + 3);
      final x = (baseX + drift * math.sin(t * (1 + i % 2) + phase)) * w + parallaxX * w * 0.022 * depth;
      final y = (baseY + drift * math.cos(t * (1 + (i + 1) % 2) + phase * 0.9)) * h + parallaxY * h * 0.022 * depth;
      final twinkle = 0.5 + 0.5 * math.sin(t * (2 + i % 3) + phase * 2);
      final r = (0.7 + 2.1 * _hash01(i + 123)) * (0.7 + 0.5 * twinkle) * math.max(1.0, w / 900) * intensity;
      final color = Color.lerp(glowColors[i % glowColors.length], Colors.white, 0.55)!
          .withValues(alpha: ((0.07 + 0.32 * twinkle) * (0.75 + 0.25 * pulse) * energy).clamp(0.0, 1.0));
      canvas.drawCircle(Offset(x, y), math.max(0.4, r), Paint()..color = color);
    }

    // 3) Soft spotlight following the desktop cursor.
    if (cursor != null) {
      final center = Offset(cursor.dx * w, cursor.dy * h);
      final radius = maxDim * (0.25 + 0.025 * pulse) * intensity;
      final spot = Color.lerp(glowColors.first, Colors.white, 0.35)!;
      final halo = glowColors.length > 1 ? glowColors[1] : glowColors.first;
      final paint = Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          center,
          radius,
          [
            spot.withValues(alpha: (0.16 * energy).clamp(0.0, 1.0)),
            halo.withValues(alpha: (0.07 * energy).clamp(0.0, 1.0)),
            halo.withValues(alpha: 0),
          ],
          const [0.0, 0.42, 1.0],
        );
      canvas.drawCircle(center, radius, paint);
      canvas.drawCircle(
        center,
        2.8,
        Paint()..color = Color.lerp(spot, Colors.white, 0.5)!.withValues(alpha: 0.55 * energy),
      );
    }

    // 4) Flowing wave ribbons along the bottom.
    if (showWave) {
      final c1 = glowColors.first;
      final c2 = glowColors.length > 1 ? glowColors[1] : glowColors.first;
      final c3 = glowColors.length > 2 ? glowColors[2] : c1;
      _drawWave(
        canvas,
        size,
        t: t,
        phase: 0,
        color: c1,
        baseY: h * 0.86,
        amp: h * 0.032 * (0.8 + 0.28 * pulse) * intensity,
        freq: 2.1,
        speed: 1,
        width: 1.6,
        alpha: 0.24 * energy,
      );
      _drawWave(
        canvas,
        size,
        t: t,
        phase: 1.7,
        color: c2,
        baseY: h * 0.9,
        amp: h * 0.042 * (0.7 + 0.35 * pulse) * intensity,
        freq: 1.55,
        speed: -1,
        width: 1.3,
        alpha: 0.16 * energy,
      );
      if (desktop) {
        _drawWave(
          canvas,
          size,
          t: t,
          phase: 3.4,
          color: c3,
          baseY: h * 0.93,
          amp: h * 0.026 * (0.75 + 0.3 * pulse) * intensity,
          freq: 1.9,
          speed: 1,
          width: 1.0,
          alpha: 0.10 * energy,
        );
      }
    }
  }

  void _drawWave(
    Canvas canvas,
    Size size, {
    required double t,
    required double phase,
    required Color color,
    required double baseY,
    required double amp,
    required double freq,
    required int speed,
    required double width,
    required double alpha,
  }) {
    final path = Path();
    const steps = 44;
    for (var i = 0; i <= steps; i++) {
      final nx = i / steps;
      final x = size.width * nx;
      final envelope = 0.35 + 0.65 * math.sin(nx * math.pi).clamp(0.0, 1.0);
      final y = baseY +
          math.sin(nx * freq * 2 * math.pi * 1.2 + t * 2 * speed + phase) * amp * envelope +
          math.sin(nx * freq * 2.7 * math.pi + t * 3 * speed + phase * 1.4) * amp * 0.32;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.6)
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(size.width, 0),
        [
          color.withValues(alpha: 0),
          color.withValues(alpha: alpha.clamp(0.0, 1.0)),
          color.withValues(alpha: alpha.clamp(0.0, 1.0)),
          color.withValues(alpha: 0),
        ],
        const [0.0, 0.2, 0.8, 1.0],
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _AmbientPainter oldDelegate) =>
      oldDelegate.animation != animation ||
      oldDelegate.pointer != pointer ||
      oldDelegate.desktop != desktop ||
      oldDelegate.seed != seed ||
      oldDelegate.intensity != intensity ||
      oldDelegate.showWave != showWave ||
      oldDelegate.playing != playing ||
      oldDelegate.glowColors.length != glowColors.length ||
      !Iterable<int>.generate(glowColors.length).every((i) => oldDelegate.glowColors[i] == glowColors[i]);
}
