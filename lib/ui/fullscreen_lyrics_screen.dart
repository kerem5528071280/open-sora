import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/lyrics.dart';
import '../core/lyrics_service.dart';
import '../core/models.dart';
import '../data/library_controller.dart';
import '../data/settings_controller.dart';
import '../player/audio_handler.dart';
import 'theme.dart';
import 'widgets/ambient_backdrop.dart';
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

class _FullscreenLyricsScreenState extends State<FullscreenLyricsScreen> {
  StreamSubscription<LyricsResult?>? _lyricsSub;
  String? _trackId;
  LyricsResult? _lyrics;
  bool _loading = false;
  bool _failed = false;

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

    final effectsEnabled = settings.visualEffects && !MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      backgroundColor: const Color(0xFF0B0A12),
      body: Stack(
        fit: StackFit.expand,
        children: [
          AmbientBackdrop(
            trackId: track.videoId,
            thumbnail: track.thumbnail,
            fallbackGradient: playerGradient(track.videoId),
            playing: handler.isPlaying && !handler.isLoading,
            effectsEnabled: effectsEnabled,
            intensity: 1.15,
          ),
          SafeArea(
            child: Column(
              children: [
                _FullscreenTopBar(
                  track: track,
                  effectsEnabled: effectsEnabled,
                  onToggleEffects: () => context.read<SettingsController>().setVisualEffects(!effectsEnabled),
                ),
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
  const _FullscreenTopBar({required this.track, required this.effectsEnabled, required this.onToggleEffects});

  final Track track;
  final bool effectsEnabled;
  final VoidCallback onToggleEffects;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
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
          IconButton(
            tooltip: effectsEnabled ? 'Efektleri kapat' : 'Efektleri aç',
            onPressed: onToggleEffects,
            icon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeIn,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: RotationTransition(
                  turns: Tween<double>(begin: 0.7, end: 1).animate(anim),
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.65, end: 1).animate(anim),
                    child: child,
                  ),
                ),
              ),
              child: Icon(
                effectsEnabled ? Icons.auto_awesome_rounded : Icons.auto_awesome_outlined,
                key: ValueKey<bool>(effectsEnabled),
                color: effectsEnabled ? const Color(0xFFE9DFFF) : Colors.white.withValues(alpha: 0.66),
                size: 22,
              ),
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
