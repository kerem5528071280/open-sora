import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/models.dart';
import '../core/stream_cache.dart';
import '../core/stream_resolver.dart';
import 'library_controller.dart';

/// Downloads tracks to the app's private storage for offline playback.
class DownloadsController extends ChangeNotifier {
  DownloadsController({required this.resolver, required this.library, StreamCache? cache})
      : _cache = cache ?? StreamCache.instance;

  final StreamResolver resolver;
  final LibraryController library;
  final StreamCache _cache;

  final Map<String, double> _progress = {};
  final Set<String> _failed = {};
  bool _disposed = false;

  bool isDownloading(String videoId) => _progress.containsKey(videoId);
  double? progressOf(String videoId) => _progress[videoId];
  bool hasFailed(String videoId) => _failed.contains(videoId);
  int get activeCount => _progress.length;

  Future<bool> downloadTrack(Track track, {void Function(double progress)? onProgress}) async {
    if (library.isDownloaded(track.videoId)) return true;
    if (_progress.containsKey(track.videoId)) return false;
    _progress[track.videoId] = 0;
    _failed.remove(track.videoId);
    _notify();

    final dir = library.downloadsDir.path;
    final partFile = File('$dir${Platform.pathSeparator}.${track.videoId}.part');
    try {
      final stream = await resolver.resolve(track, forDownload: true);
      final ext = stream.mimeType.contains('webm') ? 'webm' : 'm4a';
      final target = File('$dir${Platform.pathSeparator}${track.videoId}.$ext');
      final file = await _cache.downloadToFile(
        target: target,
        part: partFile,
        initial: stream,
        refresh: () => resolver.refresh(track, forDownload: true),
        onProgress: (received, total) {
          final denom = total > 0 ? total : stream.contentLength;
          if (denom <= 0) return;
          final p = (received / denom).clamp(0.0, 1.0);
          _progress[track.videoId] = p;
          onProgress?.call(p);
          _notify();
        },
      );
      final size = await file.length();
      if (size <= 0) throw const HttpException('Boş dosya indirildi');
      await library.saveDownload(DownloadEntry(
        track: track,
        path: file.path,
        sizeBytes: size,
        itag: stream.itag,
        mimeType: stream.mimeType,
        savedAt: DateTime.now(),
      ));
      _progress.remove(track.videoId);
      _notify();
      return true;
    } catch (_) {
      _progress.remove(track.videoId);
      _failed.add(track.videoId);
      _notify();
      try {
        if (await partFile.exists()) await partFile.delete();
      } catch (_) {}
      return false;
    }
  }

  /// Downloads every missing track in [tracks] sequentially.
  /// [onProgress] receives (processed, total).
  Future<int> downloadAll(List<Track> tracks, {void Function(int done, int total)? onProgress}) async {
    final seen = <String>{};
    final todo = <Track>[];
    for (final t in tracks) {
      if (seen.add(t.videoId) && !library.isDownloaded(t.videoId)) todo.add(t);
    }
    var done = 0;
    var ok = 0;
    onProgress?.call(done, todo.length);
    for (final t in todo) {
      if (await downloadTrack(t)) ok++;
      done++;
      onProgress?.call(done, todo.length);
    }
    return ok;
  }

  Future<void> deleteDownload(String videoId) => library.removeDownload(videoId);

  Future<void> deleteAll() async {
    for (final id in library.downloads.keys.toList()) {
      await library.removeDownload(id);
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
