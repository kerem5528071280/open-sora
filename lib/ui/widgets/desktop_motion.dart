import 'dart:io';

import 'package:flutter/material.dart';

/// Extra motion polish that is only enabled on the Linux and Windows desktop
/// builds. Mobile (Android) and macOS keep their existing, lighter animations.
class DesktopMotion {
  DesktopMotion._();

  static bool get isEnabled => Platform.isLinux || Platform.isWindows;

  static const Duration hoverDuration = Duration(milliseconds: 180);
  static const Curve hoverCurve = Curves.easeOutCubic;
}

/// Gives its child a subtle pointer-following 3D tilt and hover scale on
/// Linux/Windows. It is a no-op on other platforms and when the user asks for
/// reduced motion.
class DesktopTilt extends StatefulWidget {
  const DesktopTilt({
    super.key,
    required this.child,
    this.maxTilt = 0.09,
    this.hoverScale = 1.025,
    this.perspective = 0.0014,
    this.enabled = true,
  });

  final Widget child;

  /// Maximum rotation in radians on each axis.
  final double maxTilt;

  /// Scale applied while the pointer is over the child.
  final double hoverScale;

  /// Perspective strength; larger values make the tilt more pronounced.
  final double perspective;

  final bool enabled;

  @override
  State<DesktopTilt> createState() => _DesktopTiltState();
}

class _DesktopTiltState extends State<DesktopTilt> {
  Alignment _tilt = Alignment.center;
  bool _hover = false;

  void _reset() {
    _hover = false;
    _tilt = Alignment.center;
  }

  @override
  void didUpdateWidget(covariant DesktopTilt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _reset();
  }

  Matrix4 _matrix() {
    final m = Matrix4.identity()..setEntry(3, 2, widget.perspective);
    if (_hover) {
      m
        ..rotateX(-_tilt.y * widget.maxTilt)
        ..rotateY(_tilt.x * widget.maxTilt)
        ..multiply(
          Matrix4.diagonal3Values(widget.hoverScale, widget.hoverScale, 1),
        );
    }
    return m;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled ||
        !DesktopMotion.isEnabled ||
        MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return MouseRegion(
          opaque: false,
          onHover: (event) {
            if (!size.isFinite || size.isEmpty) return;
            final nx = ((event.localPosition.dx / size.width) * 2 - 1)
                .clamp(-1.0, 1.0)
                .toDouble();
            final ny = ((event.localPosition.dy / size.height) * 2 - 1)
                .clamp(-1.0, 1.0)
                .toDouble();
            final next = Alignment(nx, ny);
            if (_hover &&
                (_tilt.x - next.x).abs() < 0.002 &&
                (_tilt.y - next.y).abs() < 0.002)
              return;
            setState(() {
              _hover = true;
              _tilt = next;
            });
          },
          onExit: (_) {
            if (!_hover) return;
            setState(_reset);
          },
          child: AnimatedContainer(
            duration: DesktopMotion.hoverDuration,
            curve: DesktopMotion.hoverCurve,
            transformAlignment: Alignment.center,
            transform: _matrix(),
            child: widget.child,
          ),
        );
      },
    );
  }
}
