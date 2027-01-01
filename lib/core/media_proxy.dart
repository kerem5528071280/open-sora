import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../core/music_api.dart';
import 'stream_resolver.dart';

/// Serves remote audio to the local player through a loopback HTTP server.
///
/// googlevideo often rejects open-ended Range requests (`Range: bytes=0-`) and
/// plain GETs with HTTP 403, while bounded ranges (up to ~1 MB) keep working.
/// Native players (libmpv, ExoPlayer) always start with an open-ended request,
/// so this proxy turns each player request into a series of small bounded
/// upstream requests and streams the bytes back as one continuous response.
class ChunkedMediaProxy {
  ChunkedMediaProxy({http.Client? client, int chunkSize = 1000000})
      : _client = client ?? http.Client(),
        _chunkSize = chunkSize;

  static final ChunkedMediaProxy instance = ChunkedMediaProxy();

  /// Size of each upstream Range request. googlevideo rejects ranges of
  /// 1 MB or more on restricted URLs, so stay just under that by default.
  final int _chunkSize;

  final http.Client _client;
  final Map<String, _ServedStream> _streams = {};
  final Random _random = Random.secure();

  Future<HttpServer>? _starting;
  HttpServer? _server;

  /// Registers [stream] and returns a loopback URL the player can open.
  ///
  /// [refresh] can re-resolve the track to a fresh googlevideo URL when an
  /// upstream range request keeps failing midway through playback.
  Future<Uri> serve(ResolvedStream stream, {Future<ResolvedStream> Function()? refresh}) async {
    final server = await (_starting ??= _start());
    final token = _newToken();
    _streams[token] = _ServedStream(stream, refresh);
    if (_streams.length > 512) {
      _streams.remove(_streams.keys.first);
    }
    final ext = stream.mimeType.contains('webm')
        ? 'webm'
        : stream.mimeType.contains('mp4')
            ? 'm4a'
            : 'bin';
    return Uri(scheme: 'http', host: '127.0.0.1', port: server.port, path: '/m/$token.$ext');
  }

  String _newToken() {
    final buffer = StringBuffer();
    for (var i = 0; i < 24; i++) {
      buffer.write(_random.nextInt(16).toRadixString(16));
    }
    return buffer.toString();
  }

  Future<HttpServer> _start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen(
      (request) {
        unawaited(_handle(request));
      },
      onError: (Object _, StackTrace __) {},
    );
    return server;
  }

  /// Stops the loopback server (used by tests and when resetting the proxy).
  Future<void> close() async {
    final server = _server;
    _server = null;
    _starting = null;
    if (server != null) await server.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    try {
      if (request.method != 'GET' && request.method != 'HEAD') {
        request.response.statusCode = HttpStatus.methodNotAllowed;
        await request.response.close();
        return;
      }
      final segments = request.uri.pathSegments;
      String? token;
      if (segments.length == 2 && segments[0] == 'm') {
        final name = segments[1];
        final dot = name.indexOf('.');
        token = dot < 0 ? name : name.substring(0, dot);
      }
      final entry = token == null ? null : _streams[token];
      if (entry == null) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      await _serve(request, entry);
    } catch (_) {
      try {
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> _serve(HttpRequest request, _ServedStream entry) async {
    final stream = entry.stream;
    final response = request.response;
    var total = stream.contentLength;
    if (total <= 0) {
      total = await _probeTotal(stream.url);
    }

    final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
    final parsed = _parseRange(rangeHeader, total);
    if (parsed == null && rangeHeader != null && total > 0) {
      // Unsupported/odd range syntax: ignore it and serve the whole file.
    }
    int start;
    int end;
    if (parsed != null) {
      start = parsed.start;
      if (total > 0) {
        end = min(parsed.end < 0 ? total - 1 : parsed.end, total - 1);
      } else {
        end = parsed.end;
      }
    } else {
      start = 0;
      end = total > 0 ? total - 1 : -1;
    }
    if (total > 0 && (start >= total || (end >= 0 && end < start))) {
      response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
      await response.close();
      return;
    }

    final partial = parsed != null;
    response.statusCode = partial ? HttpStatus.partialContent : HttpStatus.ok;
    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    response.headers.set(
      HttpHeaders.contentTypeHeader,
      stream.mimeType.isEmpty ? 'application/octet-stream' : stream.mimeType,
    );
    if (total > 0) {
      final length = end - start + 1;
      response.headers.set(HttpHeaders.contentLengthHeader, '$length');
      if (partial) {
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$total');
      }
    } else if (end >= 0) {
      response.headers.set(HttpHeaders.contentLengthHeader, '${end - start + 1}');
      if (partial) {
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/*');
      }
    }
    if (request.method == 'HEAD') {
      await response.close();
      return;
    }

    response.bufferOutput = false;
    var clientClosed = false;

    var uri = Uri.parse(stream.url);
    var pos = start;
    try {
      while ((end < 0 || pos <= end) && !clientClosed) {
        final chunkEnd = end < 0 ? pos + _chunkSize - 1 : min(end, pos + _chunkSize - 1);
        http.StreamedResponse? up;
        var openEnded = false;
        // Try the current URL, then re-resolve a fresh URL if its bounded and
        // open-ended requests both keep failing (googlevideo URLs can start
        // rejecting later byte ranges with 403 after a while).
        for (var cycle = 0; up == null && cycle < 3; cycle++) {
          if (cycle > 0) {
            final refresh = entry.refresh;
            if (refresh == null) break;
            try {
              final fresh = await refresh();
              if (fresh.url.isEmpty) break;
              uri = Uri.parse(fresh.url);
            } catch (_) {
              break;
            }
          }

          // googlevideo occasionally rejects a bounded range with a transient
          // 403/429/5xx. Retry the same range (with a fresh request) rather than
          // closing the player's stream after the first chunk.
          for (var attempt = 0; attempt < 3 && up == null; attempt++) {
            final upstream = http.Request('GET', uri)
              ..headers['User-Agent'] = kVisionUserAgent
              ..headers['Range'] = 'bytes=$pos-$chunkEnd';
            try {
              final candidate = await _client.send(upstream).timeout(const Duration(seconds: 20));
              if (candidate.statusCode == HttpStatus.ok || candidate.statusCode == HttpStatus.partialContent) {
                up = candidate;
                break;
              }
              final status = candidate.statusCode;
              unawaited(candidate.stream.drain<void>().catchError((_) {}));
              if (status != HttpStatus.forbidden &&
                  status != HttpStatus.tooManyRequests &&
                  status < 500) {
                break;
              }
            } catch (_) {
              // Retry transient network errors below.
            }
            if (attempt < 2) {
              await Future<void>.delayed(Duration(milliseconds: 180 * (attempt + 1)));
            }
          }

          if (up == null) {
            // Last resort on this URL: ask for everything from the current
            // offset to EOF.
            for (var attempt = 0; attempt < 2 && up == null; attempt++) {
              final upstream = http.Request('GET', uri)
                ..headers['User-Agent'] = kVisionUserAgent
                ..headers['Range'] = 'bytes=$pos-';
              try {
                final candidate = await _client.send(upstream).timeout(const Duration(seconds: 20));
                if (candidate.statusCode == HttpStatus.ok || candidate.statusCode == HttpStatus.partialContent) {
                  up = candidate;
                  openEnded = true;
                  break;
                }
                unawaited(candidate.stream.drain<void>().catchError((_) {}));
              } catch (_) {}
              if (attempt == 0) {
                await Future<void>.delayed(const Duration(milliseconds: 240));
              }
            }
          }
        }
        if (up == null) break;

        final limit = openEnded
            ? (end >= 0 ? end - pos + 1 : 1 << 60)
            : chunkEnd - pos + 1;
        var written = 0;
        var skip = up.statusCode == HttpStatus.ok ? pos : 0;
        try {
          await for (final piece in up.stream.timeout(const Duration(seconds: 30))) {
            if (clientClosed || written >= limit) break;
            var chunk = piece;
            if (skip > 0) {
              if (chunk.length <= skip) {
                skip -= chunk.length;
                continue;
              }
              chunk = chunk.sublist(skip);
              skip = 0;
            }
            final take = min(chunk.length, limit - written);
            try {
              response.add(take == chunk.length ? chunk : chunk.sublist(0, take));
              await response.flush();
            } catch (_) {
              clientClosed = true;
              break;
            }
            written += take;
          }
        } catch (_) {
          // Upstream stream interrupted or timed out. Keep the bytes already
          // written; the next loop iteration retries from the new offset.
        }
        if (clientClosed || written <= 0) break;
        pos += written;
        if (end < 0) {
          // Unknown total: figure out the real size from the upstream
          // Content-Range header, if present.
          final cr = up.headers['content-range'];
          final m = cr == null ? null : RegExp(r'bytes \d+-\d+/(\d+)').firstMatch(cr);
          final known = m == null ? null : int.tryParse(m.group(1)!);
          if (known != null && known > 0) end = known - 1;
        }
        if (end >= 0 && pos > end) break;
        if (openEnded && written < limit) break;
      }
    } catch (_) {
      // Client went away.
    }
    try {
      await response.close();
    } catch (_) {}
  }

  Future<int> _probeTotal(String url) async {
    try {
      final req = http.Request('GET', Uri.parse(url))
        ..headers['User-Agent'] = kVisionUserAgent
        ..headers['Range'] = 'bytes=0-0';
      final up = await _client.send(req).timeout(const Duration(seconds: 15));
      final cr = up.headers['content-range'];
      unawaited(up.stream.drain<void>().catchError((_) {}));
      final m = cr == null ? null : RegExp(r'bytes \d+-\d+/(\d+)').firstMatch(cr);
      return m == null ? 0 : int.tryParse(m.group(1)!) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  _ByteRange? _parseRange(String? header, int total) {
    if (header == null) return null;
    final m = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header.trim());
    if (m == null) return null;
    final a = m.group(1)!;
    final b = m.group(2)!;
    if (a.isEmpty) {
      final suffix = int.tryParse(b);
      if (suffix == null || suffix <= 0 || total <= 0) return null;
      final start = max(0, total - suffix);
      return _ByteRange(start, total - 1);
    }
    final start = int.tryParse(a);
    if (start == null) return null;
    final end = b.isEmpty ? -1 : int.tryParse(b);
    if (end == null) return null;
    return _ByteRange(start, end);
  }
}

class _ServedStream {
  const _ServedStream(this.stream, this.refresh);

  final ResolvedStream stream;
  final Future<ResolvedStream> Function()? refresh;
}

class _ByteRange {
  const _ByteRange(this.start, this.end);

  final int start;
  final int end;
}
