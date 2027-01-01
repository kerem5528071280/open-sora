import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show HSLColor;
import 'package:http/http.dart' as http;

/// Colors extracted from album art, tuned for the now-playing ambient visuals.
class CoverPaletteColors {
  const CoverPaletteColors({
    required this.dominant,
    required this.accent1,
    required this.accent2,
    required this.accent3,
  });

  final ui.Color dominant;
  final ui.Color accent1;
  final ui.Color accent2;
  final ui.Color accent3;

  static const List<double> _brandHues = [252, 328, 170, 28];

  /// Three dark, moody gradient stops for the player background.
  List<ui.Color> get background => [
        _tone(dominant, lightness: 0.20, saturation: 0.60, fallbackHue: _brandHues[0]),
        _tone(accent1, lightness: 0.25, saturation: 0.66, fallbackHue: _brandHues[1]),
        _tone(dominant, lightness: 0.065, saturation: 0.48, fallbackHue: _brandHues[0]),
      ];

  /// Bright luminous colors for blobs, glows, orbit ring and waves.
  List<ui.Color> get glows => [
        _tone(accent1, lightness: 0.60, saturation: 0.86, fallbackHue: _brandHues[1]),
        _tone(accent2, lightness: 0.58, saturation: 0.80, fallbackHue: _brandHues[2]),
        _tone(accent3, lightness: 0.62, saturation: 0.78, fallbackHue: _brandHues[3]),
        _tone(dominant, lightness: 0.52, saturation: 0.84, fallbackHue: _brandHues[0]),
      ];

  static ui.Color _tone(ui.Color color, {required double lightness, required double saturation, required double fallbackHue}) {
    final hsl = HSLColor.fromColor(color);
    if (hsl.saturation < 0.10) {
      // Near-grayscale art: fall back to the OpenSora brand hues.
      return HSLColor.fromAHSL(1, fallbackHue, saturation, lightness).toColor();
    }
    return hsl.withLightness(lightness.clamp(0.0, 1.0)).withSaturation(saturation.clamp(0.0, 1.0)).toColor();
  }
}

/// Fetches album art (tiny decode) and extracts a small vibrant palette.
/// Results are cached per URL, in-flight requests are shared.
class CoverPalette {
  CoverPalette._();

  static const String _userAgent = 'OpenSora/0.1.2 (Flutter; cover palette)';
  static final Map<String, CoverPaletteColors?> _cache = {};
  static final Map<String, Future<CoverPaletteColors?>> _inflight = {};

  static CoverPaletteColors? cached(String url) => _cache[url];

  static Future<CoverPaletteColors?> forUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return Future.value(null);
    if (_cache.containsKey(trimmed)) return Future.value(_cache[trimmed]);
    final existing = _inflight[trimmed];
    if (existing != null) return existing;
    final future = _fetch(trimmed).then((palette) {
      _cache[trimmed] = palette;
      return palette;
    }).whenComplete(() => _inflight.remove(trimmed));
    _inflight[trimmed] = future;
    return future;
  }

  static Future<CoverPaletteColors?> _fetch(String url) async {
    final client = http.Client();
    try {
      final res = await client
          .get(Uri.parse(url), headers: {'User-Agent': _userAgent})
          .timeout(const Duration(seconds: 7));
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;
      final codec = await ui.instantiateImageCodec(res.bodyBytes, targetWidth: 28, targetHeight: 28);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      if (data == null) return null;
      return colorsFromRgba(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  /// Extracts a dominant color plus up to three distinct vibrant accents from
  /// RGBA pixel data.
  static CoverPaletteColors? colorsFromRgba(Uint8List bytes) {
    if (bytes.length < 4) return null;
    final scores = <int, double>{};
    final sumR = <int, double>{};
    final sumG = <int, double>{};
    final sumB = <int, double>{};
    var avgR = 0.0, avgG = 0.0, avgB = 0.0;
    var avgWeight = 0.0;

    for (var i = 0; i + 3 < bytes.length; i += 4) {
      final r = bytes[i], g = bytes[i + 1], b = bytes[i + 2], a = bytes[i + 3];
      if (a < 40) continue;
      final maxC = math.max(r, math.max(g, b));
      final minC = math.min(r, math.min(g, b));
      final sat = maxC == 0 ? 0.0 : (maxC - minC) / maxC;
      final lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0;
      // Vivid, mid-bright pixels contribute more than near-black/white ones.
      final weight = 0.25 + 0.75 * sat * (1.0 - (lum - 0.55).abs() * 1.2).clamp(0.0, 1.0);
      final key = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
      scores[key] = (scores[key] ?? 0) + weight;
      sumR[key] = (sumR[key] ?? 0) + r * weight;
      sumG[key] = (sumG[key] ?? 0) + g * weight;
      sumB[key] = (sumB[key] ?? 0) + b * weight;
      avgR += r * weight;
      avgG += g * weight;
      avgB += b * weight;
      avgWeight += weight;
    }
    if (avgWeight <= 0) return null;

    final bins = scores.keys.toList()..sort((a, b) => scores[b]!.compareTo(scores[a]!));
    final candidates = <ui.Color>[];
    for (final key in bins) {
      final w = scores[key]!;
      if (w <= 0) continue;
      final color = ui.Color.fromARGB(
        255,
        (sumR[key]! / w).round().clamp(0, 255),
        (sumG[key]! / w).round().clamp(0, 255),
        (sumB[key]! / w).round().clamp(0, 255),
      );
      // Keep accents visually distinct from what we already picked.
      final distinct = candidates.every((c) => _distance(c, color) > 48);
      if (distinct) candidates.add(color);
      if (candidates.length >= 4) break;
    }
    if (candidates.isEmpty) {
      candidates.add(ui.Color.fromARGB(
        255,
        (avgR / avgWeight).round().clamp(0, 255),
        (avgG / avgWeight).round().clamp(0, 255),
        (avgB / avgWeight).round().clamp(0, 255),
      ));
    }

    final dominant = candidates[0];
    final dominantHsl = HSLColor.fromColor(dominant);
    final accents = <ui.Color>[];
    for (final c in candidates.skip(1)) {
      accents.add(c);
      if (accents.length == 3) break;
    }
    // Derive missing accents by rotating the dominant hue.
    final rotations = [0.10, -0.09, 0.2];
    var idx = 0;
    while (accents.length < 3) {
      final hue = (dominantHsl.hue + rotations[idx % rotations.length] * 360) % 360;
      final lightness = (0.48 + 0.08 * idx).clamp(0.35, 0.68);
      accents.add(HSLColor.fromAHSL(1, hue, math.max(0.55, dominantHsl.saturation), lightness).toColor());
      idx++;
    }
    return CoverPaletteColors(
      dominant: dominant,
      accent1: accents[0],
      accent2: accents[1],
      accent3: accents[2],
    );
  }

  static double _distance(ui.Color a, ui.Color b) {
    final dr = (a.r - b.r) * 255;
    final dg = (a.g - b.g) * 255;
    final db = (a.b - b.b) * 255;
    return math.sqrt(dr * dr + dg * dg + db * db);
  }
}
