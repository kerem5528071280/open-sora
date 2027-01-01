import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature;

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
import 'widgets/desktop_motion.dart';
import 'widgets/lyrics_view.dart';
import 'widgets/player_seek_bar.dart';
import 'widgets/playing_bars.dart';
import 'widgets/press_scale.dart';

Future<void> openFullscreenLyrics(BuildContext context) {
  final desktop = DesktopMotion.isEnabled;
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: Duration(milliseconds: desktop ? 440 : 340),
      reverseTransitionDuration: Duration(milliseconds: desktop ? 290 : 260),
      pageBuilder: (_, animation, __) => const FullscreenLyricsScreen(),
      transitionsBuilder: (_, animation, __, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: desktop ? Curves.easeOutQuart : Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(begin: Offset(0, desktop ? 0.04 : 0.05), end: Offset.zero).animate(curved),
            child: ScaleTransition(
              scale: Tween<double>(begin: desktop ? 0.94 : 1.0, end: 1).animate(curved),
              child: child,
            ),
          ),
        );
      },
    ),
  );
}

/// Immersive fullscreen live lyrics.
///
/// On wide screens it becomes a Liner-style stage: album art, title, seek bar
/// and transport controls on the left with large flowing karaoke lyrics on the
/// right. On phones/tall screens it keeps the immersive single-column layout
/// with extra-large lyrics and compact controls.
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

  Widget _lyricsPanel(
    BuildContext context,
    AuraAudioHandler handler,
    SettingsController settings,
    Track track, {
    required double fontScale,
    required EdgeInsets padding,
    bool showToolbar = true,
    double lineSpacing = 1.0,
  }) {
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
          showToolbar: showToolbar,
          fontScale: fontScale,
          lineSpacing: lineSpacing,
          padding: padding,
        );
      },
    );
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

    final size = MediaQuery.sizeOf(context);
    final isWide = size.width >= 900 && size.height >= 520;
    final effectsEnabled = settings.visualEffects && !MediaQuery.disableAnimationsOf(context);
    final playing = handler.isPlaying && !handler.isLoading;

    return Scaffold(
      backgroundColor: const Color(0xFF0B0A12),
      body: Stack(
        fit: StackFit.expand,
        children: [
          AmbientBackdrop(
            trackId: track.videoId,
            thumbnail: track.thumbnail,
            fallbackGradient: playerGradient(track.videoId),
            playing: playing,
            effectsEnabled: effectsEnabled,
            intensity: isWide ? 0.82 : 0.95,
            showWave: false,
            darkness: isWide ? 0.44 : 0.30,
          ),
          SafeArea(
            child: isWide
                ? _buildWide(context, handler, settings, track, effectsEnabled, playing)
                : _buildNarrow(context, handler, settings, track, effectsEnabled),
          ),
        ],
      ),
    );
  }

  Widget _buildWide(
    BuildContext context,
    AuraAudioHandler handler,
    SettingsController settings,
    Track track,
    bool effectsEnabled,
    bool playing,
  ) {
    return Column(
      children: [
        _FullscreenTopBar(
          track: track,
          wide: true,
          playing: playing,
          effectsEnabled: effectsEnabled,
          onToggleEffects: () => context.read<SettingsController>().setVisualEffects(!effectsEnabled),
          offsetMs: settings.lyricsOffsetMs,
          onOffsetChange: (ms) => context.read<SettingsController>().setLyricsOffsetMs(ms),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 0, 26, 24),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 5,
                  child: _FullscreenNowPlaying(track: track, handler: handler, effectsEnabled: effectsEnabled),
                ),
                const SizedBox(width: 30),
                Expanded(
                  flex: 6,
                  child: _lyricsPanel(
                    context,
                    handler,
                    settings,
                    track,
                    fontScale: 1.6,
                    lineSpacing: 1.72,
                    showToolbar: false,
                    padding: const EdgeInsets.fromLTRB(4, 6, 20, 96),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNarrow(
    BuildContext context,
    AuraAudioHandler handler,
    SettingsController settings,
    Track track,
    bool effectsEnabled,
  ) {
    return Column(
      children: [
        _FullscreenTopBar(
          track: track,
          playing: handler.isPlaying && !handler.isLoading,
          effectsEnabled: effectsEnabled,
          onToggleEffects: () => context.read<SettingsController>().setVisualEffects(!effectsEnabled),
        ),
        Expanded(
          child: _lyricsPanel(
            context,
            handler,
            settings,
            track,
            fontScale: 1.48,
            lineSpacing: 1.32,
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 44),
          ),
        ),
        _FullscreenControls(handler: handler, track: track),
      ],
    );
  }
}

/// Album art, title, seek bar and transport controls shown on the left side of
/// the wide fullscreen lyrics stage, aligned to the artwork width.
class _FullscreenNowPlaying extends StatelessWidget {
  const _FullscreenNowPlaying({required this.track, required this.handler, required this.effectsEnabled});

  final Track track;
  final AuraAudioHandler handler;
  final bool effectsEnabled;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final liked = library.isLiked(track.videoId);
    return LayoutBuilder(
      builder: (context, constraints) {
        final artSize = math
            .min(constraints.maxWidth * 0.88, math.min(constraints.maxHeight * 0.55, 380.0))
            .clamp(170.0, 380.0)
            .toDouble();
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: SizedBox(
              width: artSize,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Hero(
                    tag: trackArtHeroTag(track.videoId),
                    flightShuttleBuilder: coverHeroFlightShuttleBuilder,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 440),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeIn,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 0.92, end: 1).animate(anim),
                          child: child,
                        ),
                      ),
                      child: DesktopTilt(
                        key: ValueKey<String>(track.videoId),
                        enabled: effectsEnabled,
                        maxTilt: 0.09,
                        hoverScale: 1.03,
                        child: Container(
                          width: artSize,
                          height: artSize,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.07), width: 1),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.50),
                                blurRadius: 36,
                                offset: const Offset(0, 18),
                              ),
                            ],
                          ),
                          child: CoverArt(url: track.thumbnail, size: artSize, radius: 11),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 300),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeIn,
                          layoutBuilder: (current, previous) => Stack(
                            alignment: Alignment.centerLeft,
                            children: [...previous, if (current != null) current],
                          ),
                          transitionBuilder: (child, anim) => FadeTransition(
                            opacity: anim,
                            child: SlideTransition(
                              position: Tween<Offset>(begin: const Offset(0, 0.16), end: Offset.zero).animate(anim),
                              child: child,
                            ),
                          ),
                          child: Column(
                            key: ValueKey<String>(track.videoId),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                track.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  height: 1.2,
                                  letterSpacing: -0.25,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                track.artistLine,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.62),
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      PressScale(
                        scale: 0.9,
                        child: Tooltip(
                          message: liked ? 'Beğeniyi kaldır' : 'Beğen',
                          child: Material(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => library.toggleLike(track),
                              child: SizedBox(
                                width: 36,
                                height: 36,
                                child: Icon(
                                  liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                  color: liked ? const Color(0xFFFF6B9A) : Colors.white.withValues(alpha: 0.82),
                                  size: 19,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  PlayerSeekBar(handler: handler, fallbackDuration: track.duration, minimal: true),
                  const SizedBox(height: 4),
                  _FullscreenWideTransport(handler: handler),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: math.min(artSize * 0.64, 240),
                    child: _VolumeControl(handler: handler),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

String _formatOffset(int ms) {
  if (ms == 0) return '0.0 sn';
  final sign = ms > 0 ? '+' : '−';
  return '$sign${(ms.abs() / 1000).toStringAsFixed(1)} sn';
}

class _FullscreenTopBar extends StatelessWidget {
  const _FullscreenTopBar({
    required this.track,
    required this.playing,
    required this.effectsEnabled,
    required this.onToggleEffects,
    this.wide = false,
    this.offsetMs = 0,
    this.onOffsetChange,
  });

  final Track track;
  final bool playing;
  final bool effectsEnabled;
  final VoidCallback onToggleEffects;
  final bool wide;
  final int offsetMs;
  final ValueChanged<int>? onOffsetChange;

  @override
  Widget build(BuildContext context) {
    if (wide) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 2),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Kapat',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 30),
            ),
            Expanded(
              child: Center(
                child: _TopPill(playing: playing, offsetMs: offsetMs, onOffsetChange: onOffsetChange),
              ),
            ),
            _EffectsToggleButton(effectsEnabled: effectsEnabled, onToggle: onToggleEffects),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Kapat',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 32),
          ),
          Hero(
            tag: trackArtHeroTag(track.videoId),
            flightShuttleBuilder: coverHeroFlightShuttleBuilder,
            child: CoverArt(url: track.thumbnail, size: 42, radius: 12),
          ),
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
          _EffectsToggleButton(effectsEnabled: effectsEnabled, onToggle: onToggleEffects),
        ],
      ),
    );
  }
}

/// Minimal dark pill at the top centre of the fullscreen lyrics stage:
/// brand, subtle playing icon and compact lyric offset controls.
class _TopPill extends StatelessWidget {
  const _TopPill({required this.playing, required this.offsetMs, this.onOffsetChange});

  final bool playing;
  final int offsetMs;
  final ValueChanged<int>? onOffsetChange;

  @override
  Widget build(BuildContext context) {
    final canOffset = onOffsetChange != null;
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.38),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: PlayingBars(size: 14, color: Colors.white.withValues(alpha: 0.88), playing: playing),
            ),
            const SizedBox(width: 7),
            const Text(
              'OpenSora',
              style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700, letterSpacing: 0.1),
            ),
            if (canOffset) ...[
              const SizedBox(width: 8),
              Container(width: 1, height: 14, color: Colors.white.withValues(alpha: 0.16)),
              const SizedBox(width: 3),
              _PillIconButton(
                icon: Icons.remove_rounded,
                tooltip: 'Sözleri öne al (−0.2 sn)',
                onTap: () => onOffsetChange!((offsetMs - 200).clamp(-10000, 10000)),
              ),
              Tooltip(
                message: 'Söz kayması — sıfırlamak için dokun',
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => onOffsetChange!(0),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                    child: Text(
                      _formatOffset(offsetMs),
                      style: TextStyle(
                        color: offsetMs == 0 ? Colors.white.withValues(alpha: 0.75) : Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
              _PillIconButton(
                icon: Icons.add_rounded,
                tooltip: 'Sözleri geriye al (+0.2 sn)',
                onTap: () => onOffsetChange!((offsetMs + 200).clamp(-10000, 10000)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PillIconButton extends StatelessWidget {
  const _PillIconButton({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        radius: 14,
        onTap: onTap,
        child: SizedBox(
          width: 22,
          height: 22,
          child: Icon(icon, size: 15, color: Colors.white.withValues(alpha: 0.78)),
        ),
      ),
    );
  }
}

class _EffectsToggleButton extends StatelessWidget {
  const _EffectsToggleButton({required this.effectsEnabled, required this.onToggle});

  final bool effectsEnabled;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: effectsEnabled ? 'Efektleri kapat' : 'Efektleri aç',
      onPressed: onToggle,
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
    );
  }
}

class _FullscreenWideTransport extends StatelessWidget {
  const _FullscreenWideTransport({required this.handler});

  final AuraAudioHandler handler;

  @override
  Widget build(BuildContext context) {
    final inactive = Colors.white.withValues(alpha: 0.55);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: handler.shuffleEnabled ? 'Karıştırmayı kapat' : 'Karıştır',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 38, height: 38),
          iconSize: 22,
          onPressed: handler.toggleShuffle,
          icon: Icon(Icons.shuffle_rounded, color: handler.shuffleEnabled ? Colors.white : inactive),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Önceki',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 40, height: 40),
          iconSize: 30,
          onPressed: handler.previous,
          icon: Icon(Icons.skip_previous_rounded, color: Colors.white.withValues(alpha: 0.88)),
        ),
        const SizedBox(width: 6),
        _MinimalPlayButton(handler: handler),
        const SizedBox(width: 6),
        IconButton(
          tooltip: 'Sonraki',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 40, height: 40),
          iconSize: 30,
          onPressed: handler.next,
          icon: Icon(Icons.skip_next_rounded, color: Colors.white.withValues(alpha: 0.88)),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: switch (handler.repeatMode) {
            PlayRepeatMode.off => 'Tekrar kapalı',
            PlayRepeatMode.all => 'Tümünü tekrarla',
            PlayRepeatMode.one => 'Bir şarkıyı tekrarla',
          },
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 38, height: 38),
          iconSize: 22,
          onPressed: handler.cycleRepeatMode,
          icon: Icon(
            handler.repeatMode == PlayRepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
            color: handler.repeatMode == PlayRepeatMode.off ? inactive : Colors.white,
          ),
        ),
      ],
    );
  }
}

class _MinimalPlayButton extends StatelessWidget {
  const _MinimalPlayButton({required this.handler});

  final AuraAudioHandler handler;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: handler.playerStateStream,
      builder: (context, snapshot) {
        final state = snapshot.data;
        final playing = state != null ? state.playing : handler.isPlaying;
        return PressScale(
          scale: 0.88,
          child: Tooltip(
            message: playing ? 'Duraklat' : 'Çal',
            child: Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: handler.togglePlayPause,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeIn,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 0.6, end: 1).animate(anim),
                          child: child,
                        ),
                      ),
                      child: Icon(
                        playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        key: ValueKey<bool>(playing),
                        size: 38,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _VolumeControl extends StatefulWidget {
  const _VolumeControl({required this.handler});

  final AuraAudioHandler handler;

  @override
  State<_VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends State<_VolumeControl> {
  late double _value;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _value = widget.handler.volume.clamp(0.0, 1.0);
  }

  @override
  void didUpdateWidget(covariant _VolumeControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dragging) _value = widget.handler.volume.clamp(0.0, 1.0);
  }

  IconData get _icon {
    if (_value <= 0.001) return Icons.volume_off_rounded;
    if (_value < 0.5) return Icons.volume_down_rounded;
    return Icons.volume_up_rounded;
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(_icon, size: 19, color: Colors.white.withValues(alpha: 0.78)),
        const SizedBox(width: 6),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3.5,
              activeTrackColor: Colors.white.withValues(alpha: 0.9),
              inactiveTrackColor: Colors.white.withValues(alpha: 0.18),
              thumbColor: Colors.white,
              overlayColor: Colors.white.withValues(alpha: 0.10),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4.5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
              padding: EdgeInsets.zero,
            ),
            child: Slider(
              value: _value,
              onChanged: (v) {
                setState(() => _value = v);
                widget.handler.setVolume(v);
              },
              onChangeStart: (_) => _dragging = true,
              onChangeEnd: (v) {
                _dragging = false;
                widget.handler.setVolume(v);
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _RoundPlayButton extends StatelessWidget {
  const _RoundPlayButton({required this.handler, this.size = 64, this.iconSize = 38});

  final AuraAudioHandler handler;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: handler.playerStateStream,
      builder: (context, snapshot) {
        final state = snapshot.data;
        final playing = state != null ? state.playing : handler.isPlaying;
        final Widget iconChild = Icon(
          playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
          key: ValueKey<bool>(playing),
          size: iconSize,
          color: const Color(0xFF2A1B5E),
        );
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
                  width: size,
                  height: size,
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
                      child: iconChild,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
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
          _RoundPlayButton(handler: handler, size: 68, iconSize: 42),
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
