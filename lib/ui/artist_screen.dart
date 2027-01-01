import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/models.dart';
import '../core/music_api.dart';
import '../player/audio_handler.dart';
import 'track_actions.dart';
import 'theme.dart';
import 'widgets/cover_art.dart';
import 'widgets/desktop_player_bar.dart';
import 'widgets/media_carousel.dart';
import 'widgets/states.dart';
import 'widgets/track_tile.dart';

/// Artist page: photo, radio/shuffle actions, top songs and related carousels.
class ArtistScreen extends StatefulWidget {
  const ArtistScreen({super.key, required this.browseId, this.name});

  final String browseId;
  final String? name;

  @override
  State<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends State<ArtistScreen> {
  ArtistResult? _artist;
  bool _loading = true;
  bool _radioLoading = false;
  String? _error;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await context.read<MusicApi>().getArtist(widget.browseId);
      if (!mounted) return;
      setState(() {
        _artist = res;
        _loading = false;
      });
    } on MusicApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Sanatçı yüklenemedi.';
        _loading = false;
      });
    }
  }

  Future<void> _playRadio() async {
    final artist = _artist;
    if (artist == null || _radioLoading) return;
    final handler = context.read<AuraAudioHandler>();
    final api = context.read<MusicApi>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _radioLoading = true);
    try {
      final radio = await api.getNext(
        videoId: artist.radioVideoId,
        playlistId: artist.radioPlaylistId,
        params: artist.radioParams,
      );
      if (!mounted) return;
      if (radio.tracks.isEmpty) {
        showAppSnack(messenger, 'Radyo istasyonu boş döndü.');
        return;
      }
      // Drop the first item when it only repeats the seed song.
      final tracks = radio.tracks.length > 1 && radio.tracks.first.videoId == artist.radioVideoId
          ? radio.tracks.sublist(1)
          : radio.tracks;
      await handler.playTracks(tracks);
    } catch (e) {
      if (!mounted) return;
      showAppSnack(messenger, e is MusicApiException ? e.message : 'Radyo başlatılamadı.');
    } finally {
      if (mounted) setState(() => _radioLoading = false);
    }
  }

  void _playTopSongs(int index) {
    final artist = _artist;
    if (artist == null || artist.topSongs.isEmpty) return;
    context.read<AuraAudioHandler>().playTracks(artist.topSongs, startIndex: index.clamp(0, artist.topSongs.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final artist = _artist;
    final scheme = Theme.of(context).colorScheme;
    final handler = context.watch<AuraAudioHandler>();

    Widget body;
    if (_loading && artist == null) {
      body = const LoadingView(label: 'Sanatçı yükleniyor…');
    } else if (_error != null && artist == null) {
      body = MessageView(
        icon: Icons.cloud_off_rounded,
        title: 'Sanatçı yüklenemedi',
        message: _error,
        actionLabel: 'Tekrar dene',
        onAction: _load,
      );
    } else if (artist == null) {
      body = const MessageView(icon: Icons.person_off_rounded, title: 'Sanatçı bulunamadı');
    } else {
      final currentId = handler.current?.videoId;
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ArtistHeader(
                      artist: artist,
                      radioEnabled: !_radioLoading && artist.radioPlaylistId != null && artist.radioPlaylistId!.isNotEmpty,
                      radioLoading: _radioLoading,
                      onRadio: _playRadio,
                      onShuffle: artist.topSongs.isEmpty ? null : () => context.read<AuraAudioHandler>().playTracks(artist.topSongs, shuffle: true),
                    ),
                    if (artist.topSongs.isNotEmpty) ...[
                      SectionHeader(
                        title: 'Popüler şarkılar',
                        subtitle: '${artist.topSongs.length} şarkı',
                      ),
                      for (var i = 0; i < artist.topSongs.length; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: TrackRow(
                            track: artist.topSongs[i],
                            index: i,
                            showAlbum: false,
                            isCurrent: artist.topSongs[i].videoId == currentId,
                            isPlaying: artist.topSongs[i].videoId == currentId && handler.isPlaying,
                            onTap: () => _playTopSongs(i),
                            onMore: () => showTrackMenu(context, artist.topSongs[i]),
                          ),
                        ),
                    ],
                    for (final section in artist.sections) MediaCarousel(section: section, cardWidth: 152),
                    if (artist.about.isNotEmpty) ...[
                      const SectionHeader(title: 'Hakkında'),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                        child: Text(
                          artist.about,
                          style: TextStyle(fontSize: 13.5, height: 1.45, color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      bottomNavigationBar: isAdwaitaDesktop ? const DesktopPlayerBar() : null,
      appBar: AppBar(
        title: Text(
          artist?.name ?? widget.name ?? 'Sanatçı',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
        ),
      ),
      body: body,
    );
  }
}

class _ArtistHeader extends StatelessWidget {
  const _ArtistHeader({
    required this.artist,
    required this.radioEnabled,
    required this.radioLoading,
    required this.onRadio,
    required this.onShuffle,
  });

  final ArtistResult artist;
  final bool radioEnabled;
  final bool radioLoading;
  final VoidCallback onRadio;
  final VoidCallback? onShuffle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final monthly = artist.monthlyListeners;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
      child: Column(
        children: [
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: scheme.primary.withValues(alpha: 0.28), blurRadius: 40, offset: const Offset(0, 12))],
            ),
            child: CoverArt(
              url: artist.thumbnail,
              size: 148,
              radius: 74,
              circle: true,
              fallbackIcon: Icons.person_rounded,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            artist.name,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: scheme.onSurface),
          ),
          if (monthly.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.headphones_rounded, size: 14, color: scheme.primary),
                  const SizedBox(width: 6),
                  Text(
                    '$monthly aylık dinleyici',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scheme.primary),
                  ),
                ],
              ),
            ),
          ],
          if (artist.description.isNotEmpty && artist.description != artist.about) ...[
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Text(
                artist.description,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, height: 1.4, color: scheme.onSurfaceVariant),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: radioEnabled ? onRadio : null,
                icon: radioLoading
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2))
                    : const Icon(Icons.radio_rounded, size: 19),
                label: Text(radioLoading ? 'Hazırlanıyor…' : 'Radyo çal'),
              ),
              OutlinedButton.icon(
                onPressed: onShuffle,
                icon: const Icon(Icons.shuffle_rounded, size: 18),
                label: const Text('Popülerleri karıştır'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
