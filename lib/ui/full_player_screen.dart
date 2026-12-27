import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:provider/provider.dart';

import '../core/cover_palette.dart';
import '../core/format.dart';
import '../core/lyrics.dart';
import '../core/lyrics_service.dart';
import '../core/models.dart';
import '../data/downloads_controller.dart';
import '../data/library_controller.dart';
import '../data/settings_controller.dart';
import '../player/audio_handler.dart';
import 'fullscreen_lyrics_screen.dart';
import 'theme.dart';
import 'track_actions.dart';
import 'widgets/ambient_backdrop.dart';
import 'widgets/cover_art.dart';
import 'widgets/lyrics_view.dart';
import 'widgets/playing_bars.dart';
import 'widgets/press_scale.dart';
import 'widgets/queue_view.dart';
import 'widgets/states.dart';

Future<void> openFullPlayer(BuildContext context) {
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, animation, __) => const FullPlayerScreen(),
      transitionsBuilder: (_, animation, __, child) {
        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

class FullPlayerScreen extends StatefulWidget {
  const FullPlayerScreen({super.key});

  @override
  State<FullPlayerScreen> createState() => _FullPlayerScreenState();
}

class _FullPlayerScreenState extends State<FullPlayerScreen> {
  String? _lyricsTrackId;
  LyricsResult? _lyrics;
  bool _lyricsLoading = false;
  bool _lyricsFailed = false;
  int _panelTab = 0; // 0 = queue, 1 = lyrics (wide layout)
  StreamSubscription<LyricsResult?>? _lyricsSub;
  CoverPaletteColors? _coverPalette;
  String? _paletteThumbnail;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final handler = context.watch<AuraAudioHandler>();
    final track = handler.current;
    if (track != null && track.videoId != _lyricsTrackId) {
      _lyricsTrackId = track.videoId;
      _lyrics = null;
      _lyricsFailed = false;
      _loadLyrics(track);
    }
    _syncCoverPalette(track?.thumbnail ?? '');
  }

  void _syncCoverPalette(String thumbnail) {
    final url = thumbnail.trim();
    if (url == _paletteThumbnail) return;
    _paletteThumbnail = url;
    _coverPalette = CoverPalette.cached(url);
    if (_coverPalette != null || url.isEmpty) return;
    CoverPalette.forUrl(url).then((palette) {
      if (!mounted || _paletteThumbnail != url) return;
      if (palette != null) setState(() => _coverPalette = palette);
    });
  }

  List<Color> _glowColors(BuildContext context, LinearGradient fallback) {
    final palette = _coverPalette;
    if (palette != null) return palette.glows;
    final scheme = Theme.of(context).colorScheme;
    return [
      for (final c in fallback.colors) HSLColor.fromColor(c).withLightness(0.62).withSaturation(0.84).toColor(),
      scheme.primary,
      scheme.secondary,
      scheme.tertiary,
    ];
  }

  @override
  void dispose() {
    _lyricsSub?.cancel();
    super.dispose();
  }

  /// Subscribes to the lyrics stream: line-synced lyrics appear as soon as
  /// they arrive, then automatically upgrade to word/syllable karaoke timing
  /// if LiriQo or Better Lyrics can provide it.
  void _loadLyrics(Track track, {bool force = false}) {
    _lyricsSub?.cancel();
    setState(() {
      _lyricsLoading = true;
      _lyricsFailed = false;
    });
    final service = context.read<LyricsService>();
    _lyricsSub = service.watchLyrics(track, force: force).listen(
      (result) {
        if (!mounted || _lyricsTrackId != track.videoId) return;
        setState(() {
          if (result != null) {
            _lyrics = result;
            _lyricsLoading = false;
            _lyricsFailed = false;
          } else {
            _lyricsLoading = false;
            _lyricsFailed = _lyrics == null;
          }
        });
      },
      onError: (Object _) {
        if (!mounted || _lyricsTrackId != track.videoId) return;
        setState(() {
          _lyricsLoading = false;
          _lyricsFailed = _lyrics == null;
        });
      },
    );
  }

  Future<void> _openQueueSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheetContext) {
        final height = MediaQuery.sizeOf(sheetContext).height * 0.74;
        return SafeArea(
          top: false,
          child: SizedBox(
            height: height,
            child: Column(
              children: [
                const SheetHandle(),
                Expanded(child: QueueView(onClose: () => Navigator.of(sheetContext).pop())),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openLyricsSheet() async {
    final handler = context.read<AuraAudioHandler>();
    final service = context.read<LyricsService>();
    final track = handler.current;
    if (track == null) return;
    // If the lyrics request failed silently, retry when the user opens the sheet.
    if (_lyricsTrackId == track.videoId && _lyricsFailed && !_lyricsLoading) {
      _loadLyrics(track, force: true);
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheetContext) {
        final height = MediaQuery.sizeOf(sheetContext).height * 0.78;
        return SafeArea(
          top: false,
          child: SizedBox(
            height: height,
            child: Column(
              children: [
                const SheetHandle(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 8, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Şarkı sözleri',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Theme.of(sheetContext).colorScheme.onSurface,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Tam ekran canlı sözler',
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          openFullscreenLyrics(context);
                        },
                        icon: const Icon(Icons.open_in_full_rounded, size: 20),
                      ),
                      IconButton(
                        tooltip: 'Kapat',
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ChangeNotifierProvider<AuraAudioHandler>.value(
                    value: handler,
                    child: _SheetLyrics(service: service),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openSleepSheet() async {
    final handler = context.read<AuraAudioHandler>();
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (sheetContext) {
        final remaining = handler.sleepAt?.difference(DateTime.now());
        final options = <(String, Duration?)>[
          ('Kapalı', null),
          ('5 dakika', const Duration(minutes: 5)),
          ('15 dakika', const Duration(minutes: 15)),
          ('30 dakika', const Duration(minutes: 30)),
          ('1 saat', const Duration(hours: 1)),
          ('2 saat', const Duration(hours: 2)),
        ];
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SheetHandle(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
                  child: Row(
                    children: [
                      Icon(Icons.bedtime_rounded, size: 20, color: Theme.of(sheetContext).colorScheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          handler.hasSleepTimer && remaining != null && !remaining.isNegative
                              ? 'Uyku zamanlayıcısı — kalan ${formatDuration(remaining)}'
                              : 'Uyku zamanlayıcısı',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                ),
                for (final (label, delay) in options)
                  MenuTile(
                    icon: delay == null
                        ? Icons.timer_off_rounded
                        : (handler.hasSleepTimer && handler.sleepAt != null && _matchesRemaining(handler, delay)
                            ? Icons.radio_button_checked_rounded
                            : Icons.timer_outlined),
                    title: label,
                    iconColor: handler.hasSleepTimer && handler.sleepAt != null && delay != null && _matchesRemaining(handler, delay)
                        ? Theme.of(sheetContext).colorScheme.primary
                        : null,
                    onTap: () {
                      handler.setSleepTimer(delay);
                      Navigator.of(sheetContext).pop();
                      final m = ScaffoldMessenger.of(context);
                      showAppSnack(m, delay == null ? 'Uyku zamanlayıcısı kapatıldı' : 'Uyku zamanlayıcısı: $label');
                    },
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }

  bool _matchesRemaining(AuraAudioHandler handler, Duration delay) {
    final at = handler.sleepAt;
    if (at == null) return false;
    final remaining = at.difference(DateTime.now());
    return (remaining - delay).abs() < const Duration(seconds: 2);
  }

  @override
  Widget build(BuildContext context) {
    final handler = context.watch<AuraAudioHandler>();
    final settings = context.watch<SettingsController>();
    final track = handler.current;
    if (track == null) {
      return Scaffold(
        appBar: AppBar(leading: IconButton(icon: const Icon(Icons.keyboard_arrow_down_rounded), onPressed: () => Navigator.of(context).maybePop())),
        body: const MessageView(icon: Icons.music_off_rounded, title: 'Çalan bir şarkı yok', message: 'Bir şarkı seçtiğinde burada kontrol edebilirsin.'),
      );
    }

    final size = MediaQuery.sizeOf(context);
    final isWide = size.width >= 960 && size.height >= 520;
    final gradient = playerGradient(track.videoId);
    final effectsEnabled = settings.visualEffects && !MediaQuery.disableAnimationsOf(context);
    final playing = handler.isPlaying && !handler.isLoading;

    final content = isWide
        ? _buildWide(context, handler, track, gradient, effectsEnabled: effectsEnabled, palette: _coverPalette)
        : _buildNarrow(context, handler, track, gradient, effectsEnabled: effectsEnabled, palette: _coverPalette);

    return Scaffold(
      backgroundColor: const Color(0xFF0B0A12),
      body: Stack(
        fit: StackFit.expand,
        children: [
          AmbientBackdrop(
            trackId: track.videoId,
            thumbnail: track.thumbnail,
            fallbackGradient: gradient,
            playing: playing,
            effectsEnabled: effectsEnabled,
          ),
          SafeArea(child: content),
        ],
      ),
    );
  }

  Widget _topBar(
    BuildContext context,
    AuraAudioHandler handler,
    Track track, {
    bool wide = false,
    required bool effectsEnabled,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Kapat',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 30),
          ),
          Expanded(
            child: Column(
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 10,
                      height: 10,
                      child: PlayingBars(size: 10, color: Colors.white.withValues(alpha: 0.7), playing: handler.isPlaying),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'ÇALIYOR',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: Colors.white.withValues(alpha: 0.65)),
                    ),
                  ],
                ),
                const SizedBox(height: 1),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(begin: const Offset(0, 0.4), end: Offset.zero).animate(anim),
                      child: child,
                    ),
                  ),
                  child: Text(
                    track.album?.isNotEmpty == true ? track.album! : 'OpenSora',
                    key: ValueKey<String>('${track.videoId}-${track.album ?? ''}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: effectsEnabled ? 'Efektleri kapat' : 'Efektleri aç',
            onPressed: () => context.read<SettingsController>().setVisualEffects(!effectsEnabled),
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
          IconButton(
            tooltip: 'Diğer seçenekler',
            onPressed: () => showTrackMenu(context, track),
            icon: const Icon(Icons.more_horiz_rounded, color: Colors.white, size: 28),
          ),
        ],
      ),
    );
  }

  Widget _artWork(Track track, double size) {
    return Hero(
      tag: trackArtHeroTag(track.videoId),
      flightShuttleBuilder: coverHeroFlightShuttleBuilder,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 460),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.92, end: 1).animate(anim),
            child: child,
          ),
        ),
        child: Container(
          key: ValueKey<String>(track.videoId),
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 40, offset: const Offset(0, 18)),
            ],
          ),
          child: CoverArt(url: track.thumbnail, size: size, radius: 26),
        ),
      ),
    );
  }

  Widget _titleBlock(BuildContext context, Track track, AuraAudioHandler handler, {double titleSize = 22}) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 320),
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
            style: TextStyle(fontSize: titleSize, fontWeight: FontWeight.w800, color: Colors.white, height: 1.2, letterSpacing: -0.3),
          ),
          const SizedBox(height: 6),
          Text(
            track.artistLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: Colors.white.withValues(alpha: 0.72)),
          ),
        ],
      ),
    );
  }

  Widget _seekBar(BuildContext context, AuraAudioHandler handler, Track track) {
    return _SeekBar(handler: handler, fallbackDuration: track.duration);
  }

  Widget _controls(BuildContext context, AuraAudioHandler handler) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        IconButton(
          tooltip: handler.shuffleEnabled ? 'Karıştırmayı kapat' : 'Karıştır',
          iconSize: 26,
          onPressed: handler.toggleShuffle,
          icon: Icon(Icons.shuffle_rounded, color: handler.shuffleEnabled ? scheme.secondary : Colors.white.withValues(alpha: 0.75)),
        ),
        IconButton(
          tooltip: 'Önceki',
          iconSize: 36,
          onPressed: handler.previous,
          icon: const Icon(Icons.skip_previous_rounded, color: Colors.white),
        ),
        _BigPlayButton(handler: handler),
        IconButton(
          tooltip: 'Sonraki',
          iconSize: 36,
          onPressed: handler.next,
          icon: const Icon(Icons.skip_next_rounded, color: Colors.white),
        ),
        IconButton(
          tooltip: switch (handler.repeatMode) {
            PlayRepeatMode.off => 'Tekrar kapalı',
            PlayRepeatMode.all => 'Tümünü tekrarla',
            PlayRepeatMode.one => 'Bir şarkıyı tekrarla',
          },
          iconSize: 26,
          onPressed: handler.cycleRepeatMode,
          icon: Icon(
            handler.repeatMode == PlayRepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
            color: handler.repeatMode == PlayRepeatMode.off ? Colors.white.withValues(alpha: 0.75) : scheme.secondary,
          ),
        ),
      ],
    );
  }

  Widget _buildNarrow(
    BuildContext context,
    AuraAudioHandler handler,
    Track track,
    LinearGradient gradient, {
    required bool effectsEnabled,
    CoverPaletteColors? palette,
  }) {
    final library = context.watch<LibraryController>();
    final downloads = context.watch<DownloadsController>();
    final liked = library.isLiked(track.videoId);
    final downloaded = library.isDownloaded(track.videoId);
    final downloading = downloads.isDownloading(track.videoId);

    return LayoutBuilder(
      builder: (context, constraints) {
        final artSize = (constraints.maxWidth * 0.78).clamp(180.0, 360.0).toDouble();
        return Column(
          children: [
            _topBar(context, handler, track, effectsEnabled: effectsEnabled),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight - 20),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SizedBox(height: 8),
                      _ArtworkStage(
                        artwork: _artWork(track, artSize),
                        size: artSize,
                        playing: handler.isPlaying && !handler.isLoading,
                        effectsEnabled: effectsEnabled,
                        glowColors: _glowColors(context, gradient),
                      ),
                      const SizedBox(height: 26),
                      Row(
                        children: [
                          Expanded(child: _titleBlock(context, track, handler)),
                          IconButton(
                            tooltip: liked ? 'Beğeniyi kaldır' : 'Beğen',
                            onPressed: () => library.toggleLike(track),
                            icon: Icon(
                              liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                              color: liked ? const Color(0xFFFF6B9A) : Colors.white.withValues(alpha: 0.85),
                              size: 26,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _seekBar(context, handler, track),
                      const SizedBox(height: 4),
                      _controls(context, handler),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _ActionIcon(
                            icon: Icons.lyrics_rounded,
                            tooltip: 'Şarkı sözleri',
                            active: false,
                            onTap: _openLyricsSheet,
                          ),
                          _ActionIcon(
                            icon: Icons.open_in_full_rounded,
                            tooltip: 'Tam ekran canlı sözler',
                            onTap: () => openFullscreenLyrics(context),
                          ),
                          _DownloadAction(
                            track: track,
                            downloaded: downloaded,
                            downloading: downloading,
                            progress: downloads.progressOf(track.videoId),
                            downloads: downloads,
                            onColor: Colors.white,
                          ),
                          _ActionIcon(
                            icon: Icons.queue_music_rounded,
                            tooltip: 'Sıra',
                            onTap: _openQueueSheet,
                          ),
                          _ActionIcon(
                            icon: Icons.bedtime_rounded,
                            tooltip: 'Uyku zamanlayıcısı',
                            active: handler.hasSleepTimer,
                            onTap: _openSleepSheet,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildWide(
    BuildContext context,
    AuraAudioHandler handler,
    Track track,
    LinearGradient gradient, {
    required bool effectsEnabled,
    CoverPaletteColors? palette,
  }) {
    final library = context.watch<LibraryController>();
    final downloads = context.watch<DownloadsController>();
    final liked = library.isLiked(track.videoId);
    final downloaded = library.isDownloaded(track.videoId);
    final downloading = downloads.isDownloading(track.videoId);

    final left = Column(
      children: [
        _topBar(context, handler, track, wide: true, effectsEnabled: effectsEnabled),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(36, 8, 36, 20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LayoutBuilder(
                      builder: (context, c) {
                        final artSize = (c.maxWidth * 0.86).clamp(220.0, 380.0).toDouble();
                        return _ArtworkStage(
                          artwork: _artWork(track, artSize),
                          size: artSize,
                          playing: handler.isPlaying && !handler.isLoading,
                          effectsEnabled: effectsEnabled,
                          glowColors: _glowColors(context, gradient),
                        );
                      },
                    ),
                    const SizedBox(height: 28),
                    Row(
                      children: [
                        Expanded(child: _titleBlock(context, track, handler, titleSize: 25)),
                        IconButton(
                          tooltip: liked ? 'Beğeniyi kaldır' : 'Beğen',
                          onPressed: () => library.toggleLike(track),
                          icon: Icon(
                            liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                            color: liked ? const Color(0xFFFF6B9A) : Colors.white.withValues(alpha: 0.85),
                            size: 28,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _seekBar(context, handler, track),
                    const SizedBox(height: 6),
                    _controls(context, handler),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _DownloadAction(
                          track: track,
                          downloaded: downloaded,
                          downloading: downloading,
                          progress: downloads.progressOf(track.videoId),
                          downloads: downloads,
                          onColor: Colors.white,
                        ),
                        _ActionIcon(
                          icon: Icons.bedtime_rounded,
                          tooltip: 'Uyku zamanlayıcısı',
                          active: handler.hasSleepTimer,
                          onTap: _openSleepSheet,
                        ),
                        _ActionIcon(
                          icon: Icons.more_horiz_rounded,
                          tooltip: 'Diğer seçenekler',
                          onTap: () => showTrackMenu(context, track),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );

    final panelBody = Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: effectsEnabled ? 0.075 : 0.09),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(
              children: [
                _PanelTab(
                  icon: Icons.queue_music_rounded,
                  label: 'Sıra (${handler.playQueue.length})',
                  selected: _panelTab == 0,
                  onTap: () => setState(() => _panelTab = 0),
                ),
                const SizedBox(width: 8),
                _PanelTab(
                  icon: Icons.lyrics_rounded,
                  label: 'Şarkı sözleri',
                  selected: _panelTab == 1,
                  onTap: () => setState(() => _panelTab = 1),
                ),
                if (_panelTab == 1)
                  IconButton(
                    tooltip: 'Tam ekran canlı sözler',
                    onPressed: () => openFullscreenLyrics(context),
                    icon: Icon(Icons.open_in_full_rounded, size: 18, color: Colors.white.withValues(alpha: 0.78)),
                  ),
              ],
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeIn,
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topCenter,
                children: [...previous, if (current != null) current],
              ),
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(begin: const Offset(0, 0.035), end: Offset.zero).animate(anim),
                  child: child,
                ),
              ),
              child: _panelTab == 0
                  ? KeyedSubtree(
                      key: const ValueKey<String>('queue'),
                      child: Theme(
                        data: Theme.of(context).copyWith(
                          textTheme: Theme.of(context).textTheme.apply(bodyColor: Colors.white, displayColor: Colors.white),
                        ),
                        child: DefaultTextStyle.merge(
                          style: const TextStyle(color: Colors.white),
                          child: IconTheme.merge(
                            data: const IconThemeData(color: Colors.white70),
                            child: QueueView(onClose: () => Navigator.of(context).maybePop()),
                          ),
                        ),
                      ),
                    )
                  : KeyedSubtree(
                      key: const ValueKey<String>('lyrics'),
                      child: _LyricsPanel(
                        lyrics: _lyrics,
                        loading: _lyricsLoading && _lyrics == null,
                        handler: handler,
                        onRetry: () => _loadLyrics(track, force: true),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );

    final panel = effectsEnabled
        ? ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
              child: panelBody,
            ),
          )
        : panelBody;

    return Column(
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 6, child: left),
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 12, 20, 20),
                child: SizedBox(width: (MediaQuery.sizeOf(context).width * 0.32).clamp(320.0, 430.0).toDouble(), child: panel),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LyricsPanel extends StatelessWidget {
  const _LyricsPanel({required this.lyrics, required this.loading, required this.handler, required this.onRetry});

  final LyricsResult? lyrics;
  final bool loading;
  final AuraAudioHandler handler;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    if (lyrics == null && loading) {
      return const LoadingView(label: 'Sözler aranıyor…');
    }
    if (lyrics == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lyrics_outlined, size: 34, color: Colors.white54),
              const SizedBox(height: 10),
              const Text('Şarkı sözü bulunamadı', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white)),
              const SizedBox(height: 4),
              Text(
                'LiriQo, Better Lyrics, LRCLIB veya YouTube Music bu parça için söz döndürmedi.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, height: 1.35, color: Colors.white.withValues(alpha: 0.6)),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: onRetry,
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: BorderSide(color: Colors.white.withValues(alpha: 0.3))),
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
        );
      },
    );
  }
}

class _SheetLyrics extends StatefulWidget {
  const _SheetLyrics({required this.service});

  final LyricsService service;

  @override
  State<_SheetLyrics> createState() => _SheetLyricsState();
}

class _SheetLyricsState extends State<_SheetLyrics> {
  LyricsResult? _result;
  bool _loading = true;
  bool _failed = false;
  String? _trackId;
  StreamSubscription<LyricsResult?>? _sub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Follow the player: if the queue advances while the sheet is open, load
    // the new track's lyrics instead of showing the previous song's lines.
    final track = context.watch<AuraAudioHandler>().current;
    if (track != null && track.videoId != _trackId) {
      _trackId = track.videoId;
      _listen(track, fromDependencies: true);
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _listen(Track track, {bool force = false, bool fromDependencies = false}) {
    _sub?.cancel();
    void reset() {
      _result = null;
      _loading = true;
      _failed = false;
    }

    if (fromDependencies) {
      reset();
    } else {
      setState(reset);
    }
    _sub = widget.service.watchLyrics(track, force: force).listen(
      (r) {
        if (!mounted || _trackId != track.videoId) return;
        setState(() {
          if (r != null) {
            _result = r;
            _loading = false;
            _failed = false;
          } else {
            _loading = false;
            _failed = _result == null;
          }
        });
      },
      onError: (Object _) {
        if (!mounted || _trackId != track.videoId) return;
        setState(() {
          _loading = false;
          _failed = _result == null;
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    if (_loading && _result == null) return const LoadingView(label: 'Sözler aranıyor…');
    if (_result == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Şarkı sözü bulunamadı', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.onSurface)),
              const SizedBox(height: 4),
              Text(
                'LiriQo, Better Lyrics, LRCLIB veya YouTube Music bu parça için söz döndürmedi.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, height: 1.35, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _failed
                    ? () {
                        final track = context.read<AuraAudioHandler>().current;
                        if (track != null) _listen(track, force: true);
                      }
                    : null,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Tekrar dene'),
              ),
            ],
          ),
        ),
      );
    }
    final handler = context.watch<AuraAudioHandler>();
    final dark = Theme.of(context).brightness == Brightness.dark;
    return StreamBuilder<Duration>(
      stream: handler.positionStream,
      initialData: handler.position,
      builder: (context, snap) => LyricsView(
        lyrics: _result,
        position: snap.data ?? Duration.zero,
        duration: handler.duration,
        playing: handler.isPlaying && !handler.isLoading,
        offset: Duration(milliseconds: settings.lyricsOffsetMs),
        onOffsetChanged: (offset) => context.read<SettingsController>().setLyricsOffsetMs(offset.inMilliseconds),
        onSeek: (ms) => handler.seek(Duration(milliseconds: ms)),
        onDark: dark,
      ),
    );
  }
}

class _PanelTab extends StatelessWidget {
  const _PanelTab({required this.icon, required this.label, required this.selected, required this.onTap});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final targetColor = selected ? Colors.white : Colors.white.withValues(alpha: 0.65);
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            decoration: BoxDecoration(
              color: selected ? Colors.white.withValues(alpha: 0.16) : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? Colors.white.withValues(alpha: 0.10) : Colors.transparent,
                width: 1,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TweenAnimationBuilder<Color?>(
                  tween: ColorTween(begin: targetColor, end: targetColor),
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  builder: (context, color, _) => Icon(icon, size: 18, color: color ?? targetColor),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOut,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : Colors.white.withValues(alpha: 0.7),
                    ),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BigPlayButton extends StatelessWidget {
  const _BigPlayButton({required this.handler});

  final AuraAudioHandler handler;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: handler.playerStateStream,
      builder: (context, snapshot) {
        final state = snapshot.data;
        final playing = state != null ? state.playing && state.processingState != ProcessingState.completed : handler.isPlaying;
        final loading = (state != null && (state.processingState == ProcessingState.loading || state.processingState == ProcessingState.buffering)) || handler.isLoading;
        final Widget iconChild = loading && playing
            ? const SizedBox(
                key: ValueKey<String>('loading'),
                width: 26,
                height: 26,
                child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFF2A1B5E)),
              )
            : Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                key: ValueKey<bool>(playing),
                size: 44,
                color: const Color(0xFF2A1B5E),
              );
        return PressScale(
          scale: 0.92,
          child: Tooltip(
            message: playing ? 'Duraklat' : 'Çal',
            child: Material(
              color: Colors.white,
              shape: const CircleBorder(),
              elevation: 0,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: handler.togglePlayPause,
                child: SizedBox(
                  width: 72,
                  height: 72,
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

class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.handler, this.fallbackDuration});

  final AuraAudioHandler handler;
  final Duration? fallbackDuration;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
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
            const nums = TextStyle(fontSize: 12, color: Colors.white70, fontFeatures: [FontFeature.tabularFigures()]);
            // Glides between the player's coarse position ticks; jumps directly
            // with the finger while dragging.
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
                        inactiveTrackColor: Colors.white.withValues(alpha: 0.22),
                        thumbColor: Colors.white,
                        overlayColor: Colors.white.withValues(alpha: 0.14),
                        trackHeight: 4.5,
                        thumbShape: RoundSliderThumbShape(enabledThumbRadius: _dragMs != null ? 8 : 6),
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

class _ActionIcon extends StatelessWidget {
  const _ActionIcon({required this.icon, required this.tooltip, required this.onTap, this.active = false});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      iconSize: 25,
      icon: Icon(icon, color: active ? scheme.secondary : Colors.white.withValues(alpha: 0.82)),
    );
  }
}

class _DownloadAction extends StatelessWidget {
  const _DownloadAction({
    required this.track,
    required this.downloaded,
    required this.downloading,
    required this.progress,
    required this.downloads,
    required this.onColor,
  });

  final Track track;
  final bool downloaded;
  final bool downloading;
  final double? progress;
  final DownloadsController downloads;
  final Color onColor;

  @override
  Widget build(BuildContext context) {
    final messenger = ScaffoldMessenger.of(context);
    if (downloading) {
      return Tooltip(
        message: 'İndiriliyor ${((progress ?? 0) * 100).round()}%',
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(value: progress == null || progress == 0 ? null : progress, strokeWidth: 2.6, color: onColor, backgroundColor: onColor.withValues(alpha: 0.25)),
            ),
          ),
        ),
      );
    }
    return IconButton(
      tooltip: downloaded ? 'İndirmeyi sil' : 'Çevrimdışı için indir',
      iconSize: 25,
      onPressed: () async {
        if (downloaded) {
          await downloads.deleteDownload(track.videoId);
          showAppSnack(messenger, 'İndirme silindi');
        } else {
          showAppSnack(messenger, 'İndiriliyor: ${track.title}');
          final ok = await downloads.downloadTrack(track);
          showAppSnack(messenger, ok ? 'İndirildi: ${track.title}' : 'İndirilemedi: ${track.title}');
        }
      },
      icon: Icon(
        downloaded ? Icons.download_done_rounded : Icons.download_rounded,
        color: downloaded ? const Color(0xFF7CE8C8) : onColor.withValues(alpha: 0.82),
      ),
    );
  }
}

/// Animated presentation for the now-playing artwork: pulsing palette halo,
/// slowly orbiting light arcs and a gentle breathing/floating motion. When
/// effects are disabled it renders the plain breaking-free artwork (no ticker).
class _ArtworkStage extends StatefulWidget {
  const _ArtworkStage({
    required this.artwork,
    required this.size,
    required this.playing,
    required this.effectsEnabled,
    required this.glowColors,
  });

  final Widget artwork;
  final double size;
  final bool playing;
  final bool effectsEnabled;
  final List<Color> glowColors;

  @override
  State<_ArtworkStage> createState() => _ArtworkStageState();
}

class _ArtworkStageState extends State<_ArtworkStage> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(seconds: 9));
    _sync();
  }

  @override
  void didUpdateWidget(covariant _ArtworkStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final run = widget.effectsEnabled && widget.playing;
    if (run && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!run && _controller.isAnimating) {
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
    if (!widget.effectsEnabled) return widget.artwork;
    final colors = widget.glowColors;
    final c1 = colors.isNotEmpty ? colors[0] : const Color(0xFFA79BFF);
    final c2 = colors.length > 1 ? colors[1] : const Color(0xFFFF8FCB);
    final c3 = colors.length > 2 ? colors[2] : c1;
    final orbitColors = <Color>[c1, c2, c3];
    final size = widget.size;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.artwork,
      builder: (context, child) {
        final t = _controller.value * 2 * math.pi;
        final pulse = 0.5 + 0.5 * math.sin(t * 8);
        final scale = 1 + 0.012 * math.sin(t * 2) + 0.006 * pulse;
        final dy = 5.0 * math.sin(t);
        return Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Positioned(
              left: -size * 0.24,
              top: -size * 0.24,
              width: size * 1.48,
              height: size * 1.48,
              child: IgnorePointer(
                child: Transform.scale(
                  scale: 1 + 0.045 * pulse,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          c1.withValues(alpha: 0.46 + 0.10 * pulse),
                          c2.withValues(alpha: 0.22),
                          c3.withValues(alpha: 0.08),
                          const Color(0x00000000),
                        ],
                        stops: const [0.0, 0.38, 0.68, 1.0],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: -size * 0.07,
              top: -size * 0.07,
              width: size * 1.14,
              height: size * 1.14,
              child: IgnorePointer(
                child: CustomPaint(painter: _OrbitPainter(angle: t, colors: orbitColors)),
              ),
            ),
            Transform.translate(
              offset: Offset(0, dy),
              child: Transform.scale(scale: scale, child: child),
            ),
          ],
        );
      },
    );
  }
}

class _OrbitPainter extends CustomPainter {
  _OrbitPainter({required this.angle, required this.colors});

  final double angle;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 2;
    if (radius <= 0) return;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final c1 = colors.isNotEmpty ? colors[0] : Colors.white;
    final c2 = colors.length > 1 ? colors[1] : c1;
    final c3 = colors.length > 2 ? colors[2] : c1;

    void arc(double start, double sweep, Color color, double width, double alpha) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width
        ..color = color.withValues(alpha: alpha)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2);
      canvas.drawArc(rect, start, sweep, false, paint);
    }

    arc(angle, 1.15, c1, 1.8, 0.85);
    arc(angle + math.pi * 0.85, 0.7, c2, 1.4, 0.6);
    arc(-angle * 0.7 + math.pi * 0.35, 0.5, c3, 1.2, 0.5);

    final dot = Offset(center.dx + radius * math.cos(angle * 1.2), center.dy + radius * math.sin(angle * 1.2));
    canvas.drawCircle(
      dot,
      2.4,
      Paint()
        ..color = Color.lerp(c1, Colors.white, 0.55)!.withValues(alpha: 0.9)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
    );
  }

  @override
  bool shouldRepaint(covariant _OrbitPainter oldDelegate) =>
      oldDelegate.angle != angle || oldDelegate.colors != colors;
}
