import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/lyrics.dart';

/// Live lyrics view.
///
/// * Word/syllable-synced lyrics get a karaoke sweep: sung words light up with
///   a soft glow, the current word is wiped left-to-right and upcoming words
///   stay dim.
/// * Line-synced lyrics still flow word by word: token timings are interpolated
///   across the line and capped to a natural singing duration.
/// * The active line follows the music, stays centred and pauses following
///   while the user scrolls; a "Canlı akışa dön" button resumes it.
/// * Tap a line (or a word on the active line) to seek.
/// * The toolbar shows the real sync level and source, plus a lyric offset
///   control persisted by the caller.
class LyricsView extends StatefulWidget {
  const LyricsView({
    super.key,
    required this.lyrics,
    required this.position,
    this.duration,
    this.offset = Duration.zero,
    this.onOffsetChanged,
    this.onSeek,
    this.textStyle,
    this.padding = const EdgeInsets.fromLTRB(20, 8, 20, 28),
    this.autoScroll = true,
    this.onDark,
    this.showToolbar = true,
    this.fontScale = 1.0,
  });

  final LyricsResult? lyrics;
  final Duration position;

  /// Track duration, used to bound the last lines' timings.
  final Duration? duration;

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

  /// Scales lyric typography (e.g. 1.25 for the fullscreen lyrics screen).
  final double fontScale;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  final ScrollController _scroll = ScrollController();
  final Map<int, GlobalKey> _keys = {};
  int _lastActive = -2;
  bool _userScrolling = false;
  bool _autoScrolling = false;
  Timer? _resumeTimer;

  Duration get _effectivePosition => widget.position - widget.offset;

  @override
  void didUpdateWidget(covariant LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final lyrics = widget.lyrics;
    final lyricsChanged = !identical(oldWidget.lyrics, widget.lyrics);
    if (lyricsChanged) {
      _lastActive = -2;
      _keys.clear();
      _userScrolling = false;
      _resumeTimer?.cancel();
    }
    if (lyrics == null || !lyrics.isSynced || !widget.autoScroll) return;
    final active = activeLyricIndex(lyrics.lines, _effectivePosition.inMilliseconds);
    if (active != _lastActive || lyricsChanged) {
      _lastActive = active;
      if (active >= 0 && !_userScrolling) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToActive(active));
      }
    }
  }

  @override
  void dispose() {
    _resumeTimer?.cancel();
    _scroll.dispose();
    super.dispose();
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
        duration: animate ? const Duration(milliseconds: 460) : Duration.zero,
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
        setState(() {
          _userScrolling = true;
          _lastActive = -2;
        });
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
    final active = activeLyricIndex(lyrics.lines, _effectivePosition.inMilliseconds);
    _lastActive = active;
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

    if (lyrics == null) return _messageState(context, palette, Icons.lyrics_outlined, 'Şarkı sözü aranıyor…', null);
    if (lyrics.instrumental && lyrics.lines.isEmpty) {
      return _messageState(context, palette, Icons.graphic_eq_rounded, 'Bu parça enstrümantal.', null);
    }
    if (lyrics.lines.isEmpty) {
      return _messageState(
        context,
        palette,
        Icons.lyrics_outlined,
        'Bu şarkı için söz bulunamadı.',
        'İnternet bağlantını kontrol edip tekrar dene.',
      );
    }

    final synced = lyrics.isSynced;
    final posMs = _effectivePosition.inMilliseconds;
    final trackMs = widget.duration?.inMilliseconds;
    final active = synced ? activeLyricIndex(lyrics.lines, posMs) : -1;
    final baseStyle = widget.textStyle ?? TextStyle(color: palette.inactive, fontFamily: null);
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
          active: synced && widget.autoScroll ? !_userScrolling : false,
          positionMs: posMs,
          startMs: start,
          endMs: end,
          nextStartMs: nextStart,
          palette: palette,
          baseStyle: baseStyle,
          fontScale: widget.fontScale,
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

    return Column(
      children: [
        if (widget.showToolbar)
          _LyricsToolbar(lyrics: lyrics, palette: palette, offset: widget.offset, onOffsetChanged: widget.onOffsetChanged),
        Expanded(
          child: Stack(
            children: [
              NotificationListener<ScrollNotification>(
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

  Widget _messageState(BuildContext context, _LyricsPalette palette, IconData icon, String title, String? subtitle) {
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

/// Three-row sync meter; the lit segments mirror the real timing depth:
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
    required this.active,
    required this.positionMs,
    required this.startMs,
    required this.endMs,
    required this.nextStartMs,
    required this.palette,
    required this.baseStyle,
    required this.fontScale,
    this.onSeekMs,
  });

  final LyricLine line;
  final bool synced;
  final bool isActive;
  final bool isPast;

  /// Whether auto-follow is currently live (not paused by user scrolling).
  final bool active;
  final int positionMs;
  final int? startMs;
  final int? endMs;
  final int? nextStartMs;
  final _LyricsPalette palette;
  final TextStyle baseStyle;
  final double fontScale;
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
          active: isActive && active,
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
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: _KaraokeLine(
            words: words,
            positionMs: positionMs,
            lineStartMs: start,
            palette: palette,
            style: activeStyle,
            textDirection: direction,
            onSeekMs: onSeekMs,
          ),
        );
      }
    }

    final color = synced
        ? (isPast ? palette.past : palette.inactive)
        : palette.inactive;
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
      padding: const EdgeInsets.symmetric(vertical: 6.5),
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

/// Paints one active line token by token: a dim base layer plus a karaoke
/// highlight layer that wipes across the current word and glows softly.
class _KaraokeLine extends StatelessWidget {
  const _KaraokeLine({
    required this.words,
    required this.positionMs,
    required this.lineStartMs,
    required this.palette,
    required this.style,
    required this.textDirection,
    this.onSeekMs,
  });

  final List<LyricWord> words;
  final int positionMs;
  final int lineStartMs;
  final _LyricsPalette palette;
  final TextStyle style;
  final TextDirection textDirection;
  final ValueChanged<int>? onSeekMs;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = _layoutKaraoke(
          words: words,
          maxWidth: constraints.maxWidth,
          style: style,
          textDirection: textDirection,
        );
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: onSeekMs == null
              ? null
              : (details) {
                  final p = details.localPosition;
                  for (final token in layout.tokens) {
                    if (token.rect.inflate(3).contains(p)) {
                      onSeekMs!(token.word.startMs);
                      return;
                    }
                  }
                  onSeekMs!(lineStartMs);
                },
          child: SizedBox(
            width: constraints.maxWidth,
            height: layout.height,
            child: CustomPaint(
              painter: _KaraokePainter(
                layout: layout,
                positionMs: positionMs,
                palette: palette,
                textDirection: textDirection,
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
    required this.painter,
    required this.background,
  });

  final LyricWord word;
  final Rect rect;
  final TextPainter painter;
  final bool background;
}

class _KaraokeLayout {
  _KaraokeLayout(this.tokens, this.height);

  final List<_KaraokeToken> tokens;
  final double height;
}

_KaraokeLayout _layoutKaraoke({
  required List<LyricWord> words,
  required double maxWidth,
  required TextStyle style,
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
  for (final w in cleaned) {
    final bg = w.background;
    final tokenStyle = style.copyWith(
      fontSize: bg ? baseSize * 0.78 : baseSize,
      fontWeight: bg ? FontWeight.w600 : style.fontWeight,
      height: bg ? 1.45 : (style.height ?? 1.34),
    );
    final tp = TextPainter(
      text: TextSpan(text: w.text, style: tokenStyle),
      textDirection: textDirection,
      maxLines: 1,
      textScaler: TextScaler.noScaling,
    )..layout();
    if (x > 0 && x + tp.width > maxWidth) {
      x = 0;
      y += lineHeight;
      lineHeight = 0;
    }
    final rect = Rect.fromLTWH(x, y, tp.width, tp.height);
    tokens.add(_KaraokeToken(word: w, rect: rect, painter: tp, background: bg));
    x += tp.width;
    lineHeight = math.max(lineHeight, tp.height);
  }
  final height = tokens.isEmpty ? 0.0 : y + lineHeight;
  return _KaraokeLayout(tokens, height);
}

/// Builds a paint-only style (a [TextStyle] cannot carry both `color` and
/// `foreground`, and `copyWith` cannot clear an existing color).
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

class _KaraokePainter extends CustomPainter {
  _KaraokePainter({
    required this.layout,
    required this.positionMs,
    required this.palette,
    required this.textDirection,
  });

  final _KaraokeLayout layout;
  final int positionMs;
  final _LyricsPalette palette;
  final TextDirection textDirection;

  TextPainter _tp(String text, TextStyle style) {
    return TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: textDirection,
      maxLines: 1,
      textScaler: TextScaler.noScaling,
    )..layout();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (layout.tokens.isEmpty) return;

    // 1) Dim base layer for all tokens.
    for (final t in layout.tokens) {
      final baseStyle = _paintStyle(
        t.painter.text!.style!,
        color: palette.unlit.withValues(alpha: t.background ? palette.unlit.a * 0.72 : palette.unlit.a),
      );
      _tp(t.word.text, baseStyle).paint(canvas, t.rect.topLeft);
    }

    // 2) Highlight layer.
    for (final t in layout.tokens) {
      final start = t.word.startMs;
      final end = t.word.endMs;
      if (positionMs < start) continue;
      final duration = end - start;
      final elapsed = positionMs - start;
      final frac = duration <= 0 ? 1.0 : (elapsed / duration).clamp(0.0, 1.0);
      if (frac <= 0.001) continue;

      final tokenStyle = t.painter.text!.style!;
      final litColor = t.background
          ? palette.highlight.withValues(alpha: 0.70)
          : palette.highlight;

      // Soft glow under the currently sung / just-sung word.
      final justFinished = elapsed >= duration && elapsed - duration < 420;
      final singing = elapsed < duration;
      if (!t.background && (singing || justFinished)) {
        final glowAlpha = singing ? 0.42 : 0.42 * (1 - (elapsed - duration) / 420);
        final glowStyle = _paintStyle(
          tokenStyle,
          color: litColor.withValues(alpha: 0.001),
          shadows: [
            Shadow(color: palette.glow.withValues(alpha: glowAlpha), blurRadius: 9),
            Shadow(color: litColor.withValues(alpha: glowAlpha * 0.7), blurRadius: 4),
          ],
        );
        _tp(t.word.text, glowStyle).paint(canvas, t.rect.topLeft);
      }

      if (frac >= 0.999) {
        _tp(t.word.text, _paintStyle(tokenStyle, color: litColor)).paint(canvas, t.rect.topLeft);
        continue;
      }

      // Left-to-right gradient wipe across the current word.
      final solid = (frac - 0.14).clamp(0.0, 1.0);
      final clear = (frac + 0.06).clamp(solid, 1.0);
      final rect = t.rect;
      final shader = ui.Gradient.linear(
        Offset(rect.left, 0),
        Offset(rect.left + math.max(1.0, rect.width), 0),
        [litColor, litColor, litColor.withValues(alpha: 0), litColor.withValues(alpha: 0)],
        [0.0, solid, clear, 1.0],
      );
      final sweepStyle = _paintStyle(tokenStyle, foreground: Paint()..shader = shader);
      _tp(t.word.text, sweepStyle).paint(canvas, rect.topLeft);
    }
  }

  @override
  bool shouldRepaint(covariant _KaraokePainter oldDelegate) =>
      oldDelegate.positionMs != positionMs ||
      oldDelegate.layout != layout ||
      oldDelegate.palette != palette;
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
