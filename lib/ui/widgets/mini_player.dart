import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart' show PlayerState, ProcessingState;
import 'package:provider/provider.dart';

import '../../player/audio_handler.dart';
import '../full_player_screen.dart';
import 'cover_art.dart';

/// Persistent mini player shown above the bottom navigation (mobile) or at the
/// bottom of the navigation rail (desktop).
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final handler = context.watch<AuraAudioHandler>();
    final track = handler.current;
    if (track == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: scheme.surfaceContainerHigh,
      child: InkWell(
        onTap: () => openFullPlayer(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _MiniProgress(handler: handler),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
              child: Row(
                children: [
                  CoverArt(url: track.thumbnail, size: 42, radius: 8),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: scheme.onSurface),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          handler.isLoading ? 'Yükleniyor…' : track.artistLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Önceki',
                    iconSize: 26,
                    visualDensity: VisualDensity.compact,
                    onPressed: handler.previous,
                    icon: Icon(Icons.skip_previous_rounded, color: scheme.onSurface),
                  ),
                  _PlayButton(handler: handler, size: 40, iconSize: 28),
                  IconButton(
                    tooltip: 'Sonraki',
                    iconSize: 26,
                    visualDensity: VisualDensity.compact,
                    onPressed: handler.next,
                    icon: Icon(Icons.skip_next_rounded, color: scheme.onSurface),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniProgress extends StatelessWidget {
  const _MiniProgress({required this.handler});

  final AuraAudioHandler handler;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return StreamBuilder<Duration>(
      stream: handler.positionStream,
      builder: (context, snapshot) {
        final pos = snapshot.data ?? handler.position;
        final dur = handler.duration ?? Duration.zero;
        final value = dur.inMilliseconds <= 0 ? 0.0 : (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0);
        return LinearProgressIndicator(
          value: value,
          minHeight: 2,
          backgroundColor: scheme.onSurface.withValues(alpha: 0.06),
          color: scheme.primary,
        );
      },
    );
  }
}

/// Play/pause button shared by mini and full player.
class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.handler, this.size = 56, this.iconSize = 34});

  final AuraAudioHandler handler;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return StreamBuilder<PlayerState>(
      stream: handler.playerStateStream,
      builder: (context, snapshot) {
        final state = snapshot.data;
        final playing = state != null
            ? state.playing && state.processingState != ProcessingState.completed
            : handler.isPlaying;
        final loading = (state != null &&
                (state.processingState == ProcessingState.loading || state.processingState == ProcessingState.buffering)) ||
            handler.isLoading;
        final onTap = handler.togglePlayPause;
        final child = loading && playing
            ? SizedBox(
                width: iconSize * 0.62,
                height: iconSize * 0.62,
                child: CircularProgressIndicator(strokeWidth: 2.6, color: scheme.onPrimary),
              )
            : Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                size: iconSize,
                color: scheme.onPrimary,
              );
        return Tooltip(
          message: playing ? 'Duraklat' : 'Çal',
          child: Material(
            color: scheme.primary,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(width: size, height: size, child: Center(child: child)),
            ),
          ),
        );
      },
    );
  }
}

/// Exposed for the full player screen.
class PlayerPlayButton extends StatelessWidget {
  const PlayerPlayButton({super.key, required this.handler, this.size = 68, this.iconSize = 42});

  final AuraAudioHandler handler;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) => _PlayButton(handler: handler, size: size, iconSize: iconSize);
}
