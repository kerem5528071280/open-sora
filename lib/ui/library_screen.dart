import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../data/downloads_controller.dart';
import '../data/library_controller.dart';
import '../player/audio_handler.dart';
import 'playlist_export_dialog.dart';
import 'playlist_import_dialog.dart';
import 'theme.dart';
import 'track_actions.dart';

import 'widgets/desktop_player_bar.dart';
import 'widgets/playlist_cover.dart';
import 'widgets/states.dart';
import 'widgets/track_tile.dart';

/// Library tab: liked songs, downloads, history and local playlists.
class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  Future<void> _createPlaylist(BuildContext context) async {
    final library = context.read<LibraryController>();
    final name = await showPlaylistNameDialog(context, title: 'Yeni çalma listesi');
    if (name == null) return;
    final playlist = library.createPlaylist(name);
    if (!context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => LocalPlaylistScreen(playlistId: playlist.id),
    ));
  }

  Future<void> _importPlaylist(BuildContext context) async {
    final outcome = await showPlaylistImportDialog(context);
    if (outcome == null || !context.mounted) return;
    if (outcome.unmatched.isNotEmpty || outcome.note != null) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('İçe aktarma tamamlandı'),
          content: SizedBox(
            width: 430,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (outcome.note != null) ...[
                  Text(outcome.note!, style: const TextStyle(fontSize: 13, height: 1.35)),
                  if (outcome.unmatched.isNotEmpty) const SizedBox(height: 10),
                ],
                if (outcome.unmatched.isNotEmpty) ...[
                  Text('${outcome.matchedTracks} / ${outcome.totalTracks} şarkı eşleştirildi. Eşleşmeyen ${outcome.unmatched.length} şarkı atlandı:'),
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 230),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final u in outcome.unmatched.take(40))
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Text('• $u', style: const TextStyle(fontSize: 13, height: 1.3)),
                            ),
                          if (outcome.unmatched.length > 40)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text('… ve ${outcome.unmatched.length - 40} şarkı daha', style: const TextStyle(fontSize: 12.5)),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            FilledButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Tamam')),
          ],
        ),
      );
      if (!context.mounted) return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    messenger.showSnackBar(SnackBar(
      content: Text(outcome.unmatched.isEmpty
          ? '"${outcome.playlist.name}" içe aktarıldı • ${outcome.matchedTracks} şarkı'
          : '"${outcome.playlist.name}" içe aktarıldı • ${outcome.matchedTracks}/${outcome.totalTracks} şarkı'),
    ));
    await navigator.push(MaterialPageRoute<void>(builder: (_) => LocalPlaylistScreen(playlistId: outcome.playlist.id)));
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final scheme = Theme.of(context).colorScheme;
    final playlists = library.playlists;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.library_music_rounded, size: isAdwaitaDesktop ? 20 : 24),
            const SizedBox(width: 8),
            Text(
              'Kitaplığın',
              style: TextStyle(
                fontWeight: isAdwaitaDesktop ? FontWeight.w700 : FontWeight.w800,
                fontSize: isAdwaitaDesktop ? 15.5 : 21,
                letterSpacing: isAdwaitaDesktop ? 0 : -0.3,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Spotify / YouTube Music / Liner listesi içe aktar',
            onPressed: () => _importPlaylist(context),
            icon: const Icon(Icons.playlist_add_rounded),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 32),
            children: [
              _LibraryTile(
                gradient: isAdwaitaDesktop
                    ? kAdwaitaBrandGradient
                    : const LinearGradient(colors: [Color(0xFF7C6BFF), Color(0xFFE86BB5)]),
                icon: Icons.favorite_rounded,
                title: 'Beğenilen Şarkılar',
                subtitle: '${library.liked.length} şarkı',
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LikedTracksScreen())),
              ),
              _LibraryTile(
                gradient: const LinearGradient(colors: [Color(0xFF16A085), Color(0xFF3EE0C4)]),
                icon: Icons.download_done_rounded,
                title: 'İndirilenler',
                subtitle: '${library.downloads.length} şarkı • ${formatBytes(library.totalDownloadBytes)}',
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DownloadsScreen())),
              ),
              _LibraryTile(
                gradient: const LinearGradient(colors: [Color(0xFFF08A3C), Color(0xFFFFC26B)]),
                icon: Icons.history_rounded,
                title: 'Son çalınanlar',
                subtitle: '${library.recent.length} şarkı',
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RecentTracksScreen())),
              ),
              SectionHeader(
                title: 'Çalma listelerim',
                subtitle: playlists.isEmpty ? 'Henüz liste yok' : '${playlists.length} liste',
                trailing: TextButton.icon(
                  onPressed: () => _createPlaylist(context),
                  icon: const Icon(Icons.add_rounded, size: 20),
                  label: const Text('Yeni liste'),
                ),
              ),
              if (playlists.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
                  child: Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(Icons.queue_music_rounded, color: scheme.primary),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Kendi listeni oluştur', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: scheme.onSurface)),
                              const SizedBox(height: 3),
                              Text(
                                'Şarkılarda ⋮ menüsünden "Çalma listesine ekle" ile liste oluştur veya buradan yeni bir liste başlat.',
                                style: TextStyle(fontSize: 12.5, height: 1.35, color: scheme.onSurfaceVariant),
                              ),
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: OutlinedButton.icon(
                                  onPressed: () => _importPlaylist(context),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    visualDensity: VisualDensity.compact,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                  ),
                                  icon: const Icon(Icons.playlist_add_rounded, size: 18),
                                  label: const Text('Spotify / YouTube Music / Liner içe aktar'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                for (final p in playlists)
                  _LibraryTile(
                    gradient: LinearGradient(colors: [
                      HSLColor.fromAHSL(1, (p.name.hashCode.abs() % 360).toDouble(), 0.5, 0.45).toColor(),
                      HSLColor.fromAHSL(1, ((p.name.hashCode.abs() % 360) + 40) % 360, 0.5, 0.35).toColor(),
                    ]),
                    icon: Icons.queue_music_rounded,
                    cover: PlaylistCover(name: p.name, tracks: p.tracks, size: 52, radius: 10),
                    title: p.name,
                    subtitle: '${p.tracks.length} şarkı',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LocalPlaylistScreen(playlistId: p.id))),
                    onMore: () => _playlistMenu(context, p),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _playlistMenu(BuildContext context, LocalPlaylist p) async {
    final library = context.read<LibraryController>();
    final messenger = ScaffoldMessenger.of(context);
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SheetHandle(),
            MenuTile(
              icon: Icons.ios_share_rounded,
              title: 'Dışa aktar (Spotify / YouTube Music)',
              onTap: () => Navigator.of(sheetContext).pop('export'),
            ),
            MenuTile(
              icon: Icons.edit_rounded,
              title: 'Adını değiştir',
              onTap: () => Navigator.of(sheetContext).pop('rename'),
            ),
            MenuTile(
              icon: Icons.delete_outline_rounded,
              title: 'Listeyi sil',
              onTap: () => Navigator.of(sheetContext).pop('delete'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (action == 'export') {
      await showPlaylistExportDialog(context, p);
    } else if (action == 'rename') {
      final name = await showPlaylistNameDialog(context, title: 'Adını değiştir', initialName: p.name, confirmLabel: 'Kaydet');
      if (name != null) library.renamePlaylist(p.id, name);
    } else if (action == 'delete') {
      final ok = await showConfirmDialog(
        context,
        title: 'Listeyi sil',
        message: '"${p.name}" listesi silinecek. Şarkıların kendisi silinmez.',
      );
      if (ok) {
        library.deletePlaylist(p.id);
        showAppSnack(messenger, 'Liste silindi');
      }
    }
  }
}

class _LibraryTile extends StatelessWidget {
  const _LibraryTile({
    required this.gradient,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.onMore,
    this.cover,
  });

  final LinearGradient gradient;
  final IconData icon;
  final Widget? cover;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final desktop = isAdwaitaDesktop;
    final radius = desktop ? 12.0 : 16.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: desktop ? BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.75)) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(radius),
          hoverColor: scheme.primary.withValues(alpha: 0.06),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
            child: Row(
              children: [
                if (cover != null)
                  SizedBox(width: 52, height: 52, child: cover)
                else
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(gradient: gradient, borderRadius: BorderRadius.circular(desktop ? 10 : 12)),
                    child: Icon(icon, color: Colors.white, size: 26),
                  ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: scheme.onSurface)),
                      const SizedBox(height: 2),
                      Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                if (onMore != null)
                  IconButton(
                    tooltip: 'Diğer seçenekler',
                    onPressed: onMore,
                    icon: Icon(Icons.more_vert_rounded, color: scheme.onSurfaceVariant, size: 22),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant.withValues(alpha: 0.7)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared body for simple track collections (liked, downloads, recent).
class _SimpleTracksScreen extends StatelessWidget {
  const _SimpleTracksScreen({
    required this.title,
    required this.emptyTitle,
    required this.emptyMessage,
    required this.tracks,
    this.emptyIcon = Icons.music_note_rounded,
    this.headerNote,
    this.actions = const [],
  });

  final String title;
  final String emptyTitle;
  final String emptyMessage;
  final List<Track> tracks;
  final IconData emptyIcon;
  final String? headerNote;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final handler = context.watch<AuraAudioHandler>();
    final scheme = Theme.of(context).colorScheme;
    final currentId = handler.current?.videoId;

    return Scaffold(
      appBar: AppBar(
        title: Text(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: isAdwaitaDesktop ? 15.5 : 17)),
        actions: [...actions, const SizedBox(width: 4)],
      ),
      bottomNavigationBar: isAdwaitaDesktop ? const DesktopPlayerBar() : null,
      body: tracks.isEmpty
          ? MessageView(icon: emptyIcon, title: emptyTitle, message: emptyMessage)
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 940),
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 28),
                  itemCount: tracks.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                headerNote ?? '${tracks.length} şarkı',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: scheme.onSurfaceVariant),
                              ),
                            ),
                            FilledButton.icon(
                              onPressed: () => handler.playTracks(tracks, startIndex: 0),
                              icon: const Icon(Icons.play_arrow_rounded, size: 20),
                              label: const Text('Tümünü çal'),
                              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8)),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: () => handler.playTracks(tracks, shuffle: true),
                              icon: const Icon(Icons.shuffle_rounded, size: 17),
                              label: const Text('Karıştır'),
                              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8)),
                            ),
                          ],
                        ),
                      );
                    }
                    final i = index - 1;
                    final track = tracks[i];
                    final current = track.videoId == currentId;
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: TrackRow(
                        track: track,
                        isCurrent: current,
                        isPlaying: current && handler.isPlaying,
                        onTap: () => handler.playTracks(tracks, startIndex: i),
                        onMore: () => showTrackMenu(context, track),
                      ),
                    );
                  },
                ),
              ),
            ),
    );
  }
}

class LikedTracksScreen extends StatelessWidget {
  const LikedTracksScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    return _SimpleTracksScreen(
      title: 'Beğenilen Şarkılar',
      emptyIcon: Icons.favorite_border_rounded,
      emptyTitle: 'Henüz beğenilen şarkı yok',
      emptyMessage: 'Şarkıların yanındaki kalbe dokunarak beğendiklerini burada topla.',
      tracks: library.liked,
    );
  }
}

class RecentTracksScreen extends StatelessWidget {
  const RecentTracksScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final messenger = ScaffoldMessenger.of(context);
    return _SimpleTracksScreen(
      title: 'Son çalınanlar',
      emptyIcon: Icons.history_rounded,
      emptyTitle: 'Henüz bir şey çalınmadı',
      emptyMessage: 'Çaldığın şarkılar en yeniden eskiye burada listelenir.',
      tracks: library.recent,
      actions: [
        if (library.recent.isNotEmpty)
          IconButton(
            tooltip: 'Geçmişi temizle',
            onPressed: () async {
              final ok = await showConfirmDialog(
                context,
                title: 'Geçmişi temizle',
                message: 'Son çalınanlar listesi temizlensin mi?',
                confirmLabel: 'Temizle',
              );
              if (ok) {
                library.clearRecent();
                showAppSnack(messenger, 'Geçmiş temizlendi');
              }
            },
            icon: const Icon(Icons.delete_sweep_rounded),
          ),
      ],
    );
  }
}

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final downloads = context.read<DownloadsController>();
    final messenger = ScaffoldMessenger.of(context);
    final entries = library.downloadList;
    final tracks = entries.map((e) => e.track).toList();

    return _SimpleTracksScreen(
      title: 'İndirilenler',
      emptyIcon: Icons.download_outlined,
      emptyTitle: 'Henüz indirilen şarkı yok',
      emptyMessage: 'Şarkı menüsünden "Çevrimdışı için indir" seçeneğiyle internet olmadan dinlemek üzere indirebilirsin.',
      tracks: tracks,
      headerNote: '${entries.length} şarkı • ${formatBytes(library.totalDownloadBytes)}',
      actions: [
        if (entries.isNotEmpty)
          IconButton(
            tooltip: 'Tüm indirmeleri sil',
            onPressed: () async {
              final ok = await showConfirmDialog(
                context,
                title: 'İndirmeleri sil',
                message: '${entries.length} indirilen şarkı cihazdan silinecek. Emin misin?',
                confirmLabel: 'Tümünü sil',
              );
              if (ok) {
                await downloads.deleteAll();
                showAppSnack(messenger, 'Tüm indirmeler silindi');
              }
            },
            icon: const Icon(Icons.delete_sweep_rounded),
          ),
      ],
    );
  }
}

/// Local (user-created) playlist page with rename/delete and track removal.
class LocalPlaylistScreen extends StatefulWidget {
  const LocalPlaylistScreen({super.key, required this.playlistId});

  final String playlistId;

  @override
  State<LocalPlaylistScreen> createState() => _LocalPlaylistScreenState();
}

class _LocalPlaylistScreenState extends State<LocalPlaylistScreen> {
  bool _downloadingAll = false;
  int _dlDone = 0;
  int _dlTotal = 0;

  Future<void> _downloadAll(LocalPlaylist playlist) async {
    if (playlist.tracks.isEmpty || _downloadingAll) return;
    final library = context.read<LibraryController>();
    final downloads = context.read<DownloadsController>();
    final messenger = ScaffoldMessenger.of(context);
    final missing = playlist.tracks
        .map((t) => t.videoId)
        .where((id) => !library.isDownloaded(id))
        .toSet()
        .length;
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
    final count = await downloads.downloadAll(playlist.tracks, onProgress: (done, total) {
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
    final library = context.watch<LibraryController>();
    final handler = context.watch<AuraAudioHandler>();
    final messenger = ScaffoldMessenger.of(context);
    final scheme = Theme.of(context).colorScheme;
    final playlist = library.playlistById(widget.playlistId);

    if (playlist == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Çalma listesi')),
        body: const MessageView(
          icon: Icons.playlist_remove_rounded,
          title: 'Liste bulunamadı',
          message: 'Bu çalma listesi silinmiş olabilir.',
        ),
      );
    }

    final tracks = playlist.tracks;
    final currentId = handler.current?.videoId;
    final missingDownloads = tracks
        .map((t) => t.videoId)
        .where((id) => !library.isDownloaded(id))
        .toSet()
        .length;
    final allDownloaded = tracks.isNotEmpty && missingDownloads == 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          playlist.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: isAdwaitaDesktop ? 15.5 : 17),
        ),
        actions: [
          IconButton(
            tooltip: 'Spotify / YouTube Music\'e aktar',
            onPressed: tracks.isEmpty ? null : () => showPlaylistExportDialog(context, playlist),
            icon: const Icon(Icons.ios_share_rounded),
          ),
          IconButton(
            tooltip: 'Adını değiştir',
            onPressed: () async {
              final name = await showPlaylistNameDialog(context, title: 'Adını değiştir', initialName: playlist.name, confirmLabel: 'Kaydet');
              if (name != null) library.renamePlaylist(playlist.id, name);
            },
            icon: const Icon(Icons.edit_rounded),
          ),
          IconButton(
            tooltip: 'Listeyi sil',
            onPressed: () async {
              final navigator = Navigator.of(context);
              final ok = await showConfirmDialog(
                context,
                title: 'Listeyi sil',
                message: '"${playlist.name}" listesi silinecek. Şarkıların kendisi silinmez.',
              );
              if (ok) {
                library.deletePlaylist(playlist.id);
                navigator.pop();
                showAppSnack(messenger, 'Liste silindi');
              }
            },
            icon: const Icon(Icons.delete_outline_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      bottomNavigationBar: isAdwaitaDesktop ? const DesktopPlayerBar() : null,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 940),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                child: Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(isAdwaitaDesktop ? 16 : 20),
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 24, offset: const Offset(0, 10))],
                      ),
                      child: PlaylistCover(
                        name: playlist.name,
                        tracks: tracks,
                        size: 112,
                        radius: isAdwaitaDesktop ? 16 : 20,
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Yerel çalma listesi', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: scheme.primary, letterSpacing: 0.3)),
                          const SizedBox(height: 4),
                          Text(
                            playlist.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: scheme.onSurface),
                          ),
                          const SizedBox(height: 4),
                          Text('${tracks.length} şarkı', style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                onPressed: tracks.isEmpty ? null : () => handler.playTracks(tracks, startIndex: 0),
                                icon: const Icon(Icons.play_arrow_rounded, size: 20),
                                label: const Text('Çal'),
                                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
                              ),
                              OutlinedButton.icon(
                                onPressed: tracks.isEmpty ? null : () => handler.playTracks(tracks, shuffle: true),
                                icon: const Icon(Icons.shuffle_rounded, size: 17),
                                label: const Text('Karıştır'),
                                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
                              ),
                              OutlinedButton.icon(
                                onPressed: tracks.isEmpty || _downloadingAll || allDownloaded
                                    ? null
                                    : () => _downloadAll(playlist),
                                icon: Icon(
                                  allDownloaded ? Icons.download_done_rounded : Icons.download_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  _downloadingAll
                                      ? 'İndiriliyor…'
                                      : allDownloaded
                                          ? 'Tümü indirildi'
                                          : 'Tümünü indir',
                                ),
                                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
                              ),
                            ],
                          ),
                          if (_downloadingAll && _dlTotal > 0) ...[
                            const SizedBox(height: 12),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 320),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  LinearProgressIndicator(
                                    value: _dlDone / _dlTotal,
                                    minHeight: 5,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'İndiriliyor: $_dlDone / $_dlTotal',
                                    style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (tracks.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
                  child: Text(
                    'Bu liste boş. Şarkılarda ⋮ menüsünden "Çalma listesine ekle" diyerek şarkı ekleyebilirsin.',
                    style: TextStyle(fontSize: 13.5, height: 1.4, color: scheme.onSurfaceVariant),
                  ),
                )
              else
                for (var i = 0; i < tracks.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: TrackRow(
                      track: tracks[i],
                      index: i,
                      isCurrent: tracks[i].videoId == currentId,
                      isPlaying: tracks[i].videoId == currentId && handler.isPlaying,
                      onTap: () => handler.playTracks(List.of(tracks), startIndex: i),
                      onMore: () => showTrackMenu(context, tracks[i], inPlaylistId: playlist.id),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
