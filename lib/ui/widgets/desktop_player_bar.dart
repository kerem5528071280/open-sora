import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../data/library_controller.dart';
import '../../player/audio_handler.dart';
import '../full_player_screen.dart';
import '../fullscreen_lyrics_screen.dart';
import 'cover_art.dart';
import 'press_scale.dart';
import 'queue_view.dart';
import 'states.dart';

/// Liner-style full-width desktop now-playing bar shown at the bottom of the
/// desktop shell: artwork/title on the left, transport + seek bar in the
/// center and queue/lyrics/volume/fullscreen utilities on the right.
class DesktopPlayerBar extends StatelessWidget {
  const DesktopPlayerBar({super.key});

  Future<void> _openQueue(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheetContext) {
        final height = MediaQuery.sizeOf(sheetContext).height * 0.68;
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

  @override
  Widget build(BuildContext context) {
    final handler = context.watch<AuraAudioHandler>();
    final library = context.watch<LibraryController>();
    final track = handler.current;
    if (track == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final liked = library.isLiked(track.videoId);

    return Container(
      height: 84,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.8))),
      ),
      child: Row(
        children: [
          // Artwork + title / artist + like.
          Expanded(
            flex: 3,
            child: InkWell(
              onTap: () => openFullPlayer(context),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
                child: Row(
                  children: [
                    Hero(
                      tag: trackArtHeroTag(track.videoId),
                      flightShuttleBuilder: coverHeroFlightShuttleBuilder,
                      child: CoverArt(url: track.thumbnail, size: 50, radius: 8),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: scheme.onSurface),
                          ),
                          const SizedBox(height: 2),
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
                      tooltip: liked ? 'Beğeniyi kaldır' : 'Beğen',
                      onPressed: () => library.toggleLike(track),
                      icon: Icon(
                        liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                        size: 20,
                        color: liked ? const Color(0xFFFF6B9A) : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Transport controls + progress.
          Expanded(
            flex: 4,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _BarIconButton(
                      tooltip: handler.shuffleEnabled ? 'Karıştırmayı kapat' : 'Karıştır',
                      icon: Icons.shuffle_rounded,
                      active: handler.shuffleEnabled,
                      onTap: handler.toggleShuffle,
                    ),
                    const SizedBox(width: 2),
                    _BarIconButton(tooltip: 'Önceki', icon: Icons.skip_previous_rounded, size: 24, onTap: handler.previous),
                    const SizedBox(width: 4),
                    _BarPlayButton(handler: handler),
                    const SizedBox(width: 4),
                    _BarIconButton(tooltip: 'Sonraki', icon: Icons.skip_next_rounded, size: 24, onTap: handler.next),
                    const SizedBox(width: 2),
                    _BarIconButton(
                      tooltip: switch (handler.repeatMode) {
                        PlayRepeatMode.off => 'Tekrar kapalı',
                        PlayRepeatMode.all => 'Tümünü tekrarla',
                        PlayRepeatMode.one => 'Bir şarkıyı tekrarla',
                      },
                      icon: handler.repeatMode == PlayRepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                      active: handler.repeatMode != PlayRepeatMode.off,
                      onTap: handler.cycleRepeatMode,
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: _BarSeekRow(handler: handler, fallbackDuration: track.duration),
                ),
              ],
            ),
          ),
          // Queue / lyrics / volume / fullscreen.
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _BarIconButton(tooltip: 'Sıra', icon: Icons.queue_music_rounded, onTap: () => _openQueue(context)),
                  _BarIconButton(
                    tooltip: 'Şarkı sözleri',
                    icon: Icons.lyrics_outlined,
                    onTap: () => openFullscreenLyrics(context),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.volume_up_rounded, size: 19, color: scheme.onSurfaceVariant),
                  SizedBox(
                    width: 104,
                    child: _DesktopVolumeSlider(handler: handler),
                  ),
                  const SizedBox(width: 4),
                  _BarIconButton(
                    tooltip: 'Tam ekran oynatıcı',
                    icon: Icons.open_in_full_rounded,
                    onTap: () => openFullPlayer(context),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BarIconButton extends StatelessWidget {
  const _BarIconButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.active = false,
    this.size = 20,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool active;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      iconSize: size,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 34, height: 34),
      padding: EdgeInsets.zero,
      icon: Icon(icon, color: active ? scheme.primary : scheme.onSurfaceVariant),
    );
  }
}

class _BarPlayButton extends StatelessWidget {
  const _BarPlayButton({required this.handler});

  final AuraAudioHandler handler;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return StreamBuilder(
      stream: handler.playerStateStream,
      builder: (context, snapshot) {
        final state = snapshot.data;
        final playing = state != null ? state.playing : handler.isPlaying;
        return PressScale(
          scale: 0.9,
          child: Tooltip(
            message: playing ? 'Duraklat' : 'Çal',
            child: Material(
              color: scheme.primary,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: handler.togglePlayPause,
                child: SizedBox(
                  width: 38,
                  height: 38,
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeIn,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 0.6, end: 1).animate(anim),
                          child: child,
                        ),
                      ),
                      child: Icon(
                        playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        key: ValueKey<bool>(playing),
                        size: 24,
                        color: scheme.onPrimary,
                      ),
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

class _BarSeekRow extends StatefulWidget {
  const _BarSeekRow({required this.handler, this.fallbackDuration});

  final AuraAudioHandler handler;
  final Duration? fallbackDuration;

  @override
  State<_BarSeekRow> createState() => _BarSeekRowState();
}

class _BarSeekRowState extends State<_BarSeekRow> {
  double? _dragMs;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final nums = TextStyle(
      fontSize: 11,
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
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
            final total = duration ?? widget.handler.current?.duration ?? Duration.zero;
            return TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: targetMs, end: targetMs),
              duration: _dragMs != null ? Duration.zero : const Duration(milliseconds: 240),
              curve: Curves.linear,
              builder: (context, animatedMs, _) {
                final value = (_dragMs ?? animatedMs).clamp(0.0, maxMs);
                return Row(
                  children: [
                    SizedBox(
                      width: 32,
                      child: Text(formatDuration(Duration(milliseconds: value.round())), style: nums, textAlign: TextAlign.right),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3.5,
                          activeTrackColor: scheme.primary,
                          inactiveTrackColor: scheme.onSurface.withValues(alpha: 0.16),
                          thumbColor: scheme.primary,
                          overlayColor: scheme.primary.withValues(alpha: 0.14),
                          thumbShape: RoundSliderThumbShape(enabledThumbRadius: _dragMs != null ? 7 : 4.5),
                          overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
                        ),
                        child: Slider(
                          value: value,
                          max: maxMs,
                          onChanged: totalMs > 0 ? (v) => setState(() => _dragMs = v) : null,
                          onChangeEnd: (v) {
                            setState(() => _dragMs = null);
                            widget.handler.seek(Duration(milliseconds: v.round()));
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(width: 32, child: Text(formatDuration(total), style: nums)),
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

class _DesktopVolumeSlider extends StatefulWidget {
  const _DesktopVolumeSlider({required this.handler});

  final AuraAudioHandler handler;

  @override
  State<_DesktopVolumeSlider> createState() => _DesktopVolumeSliderState();
}

class _DesktopVolumeSliderState extends State<_DesktopVolumeSlider> {
  late double _value;

  @override
  void initState() {
    super.initState();
    _value = widget.handler.volume.clamp(0.0, 1.0).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 3,
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.onSurface.withValues(alpha: 0.16),
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: 0.12),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
        padding: EdgeInsets.zero,
      ),
      child: Slider(
        value: _value,
        onChanged: (v) {
          setState(() => _value = v);
          widget.handler.setVolume(v);
        },
      ),
    );
  }
}
