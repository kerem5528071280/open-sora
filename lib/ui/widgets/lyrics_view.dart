import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/lyrics.dart';

/// Live lyrics view.
///
/// * **60 fps clock:** a [Ticker] interpolates between the player's coarse
///   position updates, so the karaoke sweep advances every frame without
///   rebuilding the whole lyric list. Only the active line repaints; its
///   layout and text painters are cached.
/// * **Liner-style karaoke effect:** a soft-edged highlight sweeps each word
///   with a slight lead-in and trailing edge, long sustained words bloom with a
///   decay glow, and the active line eases in from below. Word/syllable timings
///   come from TTML / enhanced LRC; line-synced lyrics get interpolated word
///   timings so they still flow word by word.
/// * **Following:** the active line stays centred; user scrolling pauses
///   following and shows a "Canlı akışa dön" button.
/// * Tap a line (or a word on the active line) to seek.
/// * Toolbar shows sync level, source and a persisted lyric offset control.
class LyricsView extends StatefulWidget {
  const LyricsView({
    super.key,
    required this.lyrics,
    required this.position,
    this.duration,
    this.playing = false,
    this.offset = Duration.zero,
    this.onOffsetChanged,
    this.onSeek,
    this.textStyle,
    this.padding = const EdgeInsets.fromLTRB(20, 8, 20, 28),
    this.autoScroll = true,
    this.onDark,
    this.showToolbar = true,
    this.fontScale = 1.0,
    this.lineSpacing = 1.0,
  });

  final LyricsResult? lyrics;
  final Duration position;

  /// Track duration, used to bound the last lines' timings.
  final Duration? duration;

  /// Drives the 60 fps interpolation clock between [position] updates.
  final bool playing;

  /// Positive values delay highlighting, negative values show lyrics earlier.
  final Duration offset;
  final ValueChanged<Duration>? onOffsetChanged;
  final ValueChanged<int>? onSeek;
  final TextStyle? textStyle;
  final EdgeInsets padding;
  final bool autoScroll;

  /// Force light/dark text colors; defaults to the current theme brightness.
  final bool? onDark;

  /// Whether to show the sync badge / source / offset toolbar.
  final bool showToolbar;

  /// Scales lyric typography (e.g. 1.3 for the fullscreen lyrics screen).
  final double fontScale;

  /// Multiplies the vertical padding around each lyric line for airier layouts.
  final double lineSpacing;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> with SingleTickerProviderStateMixin {
  final ScrollController _scroll = ScrollController();
  final Map<int, GlobalKey> _keys = {};

  late final Ticker _ticker;
  late final ValueNotifier<int> _clockMs;

  /// Raw player position at the last resync from [widget.position].
  Duration _basePosition = Duration.zero;

  /// Position advanced by the ticker since the last resync.
  Duration _advance = Duration.zero;
  Duration _lastTickElapsed = Duration.zero;

  int _activeIndex = -1;
  bool _userScrolling = false;
  bool _autoScrolling = false;
  Timer? _resumeTimer;

  @override
  void initState() {
    super.initState();
    _basePosition = widget.position;
    _clockMs = ValueNotifier<int>(_effectiveMs(_basePosition));
    _activeIndex = _computeActive(_clockMs.value);
    _ticker = createTicker(_onTick);
    if (widget.playing) {
      _lastTickElapsed = Duration.zero;
      _ticker.start();
    }
  }

  int _effectiveMs(Duration raw) => raw.inMilliseconds - widget.offset.inMilliseconds;

  int _computeActive(int effectiveMs) {
    final lyrics = widget.lyrics;
    if (lyrics == null || !lyrics.isSynced) return -1;
    return activeLyricIndex(lyrics.lines, effectiveMs);
  }

  @override
  void didUpdateWidget(covariant LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final lyricsChanged = !identical(oldWidget.lyrics, widget.lyrics);
    if (lyricsChanged) {
      _keys.clear();
      _userScrolling = false;
      _resumeTimer?.cancel();
    }

    final positionChanged = widget.position != oldWidget.position;
    if (positionChanged) {
      // Resync to the player's authoritative position; the ticker fills in the
      // frames in between.
      _basePosition = widget.position;
      _advance = Duration.zero;
    }
    if (oldWidget.playing != widget.playing) {
      if (widget.playing) {
        _lastTickElapsed = Duration.zero;
        _ticker.start();
      } else {
        _ticker.stop();
      }
    }
    if (positionChanged || widget.offset != oldWidget.offset || lyricsChanged) {
      _clockMs.value = _effectiveMs(_basePosition + _advance);
    }

    final active = _computeActive(_clockMs.value);
    final activeChanged = active != _activeIndex;
    _activeIndex = active;
    if ((lyricsChanged || activeChanged) &&
        active >= 0 &&
        !_userScrolling &&
        widget.autoScroll &&
        widget.lyrics != null &&
        widget.lyrics!.isSynced) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToActive(active));
    }
  }

  @override
  void dispose() {
    _resumeTimer?.cancel();
    _ticker.dispose();
    _clockMs.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    if (!widget.playing) return;
    final delta = elapsed - _lastTickElapsed;
    _lastTickElapsed = elapsed;
    if (delta <= Duration.zero) return;
    // Guard against long frame gaps (jank, app resumed from background) so the
    // clock never runs far ahead of the audio.
    final safeDelta = delta > const Duration(milliseconds: 100) ? const Duration(milliseconds: 100) : delta;
    _advance += safeDelta;
    var raw = _basePosition + _advance;
    final duration = widget.duration;
    if (duration != null && raw > duration) raw = duration;
    final effective = _effectiveMs(raw);
    if (_clockMs.value != effective) _clockMs.value = effective;

    final active = _computeActive(effective);
    if (active != _activeIndex) {
      setState(() => _activeIndex = active);
      if (active >= 0 && !_userScrolling && widget.autoScroll && widget.lyrics != null && widget.lyrics!.isSynced) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToActive(active));
      }
    }
  }

  Future<void> _scrollToActive(int index, {bool animate = true}) async {
    if (!mounted) return;
    final ctx = _keys[index]?.currentContext;
    if (ctx == null) return;
    _autoScrolling = true;
    try {
      await Scrollable.ensureVisible(
        ctx,
        alignment: 0.36,
        duration: animate ? const Duration(milliseconds: 480) : Duration.zero,
        curve: Curves.easeOutCubic,
      );
    } catch (_) {
      // Ignore scroll interruptions while the list is rebuilding.
    } finally {
      // Let trailing ScrollEndNotification listeners run before re-enabling
      // user-scroll detection.
      await Future<void>.delayed(const Duration(milliseconds: 60));
      _autoScrolling = false;
    }
  }

  void _onScrollNotification(ScrollNotification notification) {
    if (_autoScrolling) return;
    if (notification is ScrollUpdateNotification || notification is ScrollEndNotification) {
      if (!_userScrolling && mounted) {
        setState(() => _userScrolling = true);
      }
      _resumeTimer?.cancel();
      _resumeTimer = Timer(const Duration(seconds: 4), _resumeAutoScroll);
    }
  }

  void _resumeAutoScroll() {
    _resumeTimer?.cancel();
    if (!mounted) return;
    setState(() => _userScrolling = false);
    final lyrics = widget.lyrics;
    if (lyrics == null || !lyrics.isSynced || !widget.autoScroll) return;
    final active = _computeActive(_clockMs.value);
    if (active >= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToActive(active));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = widget.onDark ?? Theme.of(context).brightness == Brightness.dark;
    final palette = _LyricsPalette.of(context, dark);
    final lyrics = widget.lyrics;

    if (lyrics == null) return _messageState(palette, Icons.lyrics_outlined, 'Şarkı sözü aranıyor…', null);
    if (lyrics.instrumental && lyrics.lines.isEmpty) {
      return _messageState(palette, Icons.graphic_eq_rounded, 'Bu parça enstrümantal.', null);
    }
    if (lyrics.lines.isEmpty) {
      return _messageState(
        palette,
        Icons.lyrics_outlined,
        'Bu şarkı için söz bulunamadı.',
        'İnternet bağlantını kontrol edip tekrar dene.',
      );
    }

    final synced = lyrics.isSynced;
    final posMs = _clockMs.value;
    final trackMs = widget.duration?.inMilliseconds;
    final active = synced ? _activeIndex : -1;
    final baseStyle = widget.textStyle ?? TextStyle(color: palette.inactive);
    final lines = lyrics.lines;
    final children = <Widget>[];

    if (synced && active < 0) {
      final first = lines.first.time;
      if (first != null && first - posMs > 3500) {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: _InterludeIndicator(palette: palette, label: 'Enstrümantal giriş', active: true),
        ));
      }
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final isActive = i == active;
      final isPast = synced && active >= 0 && i < active;
      final key = _keys.putIfAbsent(i, GlobalKey.new);
      final start = synced ? line.time : null;
      final nextStart = i + 1 < lines.length ? lines[i + 1].time : null;
      final end = synced && start != null ? lineEndMs(lines, i, trackDurationMs: trackMs) : null;

      children.add(RepaintBoundary(
        child: _LyricLineTile(
          key: key,
          line: line,
          synced: synced,
          isActive: isActive,
          isPast: isPast,
          positionMs: posMs,
          clock: _clockMs,
          startMs: start,
          endMs: end,
          nextStartMs: nextStart,
          palette: palette,
          baseStyle: baseStyle,
          fontScale: widget.fontScale,
          lineSpacing: widget.lineSpacing,
          onSeekMs: synced && widget.onSeek != null ? widget.onSeek : null,
        ),
      ));

      if (synced && isActive && !line.instrumental && start != null && end != null) {
        final gap = nextStart != null ? nextStart - end : 0;
        if (gap > 4500 && posMs >= end && posMs < nextStart! - 250) {
          children.add(Padding(
            padding: const EdgeInsets.only(bottom: 6, top: 2),
            child: _InterludeIndicator(palette: palette, label: 'Enstrümantal ara', active: true),
          ));
        }
      }
    }

    final list = NotificationListener<ScrollNotification>(
      onNotification: (n) {
        _onScrollNotification(n);
        return false;
      },
      child: SingleChildScrollView(
        controller: _scroll,
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        padding: widget.padding,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      ),
    );

    return Column(
      children: [
        if (widget.showToolbar)
          _LyricsToolbar(lyrics: lyrics, palette: palette, offset: widget.offset, onOffsetChanged: widget.onOffsetChanged),
        Expanded(
          child: Stack(
            children: [
              // Edge fog: lines fade gently at the top and bottom of the view.
              ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00000000), Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
                  stops: [0.0, 0.08, 0.875, 1.0],
                ).createShader(bounds),
                child: list,
              ),
              if (_userScrolling && synced && widget.autoScroll)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 8,
                  child: Center(child: _FollowLiveButton(palette: palette, scheme: scheme, onTap: _resumeAutoScroll)),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _messageState(_LyricsPalette palette, IconData icon, String title, String? subtitle) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 34, color: palette.muted),
            const SizedBox(height: 10),
            Text(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: palette.inactive)),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle, textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: palette.muted)),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Palette
// ---------------------------------------------------------------------------

class _LyricsPalette {
  const _LyricsPalette({
    required this.highlight,
    required this.unlit,
    required this.inactive,
    required this.past,
    required this.muted,
    required this.glow,
    required this.pill,
    required this.pillBorder,
  });

  final Color highlight;
  final Color unlit;
  final Color inactive;
  final Color past;
  final Color muted;
  final Color glow;
  final Color pill;
  final Color pillBorder;

  factory _LyricsPalette.of(BuildContext context, bool dark) {
    final scheme = Theme.of(context).colorScheme;
    if (dark) {
      return _LyricsPalette(
        highlight: Colors.white,
        unlit: Colors.white.withValues(alpha: 0.32),
        inactive: Colors.white.withValues(alpha: 0.58),
        past: Colors.white.withValues(alpha: 0.30),
        muted: Colors.white.withValues(alpha: 0.62),
        glow: scheme.primary,
        pill: Colors.white.withValues(alpha: 0.08),
        pillBorder: Colors.white.withValues(alpha: 0.10),
      );
    }
    return _LyricsPalette(
      highlight: scheme.onSurface,
      unlit: scheme.onSurface.withValues(alpha: 0.26),
      inactive: scheme.onSurface.withValues(alpha: 0.82),
      past: scheme.onSurfaceVariant.withValues(alpha: 0.52),
      muted: scheme.onSurfaceVariant,
      glow: scheme.primary,
      pill: scheme.primary.withValues(alpha: 0.08),
      pillBorder: scheme.primary.withValues(alpha: 0.16),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _LyricsPalette &&
      other.highlight == highlight &&
      other.unlit == unlit &&
      other.inactive == inactive &&
      other.past == past &&
      other.muted == muted &&
      other.glow == glow &&
      other.pill == pill &&
      other.pillBorder == pillBorder;

  @override
  int get hashCode => Object.hash(highlight, unlit, inactive, past, muted, glow, pill, pillBorder);
}

// ---------------------------------------------------------------------------
// Toolbar: sync badge + source + offset
// ---------------------------------------------------------------------------

String syncLevelLabel(LyricsSyncLevel level) {
  switch (level) {
    case LyricsSyncLevel.syllable:
      return 'Hece hece';
    case LyricsSyncLevel.word:
      return 'Kelime kelime';
    case LyricsSyncLevel.line:
      return 'Satır satır';
    default:
      return 'Düz metin';
  }
}

String syncLevelTooltip(LyricsSyncLevel level) {
  switch (level) {
    case LyricsSyncLevel.syllable:
      return 'Canlı sözler: hece hece eşleşmiş';
    case LyricsSyncLevel.word:
      return 'Canlı sözler: kelime kelime eşleşmiş';
    case LyricsSyncLevel.line:
      return 'Canlı sözler: satır satır eşleşmiş';
    default:
      return 'Zamanlamasız düz sözler';
  }
}

class _LyricsToolbar extends StatelessWidget {
  const _LyricsToolbar({
    required this.lyrics,
    required this.palette,
    required this.offset,
    this.onOffsetChanged,
  });

  final LyricsResult lyrics;
  final _LyricsPalette palette;
  final Duration offset;
  final ValueChanged<Duration>? onOffsetChanged;

  @override
  Widget build(BuildContext context) {
    final level = lyrics.syncLevel;
    final showOffset = lyrics.isSynced && onOffsetChanged != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 10, 2),
      child: Row(
        children: [
          Tooltip(
            message: syncLevelTooltip(level),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: palette.pill,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: palette.pillBorder, width: 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _SyncMeter(level: level, color: level == LyricsSyncLevel.plain ? palette.muted : palette.highlight),
                  const SizedBox(width: 5),
                  Text(
                    syncLevelLabel(level),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.1,
                      color: level == LyricsSyncLevel.plain ? palette.muted : palette.inactive,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              lyrics.source,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: palette.muted, fontWeight: FontWeight.w500),
            ),
          ),
          if (showOffset) _OffsetControl(offset: offset, palette: palette, onChanged: onOffsetChanged!),
        ],
      ),
    );
  }
}

class _OffsetControl extends StatelessWidget {
  const _OffsetControl({required this.offset, required this.palette, required this.onChanged});

  final Duration offset;
  final _LyricsPalette palette;
  final ValueChanged<Duration> onChanged;

  static const int _stepMs = 200;
  static const int _limitMs = 10000;

  void _bump(int deltaMs) {
    final next = (offset.inMilliseconds + deltaMs).clamp(-_limitMs, _limitMs);
    onChanged(Duration(milliseconds: next));
  }

  String get _label {
    final ms = offset.inMilliseconds;
    if (ms == 0) return '0.0 sn';
    final sign = ms > 0 ? '+' : '−';
    return '$sign${(ms.abs() / 1000).toStringAsFixed(1)} sn';
  }

  @override
  Widget build(BuildContext context) {
    final active = offset.inMilliseconds != 0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _miniButton(
          icon: Icons.remove_rounded,
          tooltip: 'Sözleri öne al (−0.2 sn)',
          onTap: () => _bump(-_stepMs),
        ),
        Tooltip(
          message: 'Söz kayması — sıfırlamak için dokun',
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => onChanged(Duration.zero),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: SizedBox(
                width: 50,
                child: Text(
                  _label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                    color: active ? palette.highlight : palette.muted,
                  ),
                ),
              ),
            ),
          ),
        ),
        _miniButton(
          icon: Icons.add_rounded,
          tooltip: 'Sözleri geriye al (+0.2 sn)',
          onTap: () => _bump(_stepMs),
        ),
      ],
    );
  }

  Widget _miniButton({required IconData icon, required String tooltip, required VoidCallback onTap}) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        radius: 18,
        onTap: onTap,
        child: SizedBox(
          width: 28,
          height: 28,
          child: Icon(icon, size: 18, color: palette.inactive),
        ),
      ),
    );
  }
}

/// Three-row sync meter; lit segments mirror the real timing depth:
/// plain (none) · line (full row) · word (2 of 3) · syllable (2 of 4).
class _SyncMeter extends StatelessWidget {
  const _SyncMeter({required this.level, required this.color});

  final LyricsSyncLevel level;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(14, 12),
      painter: _SyncMeterPainter(level: level, color: color),
    );
  }
}

class _SyncMeterPainter extends CustomPainter {
  _SyncMeterPainter({required this.level, required this.color});

  final LyricsSyncLevel level;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final dim = Paint()
      ..color = color.withValues(alpha: 0.32)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final lit = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    const left = 1.0;
    final right = size.width - 1.0;
    final y1 = 2.0;
    final y2 = size.height / 2;
    final y3 = size.height - 2.0;

    canvas.drawLine(Offset(left, y1), Offset(right, y1), dim);
    canvas.drawLine(Offset(left, y3), Offset(left + (right - left) * 0.68, y3), dim);

    final w = right - left;
    switch (level) {
      case LyricsSyncLevel.plain:
        canvas.drawLine(Offset(left, y2), Offset(right, y2), dim);
        break;
      case LyricsSyncLevel.line:
        canvas.drawLine(Offset(left, y2), Offset(right, y2), lit);
        break;
      case LyricsSyncLevel.word:
        canvas.drawLine(Offset(left, y2), Offset(left + w * 0.30, y2), lit);
        canvas.drawLine(Offset(left + w * 0.40, y2), Offset(left + w * 0.66, y2), lit);
        canvas.drawLine(Offset(left + w * 0.76, y2), Offset(right, y2), dim);
        break;
      case LyricsSyncLevel.syllable:
        canvas.drawLine(Offset(left, y2), Offset(left + w * 0.20, y2), lit);
        canvas.drawLine(Offset(left + w * 0.28, y2), Offset(left + w * 0.48, y2), lit);
        canvas.drawLine(Offset(left + w * 0.56, y2), Offset(left + w * 0.76, y2), dim);
        canvas.drawLine(Offset(left + w * 0.84, y2), Offset(right, y2), dim);
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _SyncMeterPainter oldDelegate) =>
      oldDelegate.level != level || oldDelegate.color != color;
}

// ---------------------------------------------------------------------------
// Line tiles
// ---------------------------------------------------------------------------

class _LyricLineTile extends StatelessWidget {
  const _LyricLineTile({
    super.key,
    required this.line,
    required this.synced,
    required this.isActive,
    required this.isPast,
    required this.positionMs,
    required this.clock,
    required this.startMs,
    required this.endMs,
    required this.nextStartMs,
    required this.palette,
    required this.baseStyle,
    required this.fontScale,
    this.lineSpacing = 1.0,
    this.onSeekMs,
  });

  final LyricLine line;
  final bool synced;
  final bool isActive;
  final bool isPast;

  /// Snapshot position used for non-active decorations; the active karaoke line
  /// reads [clock] directly on every frame.
  final int positionMs;
  final ValueListenable<int> clock;
  final int? startMs;
  final int? endMs;
  final int? nextStartMs;
  final _LyricsPalette palette;
  final TextStyle baseStyle;
  final double fontScale;
  final double lineSpacing;
  final ValueChanged<int>? onSeekMs;

  double get _baseFontSize => (baseStyle.fontSize ?? 17.5) * fontScale;

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    if (line.instrumental) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: _InterludeIndicator(
          palette: palette,
          label: 'Enstrümantal',
          active: isActive,
        ),
      );
    }

    final start = startMs;
    final end = endMs;
    if (isActive && synced && start != null && end != null) {
      final words = wordTimeline(line, lineStartMs: start, lineEndMs: end);
      if (words.isNotEmpty) {
        final activeStyle = baseStyle.copyWith(
          fontSize: _baseFontSize * 1.18,
          fontWeight: FontWeight.w800,
          height: 1.34,
          letterSpacing: -0.25,
        );
        final karaoke = _KaraokeLine(
          words: words,
          clock: clock,
          lineStartMs: start,
          palette: palette,
          style: activeStyle,
          textDirection: direction,
          onSeekMs: onSeekMs,
        );
        return Padding(
          padding: EdgeInsets.symmetric(vertical: 8 * lineSpacing),
          child: TweenAnimationBuilder<double>(
            key: ValueKey<int>(start),
            tween: Tween<double>(begin: 0, end: 1),
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            child: karaoke,
            builder: (context, t, child) => Opacity(
              opacity: 0.35 + 0.65 * t,
              child: Transform.translate(offset: Offset(0, 5 * (1 - t)), child: child),
            ),
          ),
        );
      }
    }

    final color = synced ? (isPast ? palette.past : palette.inactive) : palette.inactive;
    final style = baseStyle.copyWith(
      fontSize: _baseFontSize,
      fontWeight: isActive ? FontWeight.w800 : FontWeight.w500,
      height: 1.42,
      letterSpacing: isActive ? -0.1 : 0,
      color: color,
    );
    final text = Text(
      line.text,
      textDirection: direction,
      style: style,
    );
    final seekable = synced && onSeekMs != null && startMs != null;
    final content = Padding(
      padding: EdgeInsets.symmetric(vertical: 6.5 * lineSpacing),
      child: AnimatedDefaultTextStyle(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
        style: style,
        child: text,
      ),
    );
    if (!seekable) return content;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onSeekMs!(startMs!),
      child: content,
    );
  }
}

/// Paints one active line token by token. Layout and token painters are cached
/// in state; [clock] triggers repaints directly through [CustomPainter.repaint]
/// at display refresh rate without rebuilding any widgets.
class _KaraokeLine extends StatefulWidget {
  const _KaraokeLine({
    required this.words,
    required this.clock,
    required this.lineStartMs,
    required this.palette,
    required this.style,
    required this.textDirection,
    this.onSeekMs,
  });

  final List<LyricWord> words;
  final ValueListenable<int> clock;
  final int lineStartMs;
  final _LyricsPalette palette;
  final TextStyle style;
  final TextDirection textDirection;
  final ValueChanged<int>? onSeekMs;

  @override
  State<_KaraokeLine> createState() => _KaraokeLineState();
}

class _KaraokeLineState extends State<_KaraokeLine> {
  _KaraokeLayout? _layout;
  double? _layoutWidth;
  List<LyricWord>? _layoutWords;
  TextStyle? _layoutStyle;
  _LyricsPalette? _layoutPalette;
  TextDirection? _layoutDirection;

  _KaraokeLayout _ensureLayout(double maxWidth) {
    final cached = _layout;
    if (cached != null &&
        _layoutWidth == maxWidth &&
        identical(_layoutWords, widget.words) &&
        _layoutStyle == widget.style &&
        _layoutPalette == widget.palette &&
        _layoutDirection == widget.textDirection) {
      return cached;
    }
    final layout = _buildKaraokeLayout(
      words: widget.words,
      maxWidth: maxWidth,
      style: widget.style,
      palette: widget.palette,
      textDirection: widget.textDirection,
    );
    _layout = layout;
    _layoutWidth = maxWidth;
    _layoutWords = widget.words;
    _layoutStyle = widget.style;
    _layoutPalette = widget.palette;
    _layoutDirection = widget.textDirection;
    return layout;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = _ensureLayout(constraints.maxWidth);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: widget.onSeekMs == null
              ? null
              : (details) {
                  final p = details.localPosition;
                  for (final token in layout.tokens) {
                    if (token.rect.inflate(3).contains(p)) {
                      widget.onSeekMs!(token.word.startMs);
                      return;
                    }
                  }
                  widget.onSeekMs!(widget.lineStartMs);
                },
          child: SizedBox(
            width: constraints.maxWidth,
            height: layout.height,
            child: CustomPaint(
              painter: _KaraokePainter(
                layout: layout,
                clock: widget.clock,
                palette: widget.palette,
                textDirection: widget.textDirection,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _KaraokeToken {
  _KaraokeToken({
    required this.word,
    required this.rect,
    required this.style,
    required this.background,
    required this.basePainter,
    required this.litPainter,
  });

  final LyricWord word;
  final Rect rect;
  final TextStyle style;
  final bool background;
  final TextPainter basePainter;
  final TextPainter litPainter;
}

class _KaraokeLayout {
  _KaraokeLayout(this.tokens, this.height);

  final List<_KaraokeToken> tokens;
  final double height;
}

/// Builds a style for painting only: a [TextStyle] cannot carry both `color`
/// and `foreground`, and `copyWith` cannot clear an existing color.
TextStyle _paintStyle(
  TextStyle base, {
  Color? color,
  Paint? foreground,
  List<Shadow>? shadows,
}) {
  return TextStyle(
    color: color,
    foreground: foreground,
    shadows: shadows,
    fontSize: base.fontSize,
    fontWeight: base.fontWeight,
    fontStyle: base.fontStyle,
    letterSpacing: base.letterSpacing,
    wordSpacing: base.wordSpacing,
    height: base.height,
    fontFamily: base.fontFamily,
  );
}

_KaraokeLayout _buildKaraokeLayout({
  required List<LyricWord> words,
  required double maxWidth,
  required TextStyle style,
  required _LyricsPalette palette,
  required TextDirection textDirection,
}) {
  // Merge whitespace-only tokens into the previous word so spacing stays exact.
  final cleaned = <LyricWord>[];
  for (final w in words) {
    if (w.isSpace) {
      if (cleaned.isNotEmpty) {
        final prev = cleaned.removeLast();
        cleaned.add(LyricWord(
          text: '${prev.text}${w.text}',
          startMs: prev.startMs,
          endMs: math.max(prev.endMs, w.endMs),
          background: prev.background,
        ));
      }
      continue;
    }
    cleaned.add(w);
  }

  final tokens = <_KaraokeToken>[];
  var x = 0.0;
  var y = 0.0;
  var lineHeight = 0.0;
  final baseSize = style.fontSize ?? 21.0;

  // Build measured draft tokens, remembering where a new word begins so
  // syllables of the same word never get split across lines.
  final drafts = <_KaraokeDraft>[];
  var startOfWord = true;
  for (var i = 0; i < cleaned.length; i++) {
    final w = cleaned[i];
    if (i > 0) {
      final prev = cleaned[i - 1];
      final prevEndsSpace = RegExp(r'\s$').hasMatch(prev.text);
      final startsSpace = RegExp(r'^\s').hasMatch(w.text);
      startOfWord = prevEndsSpace || startsSpace;
    }
    final bg = w.background;
    final tokenStyle = style.copyWith(
      fontSize: bg ? baseSize * 0.78 : baseSize,
      fontWeight: bg ? FontWeight.w600 : style.fontWeight,
      height: bg ? 1.45 : (style.height ?? 1.34),
    );
    final baseColor = palette.unlit.withValues(alpha: bg ? palette.unlit.a * 0.72 : palette.unlit.a);
    final litColor = palette.highlight.withValues(alpha: bg ? 0.70 : 1.0);
    final basePainter = TextPainter(
      text: TextSpan(text: w.text, style: _paintStyle(tokenStyle, color: baseColor)),
      textDirection: textDirection,
      maxLines: 1,
      textScaler: TextScaler.noScaling,
    )..layout();
    final litPainter = TextPainter(
      text: TextSpan(text: w.text, style: _paintStyle(tokenStyle, color: litColor)),
      textDirection: textDirection,
      maxLines: 1,
      textScaler: TextScaler.noScaling,
    )..layout();
    drafts.add(_KaraokeDraft(
      word: w,
      style: tokenStyle,
      background: bg,
      basePainter: basePainter,
      litPainter: litPainter,
      startsWord: startOfWord,
    ));
  }

  var i = 0;
  while (i < drafts.length) {
    final groupStart = i;
    var groupWidth = 0.0;
    while (i < drafts.length && (i == groupStart || !drafts[i].startsWord)) {
      groupWidth += drafts[i].basePainter.width;
      i++;
    }
    final groupEnd = i;
    if (x > 0 && x + groupWidth > maxWidth && groupWidth <= maxWidth) {
      x = 0;
      y += lineHeight;
      lineHeight = 0;
    }
    final allowIntraGroupWrap = groupWidth > maxWidth;
    for (var j = groupStart; j < groupEnd; j++) {
      final d = drafts[j];
      final width = d.basePainter.width;
      if (allowIntraGroupWrap && x > 0 && x + width > maxWidth) {
        x = 0;
        y += lineHeight;
        lineHeight = 0;
      }
      final rect = Rect.fromLTWH(x, y, width, d.basePainter.height);
      tokens.add(_KaraokeToken(
        word: d.word,
        rect: rect,
        style: d.style,
        background: d.background,
        basePainter: d.basePainter,
        litPainter: d.litPainter,
      ));
      x += width;
      lineHeight = math.max(lineHeight, d.basePainter.height);
    }
  }
  return _KaraokeLayout(tokens, tokens.isEmpty ? 0.0 : y + lineHeight);
}

class _KaraokeDraft {
  _KaraokeDraft({
    required this.word,
    required this.style,
    required this.background,
    required this.basePainter,
    required this.litPainter,
    required this.startsWord,
  });

  final LyricWord word;
  final TextStyle style;
  final bool background;
  final TextPainter basePainter;
  final TextPainter litPainter;
  final bool startsWord;
}

class _KaraokePainter extends CustomPainter {
  _KaraokePainter({
    required this.layout,
    required this.clock,
    required this.palette,
    required this.textDirection,
  }) : super(repaint: clock);

  final _KaraokeLayout layout;
  final ValueListenable<int> clock;
  final _LyricsPalette palette;
  final TextDirection textDirection;

  // Liner-style sweep pacing: the highlight starts a little before the word
  // onset, has a soft 10%-wide edge and finishes gliding just after the word
  // ends, so consecutive words flow into each other without hard jumps.
  static const double _swipeLeadRatio = 0.1;
  static const double _swipeDurationRatio = 1.6;
  static const double _sweepStart = -0.2;
  static const double _sweepEnd = 1.4;
  static const double _sweepWidth = 0.1;

  TextPainter _buildGradientPainter(_KaraokeToken token, Color litColor, double solid, double clear) {
    final rect = token.rect;
    double alphaAt(double offset) => ((clear - offset) / (clear - solid)).clamp(0.0, 1.0);
    final colors = <Color>[];
    final stops = <double>[];
    void addStop(double stop, double alpha) {
      if (stops.isNotEmpty && stop <= stops.last) return;
      stops.add(stop);
      colors.add(litColor.withValues(alpha: alpha));
    }

    addStop(0.0, alphaAt(0));
    if (solid > 0 && solid < 1) addStop(solid, 1.0);
    if (clear > 0 && clear < 1) addStop(clear, 0.0);
    addStop(1.0, alphaAt(1));
    final shader = ui.Gradient.linear(
      Offset(rect.left, 0),
      Offset(rect.left + math.max(1.0, rect.width), 0),
      colors,
      stops,
    );
    final sweepStyle = _paintStyle(token.style, foreground: Paint()..shader = shader);
    return TextPainter(
      text: TextSpan(text: token.word.text, style: sweepStyle),
      textDirection: textDirection,
      maxLines: 1,
      textScaler: TextScaler.noScaling,
    )..layout();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (layout.tokens.isEmpty) return;
    final positionMs = clock.value;

    // 1) Dim base layer, cached per token.
    for (final t in layout.tokens) {
      t.basePainter.paint(canvas, t.rect.topLeft);
    }

    // 2) Highlight layer.
    for (final t in layout.tokens) {
      final start = t.word.startMs;
      if (positionMs < start) continue;
      final end = t.word.endMs;
      final duration = end - start;
      final elapsed = positionMs - start;
      if (duration <= 0) {
        t.litPainter.paint(canvas, t.rect.topLeft);
        continue;
      }

      final swipeMs = duration * _swipeDurationRatio;
      final swipeTime = math.min(elapsed + duration * _swipeLeadRatio, swipeMs);
      final sweep = _sweepStart + (_sweepEnd - _sweepStart) * (swipeTime / swipeMs);
      final solid = sweep;
      final clear = sweep + _sweepWidth;
      if (clear <= 0) continue;

      final litColor = t.background ? palette.highlight.withValues(alpha: 0.70) : palette.highlight;

      // Glow: long sustained words get the decaying bloom over most of their
      // duration; shorter words get a subtle bloom while being sung.
      double glowAlpha = 0;
      double glowBlur = 0;
      if (!t.background) {
        if (duration > 1500) {
          final glowMs = math.max(duration * 1.2, 1200.0);
          if (elapsed < glowMs) {
            final p = (elapsed / glowMs).clamp(0.0, 1.0);
            final eased = 1 - math.pow(1 - p, 3).toDouble();
            glowAlpha = 0.85 * (1 - eased);
            glowBlur = 2 + 14 * (1 - eased);
          }
        } else if (elapsed < duration * 1.15) {
          glowAlpha = 0.30;
          glowBlur = 5;
        }
      }
      if (glowAlpha > 0.01) {
        final glowStyle = _paintStyle(
          t.style,
          color: litColor.withValues(alpha: 0.001),
          shadows: [
            Shadow(color: palette.glow.withValues(alpha: glowAlpha * 0.8), blurRadius: glowBlur),
            Shadow(color: litColor.withValues(alpha: glowAlpha * 0.65), blurRadius: glowBlur * 0.45),
          ],
        );
        final glowPainter = TextPainter(
          text: TextSpan(text: t.word.text, style: glowStyle),
          textDirection: textDirection,
          maxLines: 1,
          textScaler: TextScaler.noScaling,
        )..layout();
        glowPainter.paint(canvas, t.rect.topLeft);
      }

      if (solid >= 1.0) {
        t.litPainter.paint(canvas, t.rect.topLeft);
      } else {
        _buildGradientPainter(t, litColor, solid, clear).paint(canvas, t.rect.topLeft);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _KaraokePainter oldDelegate) =>
      oldDelegate.layout != layout ||
      oldDelegate.palette != palette ||
      oldDelegate.clock != clock ||
      oldDelegate.textDirection != textDirection;
}

// ---------------------------------------------------------------------------
// Interlude + follow button
// ---------------------------------------------------------------------------

class _InterludeIndicator extends StatefulWidget {
  const _InterludeIndicator({required this.palette, required this.label, required this.active});

  final _LyricsPalette palette;
  final String label;
  final bool active;

  @override
  State<_InterludeIndicator> createState() => _InterludeIndicatorState();
}

class _InterludeIndicatorState extends State<_InterludeIndicator> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));
    if (widget.active) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant _InterludeIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.active && _controller.isAnimating) {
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
    final palette = widget.palette;
    final color = widget.active ? palette.highlight : palette.muted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 24,
          height: 16,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = _controller.value * 2 * math.pi;
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < 4; i++)
                    Container(
                      width: 3,
                      height: widget.active ? 4 + 11 * (0.5 + 0.5 * math.sin(t + i * 1.15)).abs() : 5 + i * 1.5,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: widget.active ? 0.9 : 0.45),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        const SizedBox(width: 9),
        Text(
          widget.label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
            color: color.withValues(alpha: widget.active ? 0.86 : 0.55),
          ),
        ),
      ],
    );
  }
}

class _FollowLiveButton extends StatelessWidget {
  const _FollowLiveButton({required this.palette, required this.scheme, required this.onTap});

  final _LyricsPalette palette;
  final ColorScheme scheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: scheme.primary,
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(color: scheme.primary.withValues(alpha: 0.45), blurRadius: 18, offset: const Offset(0, 6)),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.graphic_eq_rounded, size: 17, color: scheme.onPrimary),
              const SizedBox(width: 7),
              Text(
                'Canlı akışa dön',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: scheme.onPrimary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
