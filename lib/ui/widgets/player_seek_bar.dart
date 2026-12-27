import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../player/audio_handler.dart';

/// Seek bar used on dark player surfaces (full player + fullscreen lyrics).
/// Glides between the player's coarse position ticks and jumps directly with
/// the finger while dragging.
class PlayerSeekBar extends StatefulWidget {
  const PlayerSeekBar({super.key, required this.handler, this.fallbackDuration, this.minimal = false});

  final AuraAudioHandler handler;
  final Duration? fallbackDuration;

  /// Slimmer thumb/track/labels used on the fullscreen lyrics stage.
  final bool minimal;

  @override
  State<PlayerSeekBar> createState() => _PlayerSeekBarState();
}

class _PlayerSeekBarState extends State<PlayerSeekBar> {
  double? _dragMs;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration?>(
      stream: widget.handler.durationStream,
      builder: (context, durSnap) {
        var duration = durSnap.data;
        if (duration == null || duration <= Duration.zero) duration = widget.fallbackDuration;
        return StreamBuilder<Duration>(
          stream: widget.handler.positionStream,
          builder: (context, posSnap) {
            final position = posSnap.data ?? widget.handler.position;
            final totalMs = duration?.inMilliseconds ?? 0;
            final maxMs = totalMs > 0 ? totalMs.toDouble() : 1.0;
            final targetMs = _dragMs ?? position.inMilliseconds.toDouble().clamp(0.0, maxMs);
            final shownTotal = duration ?? (widget.handler.current?.duration ?? Duration.zero);
            final minimal = widget.minimal;
            final nums = TextStyle(
              fontSize: minimal ? 11.5 : 12,
              color: Colors.white.withValues(alpha: minimal ? 0.62 : 0.70),
              fontFeatures: const [FontFeature.tabularFigures()],
            );
            return TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: targetMs, end: targetMs),
              duration: _dragMs != null ? Duration.zero : const Duration(milliseconds: 240),
              curve: Curves.linear,
              builder: (context, animatedMs, _) {
                final value = (_dragMs ?? animatedMs).clamp(0.0, maxMs);
                final shownPos = Duration(milliseconds: value.round());
                return Column(
                  children: [
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: Colors.white,
                        inactiveTrackColor: Colors.white.withValues(alpha: minimal ? 0.16 : 0.22),
                        thumbColor: Colors.white,
                        overlayColor: Colors.white.withValues(alpha: 0.12),
                        trackHeight: minimal ? 3.5 : 4.5,
                        thumbShape: RoundSliderThumbShape(
                          enabledThumbRadius: minimal ? (_dragMs != null ? 6.5 : 4.5) : (_dragMs != null ? 8 : 6),
                        ),
                        overlayShape: RoundSliderOverlayShape(overlayRadius: minimal ? 11 : 16),
                      ),
                      child: Slider(
                        value: value,
                        max: maxMs,
                        onChanged: totalMs > 0
                            ? (v) => setState(() => _dragMs = v)
                            : null,
                        onChangeEnd: (v) {
                          setState(() => _dragMs = null);
                          widget.handler.seek(Duration(milliseconds: v.round()));
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(formatDuration(shownPos), style: nums),
                          Text(formatDuration(shownTotal), style: nums),
                        ],
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}
