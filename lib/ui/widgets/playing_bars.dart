import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Tiny animated equalizer used to mark the currently playing track.
class PlayingBars extends StatefulWidget {
  const PlayingBars({super.key, this.color, this.size = 18, this.playing = true});

  final Color? color;
  final double size;
  final bool playing;

  @override
  State<PlayingBars> createState() => _PlayingBarsState();
}

class _PlayingBarsState extends State<PlayingBars> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 920));
    if (widget.playing) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant PlayingBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.playing && _controller.isAnimating) {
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
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    final barWidth = (widget.size * 0.16).clamp(2.0, 4.0);
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value * 2 * math.pi;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < 4; i++)
                Container(
                  width: barWidth,
                  height: widget.size * (0.28 + 0.68 * (0.5 + 0.5 * math.sin(t * 1.6 + i * 1.35)).abs()),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(barWidth),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
