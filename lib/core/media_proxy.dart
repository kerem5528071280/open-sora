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
  ChunkedMediaProxy._();

  static final ChunkedMediaProxy instance = ChunkedMediaProxy._();

  /// Size of each upstream Range request. googlevideo rejects ranges of
  /// 1 MB or more on restricted URLs, so stay just under that.
  static const int _chunkSize = 1000000;

  final http.Client _client = http.Client();
  final Map<String, ResolvedStream> _streams = {};
  final Random _random = Random.secure();

  Future<HttpServer>? _starting;

  /// Registers [stream] and returns a loopback URL the player can open.
  Future<Uri> serve(ResolvedStream stream) async {
    final server = await (_starting ??= _start());
    final token = _newToken();
    _streams[token] = stream;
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
    server.listen(
      (request) {
        unawaited(_handle(request));
      },
      onError: (Object _, StackTrace __) {},
    );
    return server;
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
      final stream = token == null ? null : _streams[token];
      if (stream == null) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      await _serve(request, stream);
    } catch (_) {
      try {
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> _serve(HttpRequest request, ResolvedStream stream) async {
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
    unawaited(response.done.then((_) {
      clientClosed = true;
    }, onError: (Object _) {
      clientClosed = true;
    }));

    final uri = Uri.parse(stream.url);
    var pos = start;
    try {
      while ((end < 0 || pos <= end) && !clientClosed) {
        final chunkEnd = end < 0 ? pos + _chunkSize - 1 : min(end, pos + _chunkSize - 1);
        final upstream = http.Request('GET', uri)
          ..headers['User-Agent'] = kVisionUserAgent
          ..headers['Range'] = 'bytes=$pos-$chunkEnd';
        final http.StreamedResponse up;
        try {
          up = await _client.send(upstream).timeout(const Duration(seconds: 20));
        } catch (_) {
          break;
        }
        if (up.statusCode != HttpStatus.ok && up.statusCode != HttpStatus.partialContent) {
          // Drain and stop; the player will see a truncated stream and retry.
          unawaited(up.stream.drain<void>().catchError((_) {}));
          break;
        }
        final limit = chunkEnd - pos + 1;
        var written = 0;
        try {
          await for (final piece in up.stream) {
            if (clientClosed || written >= limit) break;
            final take = min(piece.length, limit - written);
            response.add(take == piece.length ? piece : piece.sublist(0, take));
            written += take;
            await response.flush();
          }
        } catch (_) {
          break;
        }
        if (written <= 0) break;
        pos += written;
        if (end < 0) {
          // Unknown total: figure out the real size from the upstream
          // Content-Range header, if present.
          final cr = up.headers['content-range'];
          final m = cr == null ? null : RegExp(r'bytes \d+-\d+/(\d+)').firstMatch(cr);
          final known = m == null ? null : int.tryParse(m.group(1)!);
          if (known != null && known > 0) {
            end = known - 1;
            if (pos > end) break;
          } else if (written < limit) {
            // Upstream sent fewer bytes than asked: we reached EOF.
            break;
          }
        }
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

class _ByteRange {
  const _ByteRange(this.start, this.end);

  final int start;
  final int end;
}
