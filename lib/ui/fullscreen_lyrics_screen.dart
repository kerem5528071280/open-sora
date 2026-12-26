import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/lyrics.dart';
import '../core/lyrics_service.dart';
import '../core/models.dart';
import '../data/library_controller.dart';
import '../data/settings_controller.dart';
import '../player/audio_handler.dart';
import 'theme.dart';
import 'widgets/cover_art.dart';
import 'widgets/lyrics_view.dart';
import 'widgets/press_scale.dart';

Future<void> openFullscreenLyrics(BuildContext context) {
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 340),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, animation, __) => const FullscreenLyricsScreen(),
      transitionsBuilder: (_, animation, __, child) {
        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(0, 0.05), end: Offset.zero).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

/// Immersive fullscreen live lyrics: large karaoke typography over a slowly
/// drifting ambient gradient with minimal playback controls.
class FullscreenLyricsScreen extends StatefulWidget {
  const FullscreenLyricsScreen({super.key});

  @override
  State<FullscreenLyricsScreen> createState() => _FullscreenLyricsScreenState();
}

class _FullscreenLyricsScreenState extends State<FullscreenLyricsScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _ambient;
  StreamSubscription<LyricsResult?>? _lyricsSub;
  String? _trackId;
  LyricsResult? _lyrics;
  bool _loading = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _ambient = AnimationController(vsync: this, duration: const Duration(seconds: 16))..repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final track = context.watch<AuraAudioHandler>().current;
    if (track != null && track.videoId != _trackId) {
      _trackId = track.videoId;
      _listen(track, fromDependencies: true);
    }
  }

  void _listen(Track track, {bool force = false, bool fromDependencies = false}) {
    _lyricsSub?.cancel();
    void reset() {
      _lyrics = null;
      _loading = true;
      _failed = false;
    }

    if (fromDependencies) {
      reset();
    } else {
      setState(reset);
    }
    final service = context.read<LyricsService>();
    _lyricsSub = service.watchLyrics(track, force: force).listen(
      (result) {
        if (!mounted || _trackId != track.videoId) return;
        if (result == null) {
          setState(() {
            _loading = false;
            _failed = _lyrics == null;
          });
          return;
        }
        setState(() {
          _lyrics = result;
          _loading = false;
          _failed = false;
        });
      },
      onError: (Object _) {
        if (!mounted || _trackId != track.videoId) return;
        setState(() {
          _loading = false;
          _failed = _lyrics == null;
        });
      },
    );
  }

  @override
  void dispose() {
    _lyricsSub?.cancel();
    _ambient.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final handler = context.watch<AuraAudioHandler>();
    final settings = context.watch<SettingsController>();
    final track = handler.current;

    if (track == null) {
      return Scaffold(
        backgroundColor: const Color(0xFF0B0A12),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          leading: IconButton(
            tooltip: 'Kapat',
            icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        body: const Center(
          child: Text('Çalan bir şarkı yok', style: TextStyle(color: Colors.white70, fontSize: 15, fontWeight: FontWeight.w600)),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0B0A12),
      body: Stack(
        fit: StackFit.expand,
        children: [
          _AmbientBackground(animation: _ambient, track: track, playing: handler.isPlaying),
          SafeArea(
            child: Column(
              children: [
                _FullscreenTopBar(track: track),
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final lyrics = _lyrics;
                      if (lyrics == null) {
                        if (_loading) {
                          return const Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.6, color: Colors.white70)),
                                SizedBox(height: 14),
                                Text('Sözler aranıyor…', style: TextStyle(color: Colors.white70, fontSize: 13.5)),
                              ],
                            ),
                          );
                        }
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.lyrics_outlined, size: 40, color: Colors.white54),
                                const SizedBox(height: 12),
                                const Text('Şarkı sözü bulunamadı', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                                const SizedBox(height: 6),
                                Text(
                                  'LiriQo, Better Lyrics, LRCLIB veya YouTube Music bu parça için söz döndürmedi.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12.5, height: 1.4),
                                ),
                                const SizedBox(height: 16),
                                OutlinedButton.icon(
                                  onPressed: _failed ? () => _listen(track, force: true) : null,
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    side: BorderSide(color: Colors.white.withValues(alpha: 0.3)),
                                  ),
                                  icon: const Icon(Icons.refresh_rounded, size: 18),
                                  label: const Text('Tekrar dene'),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      return StreamBuilder<Duration>(
                        stream: handler.positionStream,
                        initialData: handler.position,
                        builder: (context, snap) {
                          return LyricsView(
                            lyrics: lyrics,
                            position: snap.data ?? Duration.zero,
                            duration: handler.duration,
                            playing: handler.isPlaying && !handler.isLoading,
                            offset: Duration(milliseconds: settings.lyricsOffsetMs),
                            onOffsetChanged: (offset) => context.read<SettingsController>().setLyricsOffsetMs(offset.inMilliseconds),
                            onSeek: (ms) => handler.seek(Duration(milliseconds: ms)),
                            onDark: true,
                            fontScale: 1.3,
                            padding: const EdgeInsets.fromLTRB(26, 14, 26, 48),
                          );
                        },
                      );
                    },
                  ),
                ),
                _FullscreenControls(handler: handler, track: track),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FullscreenTopBar extends StatelessWidget {
  const _FullscreenTopBar({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 14, 2),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Kapat',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 32),
          ),
          CoverArt(url: track.thumbnail, size: 42, radius: 12),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: -0.2),
                ),
                const SizedBox(height: 1),
                Text(
                  track.artistLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 12.5, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FullscreenControls extends StatelessWidget {
  const _FullscreenControls({required this.handler, required this.track});

  final AuraAudioHandler handler;
  final Track track;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final liked = library.isLiked(track.videoId);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 2, 24, 18),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            tooltip: 'Önceki',
            iconSize: 36,
            color: Colors.white,
            onPressed: handler.previous,
            icon: const Icon(Icons.skip_previous_rounded),
          ),
          const SizedBox(width: 24),
          StreamBuilder(
            stream: handler.playerStateStream,
            builder: (context, snapshot) {
              final state = snapshot.data;
              final playing = state != null ? state.playing : handler.isPlaying;
              return PressScale(
                scale: 0.92,
                child: Tooltip(
                  message: playing ? 'Duraklat' : 'Çal',
                  child: Material(
                    color: Colors.white,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: handler.togglePlayPause,
                      child: SizedBox(
                        width: 68,
                        height: 68,
                        child: Center(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeIn,
                            transitionBuilder: (child, anim) => FadeTransition(
                              opacity: anim,
                              child: ScaleTransition(
                                scale: Tween<double>(begin: 0.55, end: 1).animate(anim),
                                child: child,
                              ),
                            ),
                            child: Icon(
                              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                              key: ValueKey<bool>(playing),
                              size: 42,
                              color: const Color(0xFF2A1B5E),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 24),
          IconButton(
            tooltip: 'Sonraki',
            iconSize: 36,
            color: Colors.white,
            onPressed: handler.next,
            icon: const Icon(Icons.skip_next_rounded),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: liked ? 'Beğeniyi kaldır' : 'Beğen',
            iconSize: 24,
            onPressed: () => library.toggleLike(track),
            icon: Icon(
              liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              color: liked ? const Color(0xFFFF6B9A) : Colors.white.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }
}

class _AmbientBackground extends StatelessWidget {
  const _AmbientBackground({required this.animation, required this.track, required this.playing});

  final Animation<double> animation;
  final Track track;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final gradient = playerGradient(track.videoId);
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = animation.value * 2 * math.pi;
        return Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(decoration: BoxDecoration(gradient: gradient)),
            Positioned(
              left: -140 + 70 * math.sin(t),
              top: -100 + 45 * math.cos(t * 0.8),
              child: _Glow(size: 460, color: Colors.white.withValues(alpha: playing ? 0.14 : 0.08)),
            ),
            Positioned(
              right: -130 + 60 * math.cos(t * 0.7),
              bottom: -90 + 55 * math.sin(t * 0.9),
              child: _Glow(size: 500, color: scheme.primary.withValues(alpha: playing ? 0.38 : 0.22)),
            ),
            Positioned(
              left: 60 + 50 * math.sin(t * 1.25 + 1),
              bottom: 140 + 30 * math.cos(t * 1.1),
              child: _Glow(size: 280, color: scheme.tertiary.withValues(alpha: playing ? 0.18 : 0.10)),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.20),
                    Colors.black.withValues(alpha: 0.10),
                    Colors.black.withValues(alpha: 0.58),
                  ],
                  stops: const [0.0, 0.42, 1.0],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ),
        ),
      ),
    );
  }
}
