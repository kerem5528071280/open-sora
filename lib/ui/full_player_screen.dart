import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/lyrics.dart';
import '../core/lyrics_service.dart';
import '../core/models.dart';
import '../data/downloads_controller.dart';
import '../data/library_controller.dart';
import '../player/audio_handler.dart';
import 'theme.dart';
import 'track_actions.dart';
import 'widgets/cover_art.dart';
import 'widgets/lyrics_view.dart';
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
  }

  Future<void> _loadLyrics(Track track, {bool force = false}) async {
    setState(() {
      _lyricsLoading = true;
      _lyricsFailed = false;
    });
    final service = context.read<LyricsService>();
    LyricsResult? result;
    try {
      result = await service.getLyrics(track, force: force);
    } catch (_) {
      result = null;
    }
    if (!mounted || _lyricsTrackId != track.videoId) return;
    setState(() {
      _lyrics = result;
      _lyricsLoading = false;
      _lyricsFailed = result == null;
    });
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
      unawaited(_loadLyrics(track, force: true));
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
                    child: _SheetLyrics(track: track, service: service),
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

    final content = isWide
        ? _buildWide(context, handler, track, gradient)
        : _buildNarrow(context, handler, track, gradient);

    return Scaffold(
      backgroundColor: const Color(0xFF0B0A12),
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 600),
        decoration: BoxDecoration(gradient: gradient),
        child: SafeArea(child: content),
      ),
    );
  }

  Widget _topBar(BuildContext context, AuraAudioHandler handler, Track track, {bool wide = false}) {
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
                Text(
                  'ÇALIYOR',
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: Colors.white.withValues(alpha: 0.65)),
                ),
                const SizedBox(height: 1),
                Text(
                  track.album?.isNotEmpty == true ? track.album! : 'OpenSora',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white),
                ),
              ],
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
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 40, offset: const Offset(0, 18)),
        ],
      ),
      child: CoverArt(url: track.thumbnail, size: size, radius: 26),
    );
  }

  Widget _titleBlock(BuildContext context, Track track, AuraAudioHandler handler, {double titleSize = 22}) {
    return Column(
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

  Widget _buildNarrow(BuildContext context, AuraAudioHandler handler, Track track, LinearGradient gradient) {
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
            _topBar(context, handler, track),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight - 20),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SizedBox(height: 8),
                      _artWork(track, artSize),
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

  Widget _buildWide(BuildContext context, AuraAudioHandler handler, Track track, LinearGradient gradient) {
    final library = context.watch<LibraryController>();
    final downloads = context.watch<DownloadsController>();
    final liked = library.isLiked(track.videoId);
    final downloaded = library.isDownloaded(track.videoId);
    final downloading = downloads.isDownloading(track.videoId);

    final left = Column(
      children: [
        _topBar(context, handler, track, wide: true),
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
                      builder: (context, c) => _artWork(track, (c.maxWidth * 0.86).clamp(220.0, 380.0).toDouble()),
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

    final panel = Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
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
              ],
            ),
          ),
          Expanded(
            child: _panelTab == 0
                ? Theme(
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
                  )
                : _LyricsPanel(
                    lyrics: _lyrics,
                    loading: _lyricsLoading && _lyrics == null,
                    handler: handler,
                    onRetry: () => _loadLyrics(track, force: true),
                  ),
          ),
        ],
      ),
    );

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
              Text('LRCLIB veya YouTube Music bu parça için söz döndürmedi.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: Colors.white.withValues(alpha: 0.6))),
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
          onSeek: (ms) => handler.seek(Duration(milliseconds: ms)),
        );
      },
    );
  }
}

class _SheetLyrics extends StatefulWidget {
  const _SheetLyrics({required this.track, required this.service});

  final Track track;
  final LyricsService service;

  @override
  State<_SheetLyrics> createState() => _SheetLyricsState();
}

class _SheetLyricsState extends State<_SheetLyrics> {
  LyricsResult? _result;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    LyricsResult? r;
    try {
      r = await widget.service.getLyrics(widget.track, force: force);
    } catch (_) {
      r = null;
    }
    if (!mounted) return;
    setState(() {
      _result = r;
      _loading = false;
      _failed = r == null;
    });
  }

  @override
  Widget build(BuildContext context) {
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
              Text('LRCLIB veya YouTube Music bu parça için söz döndürmedi.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _failed ? () => _load(force: true) : null,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Tekrar dene'),
              ),
            ],
          ),
        ),
      );
    }
    final handler = context.watch<AuraAudioHandler>();
    return StreamBuilder<Duration>(
      stream: handler.positionStream,
      initialData: handler.position,
      builder: (context, snap) => LyricsView(
        lyrics: _result,
        position: snap.data ?? Duration.zero,
        onSeek: (ms) => handler.seek(Duration(milliseconds: ms)),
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
    return Expanded(
      child: Material(
        color: selected ? Colors.white.withValues(alpha: 0.16) : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: selected ? Colors.white : Colors.white.withValues(alpha: 0.65)),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: selected ? Colors.white : Colors.white.withValues(alpha: 0.7)),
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
        return Tooltip(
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
                  child: loading && playing
                      ? const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFF2A1B5E)))
                      : Icon(
                          playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          size: 44,
                          color: const Color(0xFF2A1B5E),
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
            final posMs = _dragMs ?? position.inMilliseconds.toDouble().clamp(0.0, maxMs);
            final shownPos = Duration(milliseconds: (_dragMs ?? position.inMilliseconds.toDouble().clamp(0.0, maxMs)).round());
            final shownTotal = duration ?? (widget.handler.current?.duration ?? Duration.zero);
            const nums = TextStyle(fontSize: 12, color: Colors.white70, fontFeatures: [FontFeature.tabularFigures()]);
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
                    value: posMs,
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
