import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'music_api.dart';
import 'stream_resolver.dart';

/// Raised when a remote audio stream cannot be cached locally.
class StreamCacheException implements Exception {
  const StreamCacheException(this.message, {this.retryable = true});

  final String message;
  final bool retryable;

  @override
  String toString() => message;
}

/// Thrown inside a cache task when its caller no longer needs the track.
class StreamCacheCancelled implements Exception {
  const StreamCacheCancelled();
}

typedef StreamCacheRefresh = Future<ResolvedStream> Function();
typedef StreamCacheCancelCheck = bool Function();

/// Downloads remote audio completely to a local cache file before playback.
///
/// Playing from a local file removes the network (googlevideo range tokens,
/// transient 403/5xx responses, slow or stalled chunks) from the playback path,
/// so libmpv/ExoPlayer can never stall or freeze midway through a track.
///
/// Downloads are chunked with bounded Range requests, retried transparently
/// from the last written byte, and re-resolved with a fresh URL when a token
/// starts failing. Completed files are reused for subsequent plays.
class StreamCache {
  StreamCache({
    http.Client? client,
    Directory? directory,
    int chunkSize = 750000,
    int maxCacheBytes = 512 * 1024 * 1024,
  })  : _client = client ?? http.Client(),
        _directoryOverride = directory,
        _chunkSize = chunkSize,
        _maxCacheBytes = maxCacheBytes;

  static final StreamCache instance = StreamCache();

  /// Maximum consecutive failed attempts without receiving any new bytes.
  static const int _maxFailuresWithoutProgress = 6;

  final http.Client _client;
  final Directory? _directoryOverride;
  final int _chunkSize;
  final int _maxCacheBytes;
  final Random _random = Random();

  final Map<String, Future<File>> _inflight = {};
  Future<Directory>? _directoryFuture;

  static String extensionFor(String mimeType) => mimeType.contains('webm') ? 'webm' : 'm4a';

  /// Builds a stable cache key for a track/quality/format combination.
  static String keyFor(String videoId, ResolvedStream stream, String qualityName) {
    final safeId = videoId.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    return '${safeId}_${stream.itag}_${qualityName}_${extensionFor(stream.mimeType)}';
  }

  Future<Directory> _resolveDirectory() async {
    final override = _directoryOverride;
    if (override != null) {
      await override.create(recursive: true);
      return override;
    }
    return _directoryFuture ??= _prepareDirectory();
  }

  Future<Directory> _prepareDirectory() async {
    Directory? base;
    try {
      base = await getApplicationCacheDirectory();
    } catch (_) {
      base = null;
    }
    base ??= await getTemporaryDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}stream_cache');
    await dir.create(recursive: true);
    return dir;
  }

  /// Returns the cached file for [stream], downloading it first when needed.
  Future<File> ensureCached({
    required String key,
    required ResolvedStream stream,
    StreamCacheRefresh? refresh,
    StreamCacheCancelCheck? isCancelled,
    void Function(int received, int total)? onProgress,
  }) async {
    final dir = await _resolveDirectory();
    final safeKey = key.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    final target = File(
      '${dir.path}${Platform.pathSeparator}$safeKey.${extensionFor(stream.mimeType)}',
    );
    if (await _isUsable(target, stream.contentLength)) return target;

    final running = _inflight[safeKey];
    if (running != null) return running;

    final token = '${DateTime.now().microsecondsSinceEpoch}_${_random.nextInt(1 << 30)}';
    final part = File('${dir.path}${Platform.pathSeparator}.$safeKey.$token.part');
    late final Future<File> future;
    future = _downloadToFile(
      target: target,
      part: part,
      initial: stream,
      refresh: refresh,
      isCancelled: isCancelled,
      onProgress: onProgress,
    ).then((file) {
      unawaited(_prune(dir));
      return file;
    }).whenComplete(() {
      if (identical(_inflight[safeKey], future)) _inflight.remove(safeKey);
    });
    _inflight[safeKey] = future;
    return future;
  }

  /// Downloads [initial] directly to [target] (using [part] as a temporary
  /// file) with the same retry, resume, range-mode fallback and URL refresh
  /// logic used by the playback cache. Intended for offline downloads.
  Future<File> downloadToFile({
    required File target,
    required File part,
    required ResolvedStream initial,
    StreamCacheRefresh? refresh,
    StreamCacheCancelCheck? isCancelled,
    void Function(int received, int total)? onProgress,
  }) {
    return _downloadToFile(
      target: target,
      part: part,
      initial: initial,
      refresh: refresh,
      isCancelled: isCancelled,
      onProgress: onProgress,
    );
  }

  Future<bool> _isUsable(File file, int expectedSize) async {
    try {
      if (!await file.exists()) return false;
      final length = await file.length();
      if (length <= 0) return false;
      if (expectedSize > 0 && length != expectedSize) return false;
      return true;
    } catch (_) {
      return false;
    }
  }

  void _checkCancelled(StreamCacheCancelCheck? isCancelled) {
    if (isCancelled?.call() ?? false) throw const StreamCacheCancelled();
  }

  Future<File> _downloadToFile({
    required File target,
    required File part,
    required ResolvedStream initial,
    StreamCacheRefresh? refresh,
    StreamCacheCancelCheck? isCancelled,
    void Function(int received, int total)? onProgress,
  }) async {
    IOSink? sink;
    var uri = Uri.parse(initial.url);
    var total = initial.contentLength > 0 ? initial.contentLength : 0;
    var received = 0;
    var failures = 0;
    // 0 = bounded Range, 1 = open-ended Range from offset, 2 = plain GET.
    // Some googlevideo URLs reject later bounded ranges with 403 even though
    // the same URL works with an open-ended/plain request (and vice versa).
    var requestMode = 0;

    try {
      sink = part.openWrite();
      while (total <= 0 || received < total) {
        _checkCancelled(isCancelled);
        final before = received;
        final requestedEnd = received + _chunkSize - 1;
        final end = total > 0 ? min(requestedEnd, total - 1) : requestedEnd;
        final requestedBytes = switch (requestMode) {
          0 => end - received + 1,
          1 => total > 0 ? total - received : 1 << 40,
          _ => total > 0 ? total : 1 << 40,
        };
        var streamFinished = false;
        var isFullResponse = false;

        try {
          final request = http.Request('GET', uri)
            ..headers['User-Agent'] = kVisionUserAgent;
          if (requestMode == 0) {
            request.headers['Range'] = 'bytes=$received-$end';
          } else if (requestMode == 1) {
            request.headers['Range'] = 'bytes=$received-';
          }
          final response = await _client.send(request).timeout(const Duration(seconds: 15));
          final status = response.statusCode;

          if (status == HttpStatus.requestedRangeNotSatisfiable && received > 0) {
            final contentRange = response.headers['content-range'];
            unawaited(response.stream.drain<void>().catchError((_) {}));
            final match = contentRange == null
                ? null
                : RegExp(r'bytes \*/(\d+)').firstMatch(contentRange);
            final known = match == null ? null : int.tryParse(match.group(1)!);
            if ((known != null && known == received) || total <= 0) {
              total = received;
              break;
            }
            throw const StreamCacheException('Akış sunucusu isteği reddetti (416).');
          }

          if (status != HttpStatus.ok && status != HttpStatus.partialContent) {
            unawaited(response.stream.drain<void>().catchError((_) {}));
            final retryable = status == HttpStatus.forbidden ||
                status == HttpStatus.requestTimeout ||
                status == HttpStatus.tooManyRequests ||
                status >= 500;
            throw StreamCacheException(
              'Akış sunucusu isteği reddetti ($status).',
              retryable: retryable,
            );
          }

          if (status == HttpStatus.partialContent) {
            final contentRange = response.headers['content-range'];
            final match = contentRange == null
                ? null
                : RegExp(r'bytes (\d+)-\d+/(\d+)').firstMatch(contentRange);
            if (match != null) {
              final start = int.tryParse(match.group(1)!);
              final known = int.tryParse(match.group(2)!);
              if (start != null && start != received) {
                unawaited(response.stream.drain<void>().catchError((_) {}));
                throw const StreamCacheException('Akış sunucusu beklenen aralığı döndürmedi.');
              }
              if (known != null && known > 0) total = known;
            }
          }

          isFullResponse = status == HttpStatus.ok;
          final skip = isFullResponse ? received : 0;
          final remaining = total > 0 ? total - received : 1 << 40;
          final maxTake = isFullResponse ? remaining : min(remaining, requestedBytes);
          var skipLeft = skip;
          var got = 0;

          await for (final piece in response.stream.timeout(const Duration(seconds: 25))) {
            _checkCancelled(isCancelled);
            if (got >= maxTake) break;
            var chunk = piece;
            if (skipLeft > 0) {
              if (chunk.length <= skipLeft) {
                skipLeft -= chunk.length;
                continue;
              }
              chunk = chunk.sublist(skipLeft);
              skipLeft = 0;
            }
            final take = min(chunk.length, maxTake - got);
            sink.add(take == chunk.length ? chunk : chunk.sublist(0, take));
            got += take;
            received += take;
            onProgress?.call(received, total);
          }
          streamFinished = true;
        } on StreamCacheCancelled {
          rethrow;
        } on StreamCacheException catch (error) {
          if (!error.retryable) rethrow;
          // Retry with another request mode / fresh URL below.
        } catch (_) {
          // Partial bytes written before the error are kept; the next iteration
          // resumes from the new offset instead of restarting the whole track.
        }

        try {
          await sink.flush();
        } catch (_) {}

        if (received > before) {
          failures = 0;
        }

        if (total > 0 && received >= total) break;
        if (streamFinished && isFullResponse && total <= 0) {
          total = received;
          break;
        }
        if (streamFinished &&
            !isFullResponse &&
            total <= 0 &&
            received - before < requestedBytes) {
          // Unknown total and the server returned a shorter range than asked:
          // this is the end of the file.
          total = received;
          break;
        }
        if (received > before) continue;

        failures++;
        if (failures > _maxFailuresWithoutProgress) {
          throw const StreamCacheException('Parça akışı indirilemedi. Bağlantını kontrol et.');
        }
        requestMode = (requestMode + 1) % 3;
        if (failures % 2 == 0 && refresh != null) {
          try {
            final fresh = await refresh();
            if (fresh.url.isNotEmpty) {
              uri = Uri.parse(fresh.url);
              if (total <= 0 && fresh.contentLength > 0) total = fresh.contentLength;
            }
          } catch (_) {
            // Keep trying the current URL below.
          }
        }
        await Future<void>.delayed(
          Duration(milliseconds: min(250 * failures, 2000)),
        );
      }

      _checkCancelled(isCancelled);
      await sink.flush();
      await sink.close();
      sink = null;
      final written = await part.length();
      if (written <= 0 || written != received) {
        throw const StreamCacheException('Parça akışı indirilemedi. Bağlantını kontrol et.');
      }
      if (total > 0 && received < total) {
        throw const StreamCacheException('Parça indirmesi tamamlanamadı.');
      }
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
      return target;
    } catch (error) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (await part.exists()) await part.delete();
      } catch (_) {}
      if (error is StreamCacheCancelled) rethrow;
      if (error is StreamCacheException) rethrow;
      throw const StreamCacheException('Parça akışı indirilemedi. Bağlantını kontrol et.');
    }
  }

  Future<void> _prune(Directory dir) async {
    try {
      final entries = <(File, int, DateTime)>[];
      var totalBytes = 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File || entity.path.endsWith('.part')) continue;
        try {
          final stat = await entity.stat();
          totalBytes += stat.size;
          entries.add((entity, stat.size, stat.modified));
        } catch (_) {}
      }
      if (totalBytes <= _maxCacheBytes) return;
      entries.sort((a, b) => a.$3.compareTo(b.$3));
      for (final entry in entries) {
        if (totalBytes <= _maxCacheBytes) break;
        try {
          await entry.$1.delete();
          totalBytes -= entry.$2;
        } catch (_) {}
      }
    } catch (_) {
      // Cache pruning is best effort.
    }
  }
}
