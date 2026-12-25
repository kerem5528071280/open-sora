import 'package:flutter/material.dart';

import '../theme.dart';
import 'cover_art.dart';

/// Cover card used in home/artist carousels.
class MediaCard extends StatefulWidget {
  const MediaCard({
    super.key,
    required this.title,
    this.subtitle = '',
    required this.thumbnail,
    this.onTap,
    this.width = 156,
    this.playBadge = false,
    this.circle = false,
    this.subtitleMaxLines = 1,
    this.badgeIcon = Icons.play_arrow_rounded,
  });

  final String title;
  final String subtitle;
  final String thumbnail;
  final VoidCallback? onTap;
  final double width;
  final bool playBadge;
  final bool circle;
  final int subtitleMaxLines;
  final IconData badgeIcon;

  @override
  State<MediaCard> createState() => _MediaCardState();
}

class _MediaCardState extends State<MediaCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final showBadge = widget.playBadge || _hover;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: SizedBox(
          width: widget.width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                children: [
                  CoverArt(
                    url: widget.thumbnail,
                    size: widget.width,
                    radius: widget.circle ? widget.width / 2 : 14,
                    circle: widget.circle,
                    fallbackIcon: widget.circle ? Icons.person_rounded : Icons.music_note_rounded,
                  ),
                  if (showBadge)
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: AnimatedOpacity(
                        opacity: showBadge ? 1 : 0,
                        duration: const Duration(milliseconds: 150),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: kBrandGradient,
                            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 3))],
                          ),
                          child: Icon(widget.badgeIcon, color: Colors.white, size: 22),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: scheme.onSurface),
              ),
              if (widget.subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  widget.subtitle,
                  maxLines: widget.subtitleMaxLines,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, height: 1.25, color: scheme.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
