import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models.dart';
import '../../player/audio_handler.dart';
import '../track_actions.dart';
import 'cover_art.dart';
import 'playing_bars.dart';

/// Queue editor: current track on top, upcoming tracks reorderable (drag the
/// handle) and removable. Needs a bounded height from its parent.
class QueueView extends StatelessWidget {
  const QueueView({super.key, this.onClose});

  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final handler = context.watch<AuraAudioHandler>();
    final scheme = Theme.of(context).colorScheme;
    final queue = handler.playQueue;
    final currentIndex = handler.currentIndex;
    final current = handler.current;

    final upcomingCount = currentIndex >= 0 && currentIndex + 1 < queue.length ? queue.length - currentIndex - 1 : 0;

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Sıra',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: scheme.onSurface),
            ),
          ),
          if (queue.length > 1)
            TextButton(
              onPressed: handler.clearQueue,
              child: Text('Temizle', style: TextStyle(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
            ),
          IconButton(
            tooltip: handler.shuffleEnabled ? 'Karıştırmayı kapat' : 'Karıştır',
            onPressed: handler.toggleShuffle,
            icon: Icon(
              Icons.shuffle_rounded,
              color: handler.shuffleEnabled ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
          IconButton(
            tooltip: switch (handler.repeatMode) {
              PlayRepeatMode.off => 'Tekrar kapalı',
              PlayRepeatMode.all => 'Tümünü tekrarla',
              PlayRepeatMode.one => 'Bir şarkıyı tekrarla',
            },
            onPressed: handler.cycleRepeatMode,
            icon: Icon(
              handler.repeatMode == PlayRepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
              color: handler.repeatMode == PlayRepeatMode.off ? scheme.onSurfaceVariant : scheme.primary,
            ),
          ),
          if (onClose != null)
            IconButton(
              tooltip: 'Kapat',
              onPressed: onClose,
              icon: Icon(Icons.close_rounded, color: scheme.onSurfaceVariant),
            ),
          const SizedBox(width: 4),
        ],
      ),
    );

    if (queue.isEmpty) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          header,
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 36),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.queue_music_rounded, size: 38, color: scheme.onSurfaceVariant),
                const SizedBox(height: 10),
                Text('Sıra boş', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: scheme.onSurface)),
                const SizedBox(height: 4),
                Text(
                  'Bir şarkı çaldığında sıradaki parçalar burada görünür.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final upcoming = List<int>.generate(upcomingCount, (i) => currentIndex + 1 + i);

    return Column(
      children: [
        header,
        if (current != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PlayingBars(size: 12, color: scheme.primary, playing: handler.isPlaying),
                  const SizedBox(width: 7),
                  Text('ŞİMDİ ÇALIYOR', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: scheme.primary)),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              tileColor: scheme.primary.withValues(alpha: 0.1),
              leading: CoverArt(url: current.thumbnail, size: 44, radius: 8),
              title: Text(current.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: scheme.primary)),
              subtitle: Text(current.artistLine, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
              trailing: IconButton(
                tooltip: 'Diğer seçenekler',
                icon: const Icon(Icons.more_vert_rounded, size: 20),
                onPressed: () => showTrackMenu(context, current),
              ),
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  upcoming.isEmpty ? 'SIRADA BAŞKA ŞARKI YOK' : 'SIRADA ($upcomingCount)',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: scheme.onSurfaceVariant),
                ),
              ),
              if (upcoming.length > 1)
                Text('Sürükleyerek sırala', style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant.withValues(alpha: 0.8))),
            ],
          ),
        ),
        Expanded(
          child: upcoming.isEmpty
              ? ListView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  children: [
                    Text(
                      'Parça bittiğinde otomatik radyo kapalıysa çalma durur. Ayarlardan otomatik radyoyu açabilirsin.',
                      style: TextStyle(fontSize: 12.5, height: 1.4, color: scheme.onSurfaceVariant),
                    ),
                  ],
                )
              : ReorderableListView.builder(
                  padding: const EdgeInsets.fromLTRB(2, 0, 2, 16),
                  buildDefaultDragHandles: false,
                  itemCount: upcoming.length,
                  onReorder: (oldIndex, newIndex) {
                    if (newIndex > oldIndex) newIndex -= 1;
                    if (oldIndex == newIndex) return;
                    handler.moveInQueue(upcoming[oldIndex], upcoming[newIndex]);
                  },
                  proxyDecorator: (child, index, animation) => Transform.scale(
                    scale: 1 + 0.035 * Curves.easeOut.transform(animation.value),
                    child: Material(
                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                      elevation: 6 + 4 * animation.value,
                      shadowColor: Colors.black.withValues(alpha: 0.5),
                      child: child,
                    ),
                  ),
                  itemBuilder: (context, i) {
                    final idx = upcoming[i];
                    final t = queue[idx];
                    return Material(
                      key: ValueKey('q-$idx-${t.videoId}'),
                      color: Colors.transparent,
                      child: ListTile(
                        contentPadding: const EdgeInsets.only(left: 12, right: 6),
                        leading: ReorderableDragStartListener(
                          index: i,
                          child: Icon(Icons.drag_indicator_rounded, color: scheme.onSurfaceVariant.withValues(alpha: 0.8)),
                        ),
                        title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: scheme.onSurface)),
                        subtitle: Text(t.artistLine, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
                        trailing: IconButton(
                          tooltip: 'Sıradan kaldır',
                          icon: const Icon(Icons.close_rounded, size: 20),
                          onPressed: () => handler.removeAt(idx),
                        ),
                        onTap: () => handler.jumpTo(idx),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
