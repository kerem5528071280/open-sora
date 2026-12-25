import 'package:flutter/material.dart';

import '../../core/lyrics.dart';

/// Renders synced or plain lyrics. Synced lines highlight and auto-scroll as
/// [position] advances.
class LyricsView extends StatefulWidget {
  const LyricsView({
    super.key,
    required this.lyrics,
    required this.position,
    this.onSeek,
    this.textStyle,
    this.padding = const EdgeInsets.fromLTRB(20, 8, 20, 28),
    this.autoScroll = true,
  });

  final LyricsResult? lyrics;
  final Duration position;
  final ValueChanged<int>? onSeek;
  final TextStyle? textStyle;
  final EdgeInsets padding;
  final bool autoScroll;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  final ScrollController _scroll = ScrollController();
  final Map<int, GlobalKey> _keys = {};
  int _lastActive = -2;
  bool _userScrolling = false;

  @override
  void didUpdateWidget(covariant LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final lyrics = widget.lyrics;
    if (lyrics == null || !lyrics.isSynced || !widget.autoScroll) return;
    final active = activeLyricIndex(lyrics.lines, widget.position.inMilliseconds);
    if (active != _lastActive) {
      _lastActive = active;
      if (active >= 0 && !_userScrolling) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(active));
      }
    }
  }

  void _scrollTo(int index) {
    if (!mounted) return;
    final ctx = _keys[index]?.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.38,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lyrics = widget.lyrics;
    if (lyrics == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lyrics_outlined, size: 34, color: scheme.onSurfaceVariant),
              const SizedBox(height: 10),
              Text('Şarkı sözü aranıyor…', style: TextStyle(fontSize: 13.5, color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
      );
    }
    if (lyrics.instrumental) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.graphic_eq_rounded, size: 34, color: scheme.onSurfaceVariant),
              const SizedBox(height: 10),
              Text('Bu parça enstrümantal.', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: scheme.onSurface)),
            ],
          ),
        ),
      );
    }
    if (lyrics.lines.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lyrics_outlined, size: 34, color: scheme.onSurfaceVariant),
              const SizedBox(height: 10),
              Text('Bu şarkı için söz bulunamadı.', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: scheme.onSurface)),
              const SizedBox(height: 4),
              Text('İnternet bağlantını kontrol edip tekrar dene.', style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
      );
    }

    final synced = lyrics.isSynced;
    final active = synced ? activeLyricIndex(lyrics.lines, widget.position.inMilliseconds) : -1;
    final base = widget.textStyle ?? const TextStyle();
    final lines = lyrics.lines;

    return NotificationListener<UserScrollNotification>(
      onNotification: (n) {
        _userScrolling = true;
        return false;
      },
      child: SingleChildScrollView(
        controller: _scroll,
        padding: widget.padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!synced || synced)
              ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: lines.length,
                itemBuilder: (context, i) {
                  final line = lines[i];
                  final isActive = i == active;
                  final isPast = synced && active >= 0 && i < active;
                  final key = synced ? (_keys.putIfAbsent(i, GlobalKey.new)) : null;
                  final text = Text(
                    line.text,
                    key: key,
                    style: base.copyWith(
                      fontSize: isActive ? 20 : 17,
                      height: 1.42,
                      fontWeight: isActive ? FontWeight.w800 : FontWeight.w500,
                      color: isActive
                          ? scheme.onSurface
                          : (isPast
                              ? scheme.onSurfaceVariant.withValues(alpha: 0.55)
                              : scheme.onSurfaceVariant.withValues(alpha: 0.85)),
                    ),
                  );
                  if (!synced || widget.onSeek == null || line.time == null) {
                    return Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: text);
                  }
                  return InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => widget.onSeek!(line.time!),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: text,
                    ),
                  );
                },
              ),
            if (synced)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Row(
                  children: [
                    Icon(Icons.graphic_eq_rounded, size: 14, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Text('Eşleşmiş sözler • ${lyrics.source}', style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Row(
                  children: [
                    Icon(Icons.info_outline_rounded, size: 14, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Text('Zamanlamasız sözler • ${lyrics.source}', style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
