import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Liner-inspired palettes: [base, glow, accent].
const List<List<Color>> kMixPalettes = [
  [Color(0xFF07110E), Color(0xFF123C2E), Color(0xFF9FF5D2)], // mint
  [Color(0xFF081020), Color(0xFF15335A), Color(0xFF8CC8FF)], // blue
  [Color(0xFF161207), Color(0xFF594614), Color(0xFFFFD58A)], // gold
  [Color(0xFF120C1E), Color(0xFF3A2260), Color(0xFFD5B8FF)], // violet
  [Color(0xFF1D0D11), Color(0xFF5C2029), Color(0xFFFFB0A3)], // coral
  [Color(0xFF071719), Color(0xFF14454A), Color(0xFF8BE8E1)], // teal
];

/// Generative dot-matrix cover art used by the "My Wave" hero and daily mix
/// cards. Styles: 0 wave blob, 1 rings, 2 diagonal waves, 3 starburst, 4 grid.
class MixArt extends StatefulWidget {
  const MixArt({
    super.key,
    this.style = 0,
    this.paletteIndex = 0,
    this.animate = false,
    this.seed = 0,
  });

  final int style;
  final int paletteIndex;
  final bool animate;
  final int seed;

  @override
  State<MixArt> createState() => _MixArtState();
}

class _MixArtState extends State<MixArt> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(seconds: 18));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant MixArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) _sync();
  }

  void _sync() {
    final run = widget.animate && !MediaQuery.disableAnimationsOf(context);
    if (run && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!run && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: _MixArtPainter(
          animation: _controller,
          style: widget.style,
          palette: kMixPalettes[widget.paletteIndex.abs() % kMixPalettes.length],
          seed: widget.seed,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _MixArtPainter extends CustomPainter {
  _MixArtPainter({
    required this.animation,
    required this.style,
    required this.palette,
    required this.seed,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final int style;
  final List<Color> palette;
  final int seed;

  double _hash(int a, int b) {
    var x = (a * 73856093) ^ (b * 19349663) ^ (seed * 83492791);
    x = (x ^ (x >> 13)) * 1274126177;
    return ((x ^ (x >> 16)) & 0xffff) / 65535.0;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;
    final rect = Offset.zero & size;
    final base = palette[0];
    final glow = palette[1];
    final accent = palette[2];
    final t = animation.value * 2 * math.pi;

    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [base, Color.lerp(base, glow, 0.72)!, base],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(rect),
    );

    // Soft aurora glow behind the dot pattern.
    for (var i = 0; i < 2; i++) {
      final cx = w * (i == 0 ? 0.68 + 0.05 * math.sin(t + 0.3) : 0.22 + 0.04 * math.cos(t * 0.8));
      final cy = h * (i == 0 ? 0.48 + 0.05 * math.cos(t * 0.9) : 0.72 + 0.04 * math.sin(t * 0.7));
      final radius = math.max(w, h) * (i == 0 ? 0.62 : 0.42);
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [glow.withValues(alpha: i == 0 ? 0.62 : 0.42), glow.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: radius));
      canvas.drawCircle(Offset(cx, cy), radius, paint);
    }

    final isHero = style % 5 == 0;
    final spacing = math.max(isHero ? 9.0 : 7.5, math.min(w, h) / (isHero ? 25 : 18));
    final cols = (w / spacing).ceil() + 1;
    final rows = (h / spacing).ceil() + 1;
    final paint = Paint();

    for (var iy = 0; iy < rows; iy++) {
      for (var ix = 0; ix < cols; ix++) {
        final nx = (ix + 0.5) / cols;
        final ny = (iy + 0.5) / rows;
        double intensity;
        switch (style % 5) {
          case 0:
            final dx = (nx - 0.60) / 0.33;
            final dy = (ny - 0.50) / 0.34;
            final blob = math.exp(-(dx * dx + dy * dy));
            final wave = 0.5 + 0.5 * math.sin(nx * 11.5 + ny * 3.2 + t * 0.7 + math.sin(ny * 8 + t * 0.45) * 2.2);
            intensity = blob * (0.22 + 0.78 * wave);
            // Sparse drifting specks around the main wave.
            final sparkle = _hash(ix, iy);
            if (sparkle > 0.965) {
              intensity = math.max(intensity, 0.28 + 0.18 * math.sin(t + sparkle * 20));
            }
          case 1:
            final dx = nx - 0.5;
            final dy = ny - 0.52;
            final dist = math.sqrt(dx * dx + dy * dy);
            final ring = math.pow(math.max(0.0, math.sin(dist * 34 - t * 1.2)), 2).toDouble();
            intensity = ring * math.max(0.0, 1.0 - dist * 1.55);
          case 2:
            final v = math.sin((nx + ny) * 9.5 - t * 1.05 + math.sin((nx - ny) * 6 + t * 0.6) * 1.5);
            intensity = math.pow(v * 0.5 + 0.5, 3).toDouble() * 0.95;
          case 3:
            final dx = nx - 0.5;
            final dy = ny - 0.5;
            final dist = math.sqrt(dx * dx + dy * dy);
            final angle = math.atan2(dy, dx);
            final rays = math.pow(math.max(0.0, math.sin(angle * 8 + t * 0.35)), 3).toDouble();
            intensity = rays * math.max(0.0, 1.0 - dist * 1.45);
          default:
            final v = (0.5 + 0.5 * math.sin(nx * 11 + t * 0.55)) * (0.5 + 0.5 * math.sin(ny * 8.5 - t * 0.4));
            intensity = v * v * 1.1;
        }
        intensity = intensity.clamp(0.0, 1.0);
        if (intensity < 0.055) continue;
        final x = (ix + 0.5) / cols * w;
        final y = (iy + 0.5) / rows * h;
        final radius = spacing * (0.12 + 0.26 * intensity);
        final color = Color.lerp(accent, Colors.white, 0.32 * intensity)!;
        paint.color = color.withValues(alpha: (0.10 + 0.82 * intensity).clamp(0.0, 1.0));
        canvas.drawCircle(Offset(x, y), math.max(0.5, radius), paint);
      }
    }

    // Subtle bottom vignette so labels/cards stay readable.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.30)],
          stops: const [0.55, 1.0],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _MixArtPainter oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.seed != seed ||
      oldDelegate.palette != palette ||
      oldDelegate.animation != animation;
}
