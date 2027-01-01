import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/models.dart';
import '../core/music_api.dart';
import '../data/downloads_controller.dart';
import '../data/library_controller.dart';
import '../player/audio_handler.dart';
import 'track_actions.dart';
import 'theme.dart';
import 'widgets/cover_art.dart';
import 'widgets/desktop_player_bar.dart';
import 'widgets/media_carousel.dart';
import 'widgets/states.dart';
import 'widgets/track_tile.dart';

/// Album or (YouTube Music) playlist page with lazy continuation loading and
/// batch download.
class CollectionScreen extends StatefulWidget {
  const CollectionScreen({
    super.key,
    required this.browseId,
    this.params,
    this.title,
    this.isAlbum,
  });

  final String browseId;
  final String? params;
  final String? title;
  final bool? isAlbum;

  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  final ScrollController _scroll = ScrollController();

  CollectionResult? _result;
  List<Track> _tracks = [];
  String? _continuation;
  bool _loading = true;
  bool _loadingMore = false;
  bool _moreFailed = false;
  String? _error;
  bool _started = false;

  bool _downloadingAll = false;
  int _dlDone = 0;
  int _dlTotal = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    if (pos.maxScrollExtent - pos.pixels < 600) _loadMore();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await context.read<MusicApi>().getCollection(widget.browseId, params: widget.params);
      if (!mounted) return;
      setState(() {
        _result = res;
        _tracks = List.of(res.tracks);
        _continuation = res.continuation;
        _loading = false;
        _moreFailed = false;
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
        _error = 'İçerik yüklenemedi.';
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    final token = _continuation;
    if (token == null || token.isEmpty || _loadingMore || _loading || _moreFailed) return;
    setState(() {
      _loadingMore = true;
      _moreFailed = false;
    });
    try {
      final page = await context.read<MusicApi>().getCollectionMore(
            widget.browseId,
            token,
            params: widget.params,
            albumTitle: (_result?.isAlbum ?? widget.isAlbum ?? false) ? _result?.title : null,
            albumBrowseId: (_result?.isAlbum ?? widget.isAlbum ?? false) ? widget.browseId : null,
            artistHint: _result?.artists,
          );
      if (!mounted) return;
      final seen = _tracks.map((t) => t.videoId).toSet();
      final fresh = page.tracks.where((t) => seen.add(t.videoId)).toList();
      setState(() {
        _tracks.addAll(fresh);
        _continuation = page.continuation;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
        _moreFailed = true;
      });
    }
  }

  Future<void> _downloadAll() async {
    if (_tracks.isEmpty || _downloadingAll) return;
    final library = context.read<LibraryController>();
    final downloads = context.read<DownloadsController>();
    final messenger = ScaffoldMessenger.of(context);
    final missing = _tracks.where((t) => !library.isDownloaded(t.videoId)).length;
    if (missing == 0) {
      showAppSnack(messenger, 'Tüm şarkılar zaten indirilmiş.');
      return;
    }
    final ok = await showConfirmDialog(
      context,
      title: 'Tümünü indir',
      message: '$missing şarkı çevrimdışı için indirilecek. Devam edilsin mi?',
      confirmLabel: 'İndir',
    );
    if (!ok || !mounted) return;
    setState(() {
      _downloadingAll = true;
      _dlDone = 0;
      _dlTotal = missing;
    });
    final count = await downloads.downloadAll(_tracks, onProgress: (done, total) {
      if (!mounted) return;
      setState(() {
        _dlDone = done;
        _dlTotal = total;
      });
    });
    if (!mounted) return;
    setState(() => _downloadingAll = false);
    showAppSnack(messenger, '$count / $missing şarkı indirildi');
  }

  @override
  Widget build(BuildContext context) {
    final res = _result;
    final appBarTitle = res?.title.isNotEmpty == true ? res!.title : (widget.title ?? 'Çalma listesi');

    Widget body;
    if (_loading && res == null) {
      body = const LoadingView(label: 'Yükleniyor…');
    } else if (_error != null && res == null) {
      body = MessageView(
        icon: Icons.cloud_off_rounded,
        title: 'Yüklenemedi',
        message: _error,
        actionLabel: 'Tekrar dene',
        onAction: _load,
      );
    } else if (res == null) {
      body = const MessageView(icon: Icons.album_rounded, title: 'İçerik bulunamadı');
    } else {
      body = _buildContent(context, res);
    }

    return Scaffold(
      bottomNavigationBar: isAdwaitaDesktop ? const DesktopPlayerBar() : null,
      appBar: AppBar(
        title: Text(appBarTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
        actions: [
          if (_continuation != null && _tracks.isNotEmpty)
            IconButton(
              tooltip: 'Yenile',
              onPressed: _loading ? null : () async {
                await _load();
              },
              icon: const Icon(Icons.refresh_rounded),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: body,
    );
  }

  Widget _buildContent(BuildContext context, CollectionResult res) {
    final scheme = Theme.of(context).colorScheme;
    final handler = context.watch<AuraAudioHandler>();
    final currentId = handler.current?.videoId;
    final isWide = MediaQuery.sizeOf(context).width >= 760;

    final header = _CollectionHeader(
      title: res.title,
      subtitle: res.subtitle,
      secondSubtitle: res.secondSubtitle,
      thumbnail: res.thumbnail,
      isAlbum: res.isAlbum,
      tracksCount: _tracks.length,
      hasTracks: _tracks.isNotEmpty,
      isWide: isWide,
      downloadingAll: _downloadingAll,
      dlDone: _dlDone,
      dlTotal: _dlTotal,
      onPlay: _tracks.isEmpty ? null : () => playTrackList(context, _tracks, startIndex: 0),
      onShuffle: _tracks.isEmpty ? null : () => playTrackList(context, _tracks, shuffle: true),
      onDownloadAll: _tracks.isEmpty || _downloadingAll ? null : _downloadAll,
    );

    if (_tracks.isEmpty) {
      return Column(
        children: [
          header,
          const Expanded(
            child: MessageView(
              icon: Icons.music_off_rounded,
              title: 'Bu listede çalınabilir şarkı yok',
              message: 'Liste boş olabilir ya da yalnızca video içeriyor olabilir.',
              compact: true,
            ),
          ),
        ],
      );
    }

    final footerIndex = _tracks.length + 1;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1120),
        child: ListView.builder(
          controller: _scroll,
          padding: const EdgeInsets.only(bottom: 32),
          itemCount: _tracks.length + 2,
          itemBuilder: (context, index) {
            if (index == 0) return header;
            if (index == footerIndex) return _buildFooter(context, scheme);
            final i = index - 1;
            final track = _tracks[i];
            final current = track.videoId == currentId;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: TrackRow(
                track: track,
                index: i,
                showAlbum: !res.isAlbum,
                isCurrent: current,
                isPlaying: current && handler.isPlaying,
                onTap: () => playTrackList(context, _tracks, startIndex: i),
                onMore: () => showTrackMenu(context, track),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildFooter(BuildContext context, ColorScheme scheme) {
    if (_continuation == null) {
      if (_tracks.length > 8) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
          child: Center(
            child: Text('Listenin sonu • ${_tracks.length} şarkı', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant.withValues(alpha: 0.8))),
          ),
        );
      }
      return const SizedBox(height: 8);
    }
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 22),
        child: Center(child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.5))),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Center(
        child: OutlinedButton.icon(
          onPressed: () {
            if (_moreFailed) {
              setState(() => _moreFailed = false);
            }
            _loadMore();
          },
          icon: Icon(_moreFailed ? Icons.refresh_rounded : Icons.expand_more_rounded, size: 20),
          label: Text(_moreFailed ? 'Yüklenemedi — tekrar dene' : 'Daha fazla yükle'),
        ),
      ),
    );
  }
}

class _CollectionHeader extends StatelessWidget {
  const _CollectionHeader({
    required this.title,
    required this.subtitle,
    required this.secondSubtitle,
    required this.thumbnail,
    required this.isAlbum,
    required this.tracksCount,
    required this.hasTracks,
    required this.isWide,
    required this.downloadingAll,
    required this.dlDone,
    required this.dlTotal,
    this.onPlay,
    this.onShuffle,
    this.onDownloadAll,
  });

  final String title;
  final String subtitle;
  final String secondSubtitle;
  final String thumbnail;
  final bool isAlbum;
  final int tracksCount;
  final bool hasTracks;
  final bool isWide;
  final bool downloadingAll;
  final int dlDone;
  final int dlTotal;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;
  final VoidCallback? onDownloadAll;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final coverSize = isWide ? 196.0 : 148.0;
    final cover = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(isAlbum ? 20 : 16),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 26, offset: const Offset(0, 10))],
      ),
      child: CoverArt(
        url: thumbnail,
        size: coverSize,
        radius: isAlbum ? 20 : 16,
        fallbackIcon: isAlbum ? Icons.album_rounded : Icons.queue_music_rounded,
      ),
    );

    final info = Column(
      crossAxisAlignment: isWide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            isAlbum ? 'Albüm' : 'Çalma listesi',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: scheme.primary, letterSpacing: 0.3),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          title,
          textAlign: isWide ? TextAlign.start : TextAlign.center,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: isWide ? 28 : 22, fontWeight: FontWeight.w800, letterSpacing: -0.4, height: 1.18, color: scheme.onSurface),
        ),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            subtitle,
            textAlign: isWide ? TextAlign.start : TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: scheme.onSurface.withValues(alpha: 0.86)),
          ),
        ],
        if (secondSubtitle.isNotEmpty || tracksCount > 0) ...[
          const SizedBox(height: 4),
          Text(
            [
              if (tracksCount > 0) '$tracksCount şarkı',
              if (secondSubtitle.isNotEmpty) secondSubtitle,
            ].join(' • '),
            textAlign: isWide ? TextAlign.start : TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: isWide ? WrapAlignment.start : WrapAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: onPlay,
              icon: const Icon(Icons.play_arrow_rounded, size: 22),
              label: const Text('Çal'),
            ),
            OutlinedButton.icon(
              onPressed: onShuffle,
              icon: const Icon(Icons.shuffle_rounded, size: 18),
              label: const Text('Karıştır'),
            ),
            OutlinedButton.icon(
              onPressed: onDownloadAll,
              icon: const Icon(Icons.download_rounded, size: 18),
              label: Text(hasTracks ? 'Tümünü indir' : 'İndir'),
            ),
          ],
        ),
        if (downloadingAll && dlTotal > 0) ...[
          const SizedBox(height: 14),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(value: dlDone / dlTotal, minHeight: 5, borderRadius: BorderRadius.circular(3)),
                const SizedBox(height: 6),
                Text('İndiriliyor: $dlDone / $dlTotal', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ],
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(isWide ? 28 : 20, 12, isWide ? 28 : 20, 18),
      child: isWide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [cover, const SizedBox(width: 26), Expanded(child: info)],
            )
          : Column(
              children: [
                const SizedBox(height: 4),
                cover,
                const SizedBox(height: 16),
                info,
              ],
            ),
    );
  }
}
