import 'package:flutter/material.dart';

import '../../core/models.dart';
import 'cover_art.dart';

/// Cover art for a local playlist: a 2x2 collage of the first four unique
/// track thumbnails, a single cover when there is only one, or a branded
/// gradient tile with a playlist icon while the playlist is empty / has no
/// thumbnails.
class PlaylistCover extends StatelessWidget {
  const PlaylistCover({
    super.key,
    required this.name,
    required this.tracks,
    required this.size,
    this.radius = 12,
    this.icon = Icons.queue_music_rounded,
  });

  final String name;
  final List<Track> tracks;
  final double size;
  final double radius;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final urls = <String>[];
    for (final track in tracks) {
      final url = track.thumbnail.trim();
      if (url.isNotEmpty && !urls.contains(url)) urls.add(url);
      if (urls.length >= 4) break;
    }

    if (urls.isEmpty) {
      final hue = (name.hashCode.abs() % 360).toDouble();
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            colors: [
              HSLColor.fromAHSL(1, hue, 0.48, 0.44).toColor(),
              HSLColor.fromAHSL(1, (hue + 42) % 360, 0.52, 0.30).toColor(),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Icon(icon, color: Colors.white.withValues(alpha: 0.92), size: size * 0.46),
      );
    }

    if (urls.length == 1) {
      return CoverArt(url: urls.first, size: size, radius: radius, fallbackIcon: icon);
    }

    final half = size / 2;
    final hue = (name.hashCode.abs() % 360).toDouble();
    final fallback = HSLColor.fromAHSL(1, (hue + 20) % 360, 0.36, 0.24).toColor();

    Widget cell(String? url, {bool top = true, bool left = true}) {
      final widget = url == null
          ? ColoredBox(color: fallback)
          : CoverArt(url: url, size: half, radius: 0, fallbackIcon: icon);
      return SizedBox(
        width: half,
        height: half,
        child: widget,
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: Column(
          children: [
            Row(
              children: [
                cell(urls[0]),
                cell(urls.length > 1 ? urls[1] : null),
              ],
            ),
            Row(
              children: [
                cell(urls.length > 2 ? urls[2] : null),
                cell(urls.length > 3 ? urls[3] : null),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
