import 'package:flutter/material.dart';

import '../theme.dart';
import 'cover_art.dart';
import 'desktop_motion.dart';

/// Cover card used in home/artist carousels. Hovers lift and glow on desktop,
/// presses give a quick scale-in on touch, and the play badge pops in on hover.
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
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final desktop = DesktopMotion.isEnabled;
    final showBadge = widget.playBadge || _hover;
    final radius = widget.circle ? widget.width / 2 : 14.0;
    final scale = _pressed ? 0.955 : (_hover ? (desktop ? 1.035 : 1.024) : 1.0);
    final lift = _hover && !_pressed ? (desktop ? -4.5 : -3.0) : 0.0;
    final glow = _hover && !_pressed ? (desktop ? 0.42 : 0.30) : 0.0;
    final badgeScale = _pressed ? 0.86 : (_hover ? 1.08 : 1.0);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() {
        _hover = false;
        _pressed = false;
      }),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _setPressed(true),
        onPointerUp: (_) => _setPressed(false),
        onPointerCancel: (_) => _setPressed(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: DesktopTilt(
            enabled: !_pressed,
            maxTilt: 0.11,
            hoverScale: 1.012,
            child: AnimatedScale(
              scale: scale,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                transform: Matrix4.translationValues(0, lift, 0),
                width: widget.width,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(radius),
                            boxShadow: [
                              BoxShadow(
                                color: scheme.primary.withValues(alpha: glow),
                                blurRadius: 24,
                                offset: const Offset(0, 10),
                              ),
                              BoxShadow(
                                color: Colors.black.withValues(alpha: _hover ? 0.32 : 0.0),
                                blurRadius: 18,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: CoverArt(
                            url: widget.thumbnail,
                            size: widget.width,
                            radius: radius,
                            circle: widget.circle,
                            fallbackIcon: widget.circle ? Icons.person_rounded : Icons.music_note_rounded,
                          ),
                        ),
                        if (DesktopMotion.isEnabled)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: AnimatedOpacity(
                                opacity: _hover && !_pressed ? 1 : 0,
                                duration: const Duration(milliseconds: 200),
                                curve: Curves.easeOut,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(radius),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          Colors.white.withValues(alpha: 0.16),
                                          Colors.white.withValues(alpha: 0.03),
                                          Colors.transparent,
                                        ],
                                        stops: const [0.0, 0.32, 0.62],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: IgnorePointer(
                            child: AnimatedOpacity(
                              opacity: showBadge ? 1 : 0,
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOut,
                              child: AnimatedScale(
                                scale: showBadge ? badgeScale : 0.5,
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutBack,
                                child: Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: brandGradientFor(context),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: isAdwaitaDesktop ? 0.22 : 0.35),
                                        blurRadius: isAdwaitaDesktop ? 6 : 10,
                                        offset: Offset(0, isAdwaitaDesktop ? 2 : 3),
                                      ),
                                    ],
                                  ),
                                  child: Icon(widget.badgeIcon, color: Colors.white, size: 22),
                                ),
                              ),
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
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: _hover ? scheme.primary : scheme.onSurface,
                      ),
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
          ),
        ),
      ),
    );
  }
}
