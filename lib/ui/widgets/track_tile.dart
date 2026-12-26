import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import 'cover_art.dart';
import 'playing_bars.dart';

/// Compact row used for songs everywhere (search, queue, album pages, queue...).
class TrackTile extends StatelessWidget {
  const TrackTile({
    super.key,
    required this.title,
    this.subtitle = '',
    this.thumbnail = '',
    this.index,
    this.duration,
    this.isCurrent = false,
    this.isPlaying = false,
    this.onTap,
    this.onMore,
    this.trailing,
    this.leading,
    this.showCover = true,
    this.dense = false,
    this.showIndexWhenCurrent = true,
  });

  final String title;
  final String subtitle;
  final String thumbnail;
  final int? index;
  final Duration? duration;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback? onTap;
  final VoidCallback? onMore;
  final Widget? trailing;
  final Widget? leading;
  final bool showCover;
  final bool dense;
  final bool showIndexWhenCurrent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final coverSize = dense ? 40.0 : 46.0;
    Widget? lead = leading;
    if (lead == null && index != null) {
      lead = SizedBox(
        width: 30,
        child: Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: ScaleTransition(scale: Tween<double>(begin: 0.7, end: 1).animate(anim), child: child),
            ),
            child: isCurrent
                ? (isPlaying
                    ? PlayingBars(key: const ValueKey<String>('playing'), color: scheme.primary, size: 18)
                    : Icon(
                        key: const ValueKey<String>('paused'),
                        Icons.pause_circle_outline_rounded,
                        color: scheme.primary,
                        size: 20,
                      ))
                : Text(
                    key: ValueKey<int>(index!),
                    '${index! + 1}',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
          ),
        ),
      );
    } else if (lead == null && showCover) {
      lead = CoverArt(url: thumbnail, size: coverSize, radius: 8);
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: isCurrent ? scheme.primary.withValues(alpha: 0.10) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: dense ? 5 : 7),
            child: Row(
              children: [
                if (lead != null) lead,
                if (lead != null) const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOut,
                        style: TextStyle(
                          fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w600,
                          fontSize: dense ? 13.5 : 14.5,
                          color: isCurrent ? scheme.primary : scheme.onSurface,
                        ),
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (subtitle.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                          ),
                        ),
                    ],
                  ),
                ),
                if (duration != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      formatDuration(duration),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                if (trailing != null) ...[const SizedBox(width: 6), trailing!],
                if (onMore != null)
                  SizedBox(
                    width: 36,
                    height: 36,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      iconSize: 20,
                      color: scheme.onSurfaceVariant,
                      onPressed: onMore,
                      icon: const Icon(Icons.more_vert_rounded),
                      tooltip: 'Diğer seçenekler',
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

/// Convenience wrapper that renders a [Track] from the player/library state.
class TrackRow extends StatelessWidget {
  const TrackRow({
    super.key,
    required this.track,
    this.index,
    this.showAlbum = false,
    this.showCover = true,
    this.isCurrent = false,
    this.isPlaying = false,
    this.onTap,
    this.onMore,
    this.duration,
    this.dense = false,
    this.subtitleOverride,
  });

  final Track track;
  final int? index;
  final bool showAlbum;
  final bool showCover;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback? onTap;
  final VoidCallback? onMore;
  final Duration? duration;
  final bool dense;
  final String? subtitleOverride;

  @override
  Widget build(BuildContext context) {
    final parts = <String>[track.artistLine];
    if (showAlbum && track.album != null && track.album!.isNotEmpty && track.album != track.artistLine) {
      parts.add(track.album!);
    }
    return TrackTile(
      title: track.title,
      subtitle: subtitleOverride ?? parts.join(' • '),
      thumbnail: track.thumbnail,
      index: index,
      duration: duration ?? track.duration,
      isCurrent: isCurrent,
      isPlaying: isPlaying,
      onTap: onTap,
      onMore: onMore,
      showCover: showCover,
      dense: dense,
    );
  }
}

/// Simple list showing tracks with optional numbering and per-track menus.
class TrackList extends StatelessWidget {
  const TrackList({
    super.key,
    required this.tracks,
    this.numbered = false,
    this.showAlbum = false,
    this.showCover = true,
    this.currentId,
    this.isPlaying = false,
    this.onTapTrack,
    this.onMoreTrack,
    this.padding = const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    this.shrinkWrap = false,
  });

  final List<Track> tracks;
  final bool numbered;
  final bool showAlbum;
  final bool showCover;
  final String? currentId;
  final bool isPlaying;
  final void Function(int index, Track track)? onTapTrack;
  final void Function(int index, Track track)? onMoreTrack;
  final EdgeInsets padding;
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (var i = 0; i < tracks.length; i++) {
      final track = tracks[i];
      final current = track.videoId == currentId;
      children.add(Padding(
        padding: padding,
        child: TrackRow(
          track: track,
          index: numbered || showCover == false ? i : null,
          showAlbum: showAlbum,
          showCover: showCover,
          isCurrent: current,
          isPlaying: current && isPlaying,
          onTap: onTapTrack == null ? null : () => onTapTrack!(i, track),
          onMore: onMoreTrack == null ? null : () => onMoreTrack!(i, track),
        ),
      ));
    }
    if (shrinkWrap) {
      return Column(mainAxisSize: MainAxisSize.min, children: children);
    }
    return ListView(children: children);
  }
}
