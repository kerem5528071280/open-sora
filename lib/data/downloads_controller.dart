import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/models.dart';
import '../core/music_api.dart';
import '../core/stream_resolver.dart';
import 'library_controller.dart';

/// Downloads tracks to the app's private storage for offline playback.
class DownloadsController extends ChangeNotifier {
  DownloadsController({required this.resolver, required this.library, http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  /// googlevideo rejects ranges of 1 MB or more on restricted URLs.
  static const int _downloadChunkSize = 1000000;

  final StreamResolver resolver;
  final LibraryController library;
  final http.Client _http;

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
      final total = stream.contentLength;
      final sink = partFile.openWrite();
      var received = 0;
      void report() {
        if (total <= 0) return;
        final p = (received / total).clamp(0.0, 1.0);
        _progress[track.videoId] = p;
        onProgress?.call(p);
        _notify();
      }

      try {
        if (total > 0) {
          // Bound every upstream request: many googlevideo URLs reject
          // open-ended requests with HTTP 403, while bounded ranges work.
          var pos = 0;
          while (pos < total) {
            final end = math.min(pos + _downloadChunkSize - 1, total - 1);
            final request = http.Request('GET', Uri.parse(stream.url));
            request.headers['User-Agent'] = kVisionUserAgent;
            request.headers['Range'] = 'bytes=$pos-$end';
            final response = await _http.send(request).timeout(const Duration(seconds: 30));
            if (response.statusCode != 200 && response.statusCode != 206) {
              unawaited(response.stream.drain<void>().catchError((_) {}));
              throw HttpException('İndirme isteği reddedildi (${response.statusCode})');
            }
            final limit = end - pos + 1;
            var got = 0;
            await for (final chunk in response.stream.timeout(const Duration(seconds: 30))) {
              if (got >= limit) break;
              final take = math.min(chunk.length, limit - got);
              sink.add(take == chunk.length ? chunk : chunk.sublist(0, take));
              got += take;
              received += take;
              report();
            }
            if (got < limit) throw const HttpException('İndirme kesildi');
            pos += got;
          }
        } else {
          final request = http.Request('GET', Uri.parse(stream.url));
          request.headers['User-Agent'] = kVisionUserAgent;
          final response = await _http.send(request).timeout(const Duration(seconds: 30));
          if (response.statusCode != 200 && response.statusCode != 206) {
            throw HttpException('İndirme isteği reddedildi (${response.statusCode})');
          }
          await for (final chunk in response.stream.timeout(const Duration(seconds: 30))) {
            sink.add(chunk);
            received += chunk.length;
          }
        }
        await sink.flush();
        await sink.close();
      } catch (_) {
        try {
          await sink.close();
        } catch (_) {}
        rethrow;
      }
      if (received <= 0) throw const HttpException('Boş dosya indirildi');
      if (await target.exists()) await target.delete();
      await partFile.rename(target.path);
      await library.saveDownload(DownloadEntry(
        track: track,
        path: target.path,
        sizeBytes: received,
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
