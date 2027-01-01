import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/home_mixer.dart';
import '../core/models.dart';
import '../core/music_api.dart';
import '../data/library_controller.dart';
import '../data/settings_controller.dart';
import '../player/audio_handler.dart';
import 'theme.dart';
import 'widgets/cover_art.dart';
import 'widgets/media_carousel.dart';
import 'widgets/mix_art.dart';
import 'widgets/states.dart';

/// Personalized home: a Liner-inspired "My Wave" hero, daily mixes generated
/// from listening history and track/album shelves.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<HomeSection>? _sections;
  List<HomeMix> _mixes = const [];
  List<Track> _fallbackTracks = const [];
  bool _loading = true;
  String? _error;
  String? _localeKey;
  String _mixSignature = '';
  int _requestSeq = 0;
  int _hydrateSeq = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = context.watch<SettingsController>();
    final library = context.watch<LibraryController>();
    final key = '${settings.hl}-${settings.gl}';
    if (key != _localeKey) {
      _localeKey = key;
      _load();
      return;
    }
    if (!_loading && _sections != null) {
      final signature = _signatureOf(library);
      if (signature != _mixSignature) {
        _mixSignature = signature;
        _mixes = buildHomeMixes(
          recent: library.recent,
          liked: library.liked,
          playlists: library.playlists,
          fallback: _fallbackTracks,
        );
        unawaited(_hydrateMixes());
      }
    }
  }

  String _signatureOf(LibraryController library) {
    final recent = library.recent.take(12).map((t) => t.videoId).join(',');
    final liked = library.liked.map((t) => t.videoId).join(',');
    final playlists = library.playlists.map((p) => '${p.id}:${p.tracks.length}').join(',');
    return '$recent|$liked|$playlists';
  }

  Future<void> _load() async {
    final seq = ++_requestSeq;
    final api = context.read<MusicApi>();
    final library = context.read<LibraryController>();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await api.getHome();
      if (!mounted || seq != _requestSeq) return;
      final fallback = _fallbackFromSections(data);
      final signature = _signatureOf(library);
      final mixes = buildHomeMixes(
        recent: library.recent,
        liked: library.liked,
        playlists: library.playlists,
        fallback: fallback,
      );
      setState(() {
        _sections = data;
        _fallbackTracks = fallback;
        _mixes = mixes;
        _mixSignature = signature;
        _loading = false;
        _error = null;
      });
      unawaited(_hydrateMixes());
    } on MusicApiException catch (e) {
      if (!mounted || seq != _requestSeq) return;
      if (_applyLocalFallback(library)) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || seq != _requestSeq) return;
      if (_applyLocalFallback(library)) return;
      setState(() {
        _error = 'Ana sayfa yüklenemedi.';
        _loading = false;
      });
    }
  }

  /// When the network is unavailable but the user has listening history, the
  /// personalized mixes can still be shown from local data.
  bool _applyLocalFallback(LibraryController library) {
    if (library.recent.isEmpty && library.liked.isEmpty && library.playlists.isEmpty) return false;
    final mixes = buildHomeMixes(recent: library.recent, liked: library.liked, playlists: library.playlists);
    if (mixes.isEmpty) return false;
    setState(() {
      _sections = const [];
      _fallbackTracks = const [];
      _mixes = mixes;
      _mixSignature = _signatureOf(library);
      _loading = false;
      _error = null;
    });
    unawaited(_hydrateMixes());
    return true;
  }

  List<Track> _fallbackFromSections(List<HomeSection> sections) {
    final seen = <String>{};
    final tracks = <Track>[];
    for (final section in sections) {
      for (final item in section.items) {
        final track = item.track;
        if (track != null && seen.add(track.videoId)) tracks.add(track);
        if (tracks.length >= 30) return tracks;
      }
    }
    return tracks;
  }

  Future<void> _hydrateMixes() async {
    if (_mixes.isEmpty) return;
    final seq = ++_hydrateSeq;
    final api = context.read<MusicApi>();
    final snapshot = List<HomeMix>.of(_mixes);
    final hydrated = await Future.wait(snapshot.map((mix) async {
      try {
        final radio = await api.getNext(videoId: mix.seed.videoId);
        return _mergeMixTracks(mix, radio.tracks);
      } catch (_) {
        return mix;
      }
    }));
    if (!mounted || seq != _hydrateSeq) return;
    final byId = {for (final mix in hydrated) mix.id: mix};
    setState(() {
      _mixes = [for (final mix in _mixes) byId[mix.id] ?? mix];
    });
  }

  HomeMix _mergeMixTracks(HomeMix mix, List<Track> radioTracks) {
    final seen = <String>{};
    final out = <Track>[];
    void add(Track track) {
      if (track.videoId.isNotEmpty && seen.add(track.videoId)) out.add(track);
    }

    add(mix.seed);
    for (final track in radioTracks) {
      add(track);
      if (out.length >= 30) break;
    }
    for (final track in mix.tracks) {
      add(track);
      if (out.length >= 30) break;
    }
    return mix.withTracks(out);
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 6) return 'İyi geceler';
    if (hour < 12) return 'Günaydın';
    if (hour < 18) return 'İyi günler';
    return 'İyi akşamlar';
  }

  List<MediaEntry> _entriesFor(List<Track> tracks, {int limit = 12}) {
    final seen = <String>{};
    final entries = <MediaEntry>[];
    for (final track in tracks) {
      if (!seen.add(track.videoId)) continue;
      entries.add(MediaEntry(
        kind: track.isVideo ? MediaKind.video : MediaKind.song,
        id: track.videoId,
        title: track.title,
        subtitle: track.artistLine,
        thumbnail: track.thumbnail,
        videoId: track.videoId,
        duration: track.duration,
        track: track,
      ));
      if (entries.length >= limit) break;
    }
    return entries;
  }

  void _playMix(HomeMix mix, {bool shuffle = false}) {
    final handler = context.read<AuraAudioHandler>();
    if (mix.tracks.isEmpty) return;
    handler.playTracks(mix.tracks, shuffle: shuffle);
  }

  @override
  Widget build(BuildContext context) {
    final desktop = isAdwaitaDesktop;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: desktop
          ? null
          : AppBar(
              titleSpacing: 20,
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BrandWordmark(fontSize: 23),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'reklamsız',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: scheme.primary, letterSpacing: 0.2),
                    ),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: 'Yenile',
                  onPressed: _loading ? null : _load,
                  icon: const Icon(Icons.refresh_rounded),
                ),
                const SizedBox(width: 6),
              ],
            ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final sections = _sections;
    if (sections == null) {
      if (_error != null) {
        return MessageView(
          icon: Icons.cloud_off_rounded,
          title: 'Ana sayfa yüklenemedi',
          message: _error,
          actionLabel: 'Tekrar dene',
          onAction: _load,
        );
      }
      return const LoadingView(label: 'Senin için seçiliyor…');
    }
    if (sections.isEmpty && _mixes.isEmpty) {
      return MessageView(
        icon: Icons.explore_off_rounded,
        title: 'Şimdilik içerik yok',
        message: 'Ana sayfa boş döndü. Biraz sonra tekrar dene veya arama yaparak keşfet.',
        actionLabel: 'Yenile',
        onAction: _load,
      );
    }

    final settings = context.watch<SettingsController>();
    final library = context.watch<LibraryController>();
    final desktop = isAdwaitaDesktop;
    final animate = settings.visualEffects && !MediaQuery.disableAnimationsOf(context);
    final heroMix = _mixes.isNotEmpty ? _mixes.first : null;
    final dailyMixes = _mixes.where((mix) => !mix.isMain).toList();
    final greeting = _greeting();
    final hasHistory = library.recent.isNotEmpty || library.liked.isNotEmpty || library.playlists.isNotEmpty;
    final personalSource = <Track>[
      ...library.liked.take(8),
      ...library.recent.take(8),
      ...?heroMix?.tracks.take(12),
    ];
    final personalEntries = _entriesFor(personalSource);
    final recentEntries = _entriesFor(library.recent, limit: 12);

    final children = <Widget>[
      const SizedBox(height: 12),
      Padding(
        padding: EdgeInsets.symmetric(horizontal: desktop ? 22 : 14),
        child: _HeroWave(
          mix: heroMix,
          greeting: greeting,
          hasHistory: library.recent.isNotEmpty || library.liked.isNotEmpty || library.playlists.isNotEmpty,
          animate: animate,
          desktop: desktop,
          onRefresh: _loading ? null : _load,
          onPlay: heroMix == null ? null : () => _playMix(heroMix),
          onShuffle: heroMix == null ? null : () => _playMix(heroMix, shuffle: true),
        ),
      ),
      if (dailyMixes.isNotEmpty)
        _MixShelf(
          mixes: dailyMixes,
          desktop: desktop,
          animate: animate,
          onPlay: _playMix,
        ),
      if (personalEntries.isNotEmpty)
        MediaCarousel(
          section: HomeSection(
            title: 'Senin için seçilenler',
            subtitle: hasHistory ? 'Dinlediğin şarkılara göre' : 'Keşfetmen için seçtiklerimiz',
            items: personalEntries,
          ),
          cardWidth: desktop ? 166 : 154,
        ),
      if (recentEntries.isNotEmpty)
        MediaCarousel(
          section: HomeSection(
            title: 'Son dinlediklerin',
            subtitle: 'Kaldığın yerden devam et',
            items: recentEntries,
          ),
          cardWidth: desktop ? 166 : 154,
        ),
      for (final section in sections)
        MediaCarousel(
          section: section,
          cardWidth: desktop ? 164 : 154,
        ),
      const SizedBox(height: 12),
    ];

    return RefreshIndicator(
      onRefresh: _load,
      child: SafeArea(
        top: !desktop,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1320),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.only(bottom: desktop ? 24 : 28),
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroWave extends StatelessWidget {
  const _HeroWave({
    required this.mix,
    required this.greeting,
    required this.hasHistory,
    required this.animate,
    required this.desktop,
    required this.onRefresh,
    required this.onPlay,
    required this.onShuffle,
  });

  final HomeMix? mix;
  final String greeting;
  final bool hasHistory;
  final bool animate;
  final bool desktop;
  final VoidCallback? onRefresh;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;

  @override
  Widget build(BuildContext context) {
    final titleSize = desktop ? 52.0 : 38.0;
    const mint = kLinerMint;
    final heroHeight = desktop ? 286.0 : 244.0;
    final subtitle = mix?.subtitle ?? (hasHistory ? 'Dinlediklerine göre mix hazırlanıyor…' : 'Sana özel mix için biraz müzik dinle');
    return Container(
      height: heroHeight,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(desktop ? 22 : 18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          MixArt(style: 0, paletteIndex: 0, animate: animate, seed: 11),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [Color(0xF20A120F), Color(0xB80A120F), Color(0x1F0A120F)],
                stops: [0.0, 0.48, 1.0],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(desktop ? 32 : 22, 20, desktop ? 32 : 22, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  greeting.toUpperCase(),
                  style: const TextStyle(
                    color: mint,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'My',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: titleSize,
                    fontWeight: FontWeight.w800,
                    height: 0.92,
                    letterSpacing: -1.8,
                  ),
                ),
                Text(
                  'Wave',
                  style: TextStyle(
                    color: mint,
                    fontSize: titleSize,
                    fontWeight: FontWeight.w900,
                    height: 0.95,
                    letterSpacing: -2.0,
                  ),
                ),
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: desktop ? 430 : 240),
                  child: Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.74),
                      fontSize: desktop ? 13.5 : 12.5,
                      height: 1.35,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    _HeroPlayButton(onTap: onPlay),
                    const SizedBox(width: 10),
                    _HeroShuffleButton(onTap: onShuffle),
                    if (mix != null) ...[
                      const SizedBox(width: 14),
                      Flexible(
                        child: Text(
                          '${mix!.tracks.length} şarkı',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.58), fontSize: 12),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: IconButton(
              tooltip: 'Yenile',
              onPressed: onRefresh,
              icon: Icon(Icons.refresh_rounded, color: Colors.white.withValues(alpha: 0.72), size: 20),
              style: IconButton.styleFrom(
                backgroundColor: Colors.black.withValues(alpha: 0.24),
                foregroundColor: Colors.white,
                minimumSize: const Size(34, 34),
                padding: const EdgeInsets.all(6),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroPlayButton extends StatelessWidget {
  const _HeroPlayButton({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: kLinerMint,
      borderRadius: BorderRadius.circular(11),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 42,
          width: 116,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: const [
              Icon(Icons.play_arrow_rounded, color: kLinerMintInk, size: 24),
              SizedBox(width: 4),
              Text(
                'Çal',
                style: TextStyle(color: kLinerMintInk, fontSize: 14, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroShuffleButton extends StatelessWidget {
  const _HeroShuffleButton({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Karıştır',
      child: Material(
        color: Colors.white.withValues(alpha: 0.10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(11),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 42,
            width: 48,
            child: Icon(Icons.shuffle_rounded, color: Colors.white.withValues(alpha: 0.9), size: 21),
          ),
        ),
      ),
    );
  }
}

class _MixShelf extends StatelessWidget {
  const _MixShelf({
    required this.mixes,
    required this.desktop,
    required this.animate,
    required this.onPlay,
  });

  final List<HomeMix> mixes;
  final bool desktop;
  final bool animate;
  final void Function(HomeMix mix, {bool shuffle}) onPlay;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cardWidth = desktop ? 292.0 : 228.0;
    final coverHeight = desktop ? 164.0 : 128.0;
    return Padding(
      padding: EdgeInsets.only(top: desktop ? 26 : 20, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: desktop ? 24 : 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Günlük Mixler',
                        style: TextStyle(
                          fontSize: desktop ? 25 : 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Dinlediğin şarkılara göre her gün yenilenen mixler',
                        style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: coverHeight + 54,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: desktop ? 22 : 14),
              itemCount: mixes.length,
              separatorBuilder: (_, __) => SizedBox(width: desktop ? 16 : 12),
              itemBuilder: (context, index) => _MixCard(
                mix: mixes[index],
                index: index,
                width: cardWidth,
                coverHeight: coverHeight,
                animate: animate,
                onTap: () => onPlay(mixes[index]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MixCard extends StatefulWidget {
  const _MixCard({
    required this.mix,
    required this.index,
    required this.width,
    required this.coverHeight,
    required this.animate,
    required this.onTap,
  });

  final HomeMix mix;
  final int index;
  final double width;
  final double coverHeight;
  final bool animate;
  final VoidCallback onTap;

  @override
  State<_MixCard> createState() => _MixCardState();
}

class _MixCardState extends State<_MixCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final desktop = isAdwaitaDesktop;
    final label = widget.mix.title.toUpperCase();
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _hover ? 1.018 : 1.0,
          duration: const Duration(milliseconds: 170),
          curve: Curves.easeOutCubic,
          child: SizedBox(
            width: widget.width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Hero(
                  tag: 'mix-art-${widget.mix.id}',
                  child: Container(
                    height: widget.coverHeight,
                    width: widget.width,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: _hover ? 0.38 : 0.24),
                          blurRadius: _hover ? 22 : 14,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        MixArt(
                          style: widget.mix.artStyle,
                          paletteIndex: widget.mix.paletteIndex,
                          animate: widget.animate,
                          seed: widget.index * 7 + 3,
                        ),
                        Positioned(
                          left: 16,
                          right: 12,
                          bottom: 10,
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: desktop ? 30 : 24,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -1.2,
                              shadows: const [
                                Shadow(color: Color(0x99000000), blurRadius: 14, offset: Offset(0, 2)),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 10,
                          right: 10,
                          child: IgnorePointer(
                            child: AnimatedOpacity(
                              opacity: desktop ? (_hover ? 1 : 0) : 0.9,
                              duration: const Duration(milliseconds: 160),
                              child: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.38),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                                ),
                                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 22),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 9),
                Text(
                  widget.mix.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: _hover ? scheme.primary : scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  widget.mix.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
