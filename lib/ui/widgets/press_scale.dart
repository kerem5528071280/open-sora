import 'package:flutter/material.dart';

import 'desktop_motion.dart';

/// Gives tappable controls a subtle press-in scale without stealing gestures.
/// On Linux/Windows desktop builds it also gives a small hover lift.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.scale = 0.94, this.enabled = true});

  final Widget child;
  final double scale;
  final bool enabled;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;
  bool _hover = false;

  void _setDown(bool value) {
    if (!widget.enabled || _down == value) return;
    setState(() => _down = value);
  }

  void _setHover(bool value) {
    if (!DesktopMotion.isEnabled || _hover == value) return;
    setState(() => _hover = value);
  }

  @override
  Widget build(BuildContext context) {
    final desktop = DesktopMotion.isEnabled && widget.enabled;
    final target = _down ? widget.scale : (_hover && desktop ? 1.045 : 1.0);
    final child = AnimatedScale(
      scale: target,
      duration: Duration(milliseconds: desktop ? 160 : 110),
      curve: Curves.easeOutCubic,
      child: widget.child,
    );
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setDown(true),
      onPointerUp: (_) => _setDown(false),
      onPointerCancel: (_) => _setDown(false),
      child: desktop
          ? MouseRegion(
              onEnter: (_) => _setHover(true),
              onExit: (_) => _setHover(false),
              child: child,
            )
          : child,
    );
  }
}
