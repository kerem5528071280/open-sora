import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/models.dart';
import '../data/downloads_controller.dart';
import '../data/library_controller.dart';
import '../player/audio_handler.dart';
import 'artist_screen.dart';
import 'collection_screen.dart';
import 'widgets/cover_art.dart';
import 'widgets/states.dart';

void showAppSnack(ScaffoldMessengerState messenger, String text) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
}

/// Bottom sheet with all actions for a track.
Future<void> showTrackMenu(BuildContext context, Track track, {String? inPlaylistId}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (_) => _TrackMenuSheet(track: track, inPlaylistId: inPlaylistId),
  );
}

class _TrackMenuSheet extends StatelessWidget {
  const _TrackMenuSheet({required this.track, this.inPlaylistId});

  final Track track;
  final String? inPlaylistId;

  @override
  Widget build(BuildContext context) {
    final handler = context.read<AuraAudioHandler>();
    final library = context.watch<LibraryController>();
    final downloads = context.watch<DownloadsController>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final rootContext = Navigator.of(context, rootNavigator: true).context;

    final liked = library.isLiked(track.videoId);
    final downloaded = library.isDownloaded(track.videoId);
    final downloading = downloads.isDownloading(track.videoId);
    final progress = downloads.progressOf(track.videoId);
    final primaryArtist = track.primaryArtist;
    final scheme = Theme.of(context).colorScheme;

    void close() => navigator.pop();

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SheetHandle(),
            ListTile(
              contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              leading: CoverArt(url: track.thumbnail, size: 52, radius: 10),
              title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              subtitle: Text(track.artistLine, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            if (downloading)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Row(
                  children: [
                    Expanded(child: LinearProgressIndicator(value: progress, minHeight: 3, borderRadius: BorderRadius.circular(2))),
                    const SizedBox(width: 10),
                    Text('${((progress ?? 0) * 100).round()}%', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
            const Divider(),
            MenuTile(
              icon: Icons.play_arrow_rounded,
              title: 'Şimdi çal',
              onTap: () {
                close();
                handler.playTracks([track]);
              },
            ),
            MenuTile(
              icon: Icons.queue_play_next_rounded,
              title: 'Sırada çal',
              onTap: () {
                close();
                handler.playNext(track);
                showAppSnack(messenger, 'Sıradaki şarkı: ${track.title}');
              },
            ),
            MenuTile(
              icon: Icons.playlist_add_rounded,
              title: 'Sıraya ekle',
              onTap: () {
                close();
                handler.addToQueue(track);
                showAppSnack(messenger, 'Sıraya eklendi: ${track.title}');
              },
            ),
            MenuTile(
              icon: liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              title: liked ? 'Beğeniyi kaldır' : 'Beğen',
              onTap: () {
                library.toggleLike(track);
                close();
              },
            ),
            MenuTile(
              icon: Icons.playlist_add_check_rounded,
              title: 'Çalma listesine ekle',
              onTap: () {
                close();
                showAddToPlaylistSheet(rootContext, track);
              },
            ),
            if (!downloading)
              MenuTile(
                icon: downloaded ? Icons.delete_outline_rounded : Icons.download_rounded,
                title: downloaded ? 'İndirmeyi sil' : 'Çevrimdışı için indir',
                onTap: () async {
                  close();
                  if (downloaded) {
                    await downloads.deleteDownload(track.videoId);
                    showAppSnack(messenger, 'İndirme silindi');
                  } else {
                    showAppSnack(messenger, 'İndiriliyor: ${track.title}');
                    final ok = await downloads.downloadTrack(track);
                    showAppSnack(messenger, ok ? 'İndirildi: ${track.title}' : 'İndirilemedi: ${track.title}');
                  }
                },
              ),
            if (inPlaylistId != null)
              MenuTile(
                icon: Icons.playlist_remove_rounded,
                title: 'Çalma listesinden kaldır',
                onTap: () {
                  library.removeFromPlaylist(inPlaylistId!, track.videoId);
                  close();
                },
              ),
            if (primaryArtist != null && (primaryArtist.browseId?.isNotEmpty ?? false))
              MenuTile(
                icon: Icons.person_rounded,
                title: 'Sanatçıya git',
                onTap: () {
                  close();
                  navigator.push(MaterialPageRoute(
                    builder: (_) => ArtistScreen(browseId: primaryArtist.browseId!, name: primaryArtist.name),
                  ));
                },
              ),
            if (track.albumBrowseId != null && track.albumBrowseId!.isNotEmpty)
              MenuTile(
                icon: Icons.album_rounded,
                title: 'Albüme git',
                onTap: () {
                  close();
                  navigator.push(MaterialPageRoute(
                    builder: (_) => CollectionScreen(
                      browseId: track.albumBrowseId!,
                      title: track.album,
                      isAlbum: true,
                    ),
                  ));
                },
              ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }
}

class MenuTile extends StatelessWidget {
  const MenuTile({super.key, required this.icon, required this.title, this.onTap, this.trailing, this.iconColor, this.enabled = true});

  final IconData icon;
  final String title;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color? iconColor;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      enabled: enabled,
      leading: Icon(icon, color: iconColor ?? scheme.onSurfaceVariant, size: 22),
      title: Text(title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
      trailing: trailing,
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      minLeadingWidth: 24,
      visualDensity: VisualDensity.compact,
      shape: const RoundedRectangleBorder(),
    );
  }
}

Future<String?> showPlaylistNameDialog(
  BuildContext context, {
  String title = 'Yeni çalma listesi',
  String initialName = '',
  String confirmLabel = 'Kaydet',
}) async {
  final controller = TextEditingController(text: initialName);
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLength: 60,
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(hintText: 'Çalma listesi adı', counterText: ''),
        onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('İptal')),
        FilledButton(onPressed: () => Navigator.of(dialogContext).pop(controller.text), child: Text(confirmLabel)),
      ],
    ),
  );
  final trimmed = result?.trim();
  return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
}

Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Sil',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('İptal')),
        FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: Text(confirmLabel)),
      ],
    ),
  );
  return result ?? false;
}

/// Lists local playlists so a track can be added to one (or a new one created).
Future<void> showAddToPlaylistSheet(BuildContext context, Track track) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (_) => _AddToPlaylistSheet(track: track),
  );
}

class _AddToPlaylistSheet extends StatelessWidget {
  const _AddToPlaylistSheet({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final rootContext = Navigator.of(context, rootNavigator: true).context;
    final playlists = library.playlists;
    final scheme = Theme.of(context).colorScheme;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
              child: Row(
                children: [
                  CoverArt(url: track.thumbnail, size: 42, radius: 8),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Çalma listesine ekle', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: scheme.onSurface)),
                        const SizedBox(height: 2),
                        Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(),
            MenuTile(
              icon: Icons.add_rounded,
              title: 'Yeni çalma listesi',
              onTap: () async {
                navigator.pop();
                final name = await showPlaylistNameDialog(rootContext, title: 'Yeni çalma listesi');
                if (name == null) return;
                library.createPlaylist(name, initialTracks: [track]);
                showAppSnack(messenger, '"$name" listesi oluşturuldu');
              },
            ),
            if (playlists.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
                child: Text('Henüz çalma listen yok. Yeni bir liste oluşturarak başla.', style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
              )
            else
              for (final p in playlists)
                Builder(builder: (context) {
                  final contains = p.tracks.any((t) => t.videoId == track.videoId);
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                    leading: Icon(Icons.queue_music_rounded, color: scheme.onSurfaceVariant),
                    title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
                    subtitle: Text('${p.tracks.length} şarkı', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                    trailing: contains ? Icon(Icons.check_circle_rounded, color: scheme.primary, size: 22) : null,
                    visualDensity: VisualDensity.compact,
                    onTap: () {
                      final added = library.addToPlaylist(p.id, track);
                      navigator.pop();
                      showAppSnack(messenger, added ? '"${p.name}" listesine eklendi' : 'Bu şarkı zaten "${p.name}" listesinde');
                    },
                  );
                }),
            const SizedBox(height: 14),
          ],
        ),
      ),
    );
  }
}
