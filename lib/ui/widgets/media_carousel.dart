import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models.dart';
import '../../player/audio_handler.dart';
import '../artist_screen.dart';
import '../collection_screen.dart';
import 'cover_art.dart';
import 'media_card.dart';
import 'states.dart';

/// Handles taps on any browsable / playable [MediaEntry] from carousels, search
/// and lists. When [contextTracks] is given, playable items start playback of
/// that whole list at the tapped position.
void openMediaItem(
  BuildContext context,
  MediaEntry item, {
  List<Track>? contextTracks,
  int contextIndex = 0,
}) {
  final track = item.track;
  if (track != null) {
    if (contextTracks != null && contextTracks.length > 1) {
      context.read<AuraAudioHandler>().playTracks(contextTracks, startIndex: contextIndex.clamp(0, contextTracks.length - 1));
    } else {
      context.read<AuraAudioHandler>().playTracks([track]);
    }
    return;
  }
  final browseId = item.browseId;
  if (browseId == null || browseId.isEmpty) return;
  if (item.kind == MediaKind.artist) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ArtistScreen(browseId: browseId, name: item.title),
    ));
  } else {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CollectionScreen(
        browseId: browseId,
        params: item.browseParams,
        title: item.title,
        isAlbum: item.kind == MediaKind.album,
      ),
    ));
  }
}

/// Starts playback for [tracks] from [startIndex] using the app-wide handler.
void playTrackList(BuildContext context, List<Track> tracks, {int startIndex = 0, bool shuffle = false}) {
  context.read<AuraAudioHandler>().playTracks(tracks, startIndex: startIndex, shuffle: shuffle);
}

/// Horizontal carousel used on Home and Artist pages.
class MediaCarousel extends StatelessWidget {
  const MediaCarousel({super.key, required this.section, this.cardWidth = 152});

  final HomeSection section;
  final double cardWidth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tracks = section.items.where((i) => i.track != null).map((i) => i.track!).toList();
    final height = section.items.any((i) => i.subtitle.isNotEmpty) ? 236.0 : 208.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: section.title, subtitle: section.subtitle),
        SizedBox(
          height: height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
            itemCount: section.items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (context, i) {
              final item = section.items[i];
              final playable = item.track != null;
              final trackIndex = playable ? tracks.indexWhere((t) => t.videoId == item.videoId) : -1;
              return _StaggeredReveal(
                order: i,
                child: MediaCard(
                  title: item.title,
                  subtitle: item.subtitle,
                  thumbnail: item.thumbnail,
                  width: cardWidth,
                  circle: item.kind == MediaKind.artist,
                  playBadge: playable,
                  subtitleMaxLines: 2,
                  badgeIcon: item.kind == MediaKind.video ? Icons.smart_display_rounded : Icons.play_arrow_rounded,
                  onTap: () => openMediaItem(
                    context,
                    item,
                    contextTracks: playable ? tracks : null,
                    contextIndex: trackIndex < 0 ? 0 : trackIndex,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        Divider(color: scheme.onSurface.withValues(alpha: 0.05), indent: 20, endIndent: 20),
      ],
    );
  }
}

/// Fades and lifts a carousel card into place with a small index-based stagger.
class _StaggeredReveal extends StatefulWidget {
  const _StaggeredReveal({required this.order, required this.child});

  final int order;
  final Widget child;

  @override
  State<_StaggeredReveal> createState() => _StaggeredRevealState();
}

class _StaggeredRevealState extends State<_StaggeredReveal> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _offset;

  @override
  void initState() {
    super.initState();
    final delay = (widget.order.clamp(0, 8)) * 0.045;
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
    final curved = CurvedAnimation(
      parent: _controller,
      curve: Interval(delay.clamp(0.0, 0.4), (delay + 0.62).clamp(0.62, 1.0), curve: Curves.easeOutCubic),
    );
    _opacity = Tween<double>(begin: 0, end: 1).animate(curved);
    _offset = Tween<Offset>(begin: const Offset(0, 0.08), end: Offset.zero).animate(curved);
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(position: _offset, child: widget.child),
    );
  }
}

/// Slim list row for non-playable results (albums, playlists, artists).
class MediaListTile extends StatelessWidget {
  const MediaListTile({super.key, required this.item, this.onTap, this.trailing});

  final MediaEntry item;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: CoverArt(
        url: item.thumbnail,
        size: 50,
        radius: 10,
        circle: item.kind == MediaKind.artist,
        fallbackIcon: item.kind == MediaKind.artist ? Icons.person_rounded : Icons.album_rounded,
      ),
      title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: scheme.onSurface)),
      subtitle: item.subtitle.isEmpty
          ? null
          : Text(item.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
      trailing: trailing ?? Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant.withValues(alpha: 0.7)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onTap: onTap ?? () => openMediaItem(context, item),
    );
  }
}
