import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opensora/core/stream_cache.dart';
import 'package:opensora/core/stream_resolver.dart';

Uint8List _bytes(int length) =>
    Uint8List.fromList(List.generate(length, (i) => (i * 31 + 7) % 256));

http.Response _rangeResponse(Uint8List all, String? rangeHeader) {
  if (rangeHeader == null) {
    return http.Response.bytes(all, 200, headers: {
      'content-length': '${all.length}',
      'content-type': 'audio/webm',
    });
  }
  final m = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(rangeHeader);
  if (m == null) return http.Response('bad range', 400);
  final start = int.parse(m.group(1)!);
  final end = m.group(2)!.isEmpty ? all.length - 1 : int.parse(m.group(2)!);
  if (start >= all.length || start > end) return http.Response('', 416);
  final cappedEnd = end >= all.length ? all.length - 1 : end;
  final slice = all.sublist(start, cappedEnd + 1);
  return http.Response.bytes(slice, 206, headers: {
    'content-range': 'bytes $start-$cappedEnd/${all.length}',
    'content-length': '${slice.length}',
    'content-type': 'audio/webm',
  });
}

ResolvedStream _stream(String url, int length) => ResolvedStream(
      url: url,
      isLocal: false,
      mimeType: 'audio/webm',
      contentLength: length,
    );

class _TruncatingClient extends http.BaseClient {
  _TruncatingClient(this.remote);

  final Uint8List remote;
  bool _failFirst = true;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final range = request.headers['range'];
    final m = RegExp(r'^bytes=(\d+)-(\d+)$').firstMatch(range ?? '');
    expect(m, isNotNull);
    final start = int.parse(m!.group(1)!);
    var end = int.parse(m.group(2)!);
    if (end >= remote.length) end = remote.length - 1;
    if (start >= remote.length) {
      return http.StreamedResponse(const Stream.empty(), 416);
    }
    final slice = remote.sublist(start, end + 1);
    final shouldFail = _failFirst;
    if (shouldFail) _failFirst = false;
    final controller = StreamController<List<int>>();
    if (shouldFail && slice.length > 20) {
      // Emit part of the range, then break the connection mid-stream.
      controller.add(slice.sublist(0, 20));
      controller.addError(const HttpException('connection reset'));
      unawaited(controller.close());
    } else {
      controller.add(slice);
      unawaited(controller.close());
    }
    return http.StreamedResponse(
      controller.stream,
      206,
      contentLength: slice.length,
      headers: {
        'content-range': 'bytes $start-$end/${remote.length}',
        'content-length': '${slice.length}',
        'content-type': 'audio/webm',
      },
    );
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('opensora_cache_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('downloads a full track in bounded chunks and reuses the cached file', () async {
    final remote = _bytes(2300);
    final ranges = <String>[];
    final client = MockClient((request) async {
      final range = request.headers['range'];
      if (range != null) ranges.add(range);
      return _rangeResponse(remote, range);
    });
    final cache = StreamCache(client: client, directory: tempDir, chunkSize: 1000);
    final stream = _stream('https://example.test/audio.webm', remote.length);

    final file = await cache.ensureCached(key: 'track_1_251_high_webm', stream: stream);

    expect(await file.readAsBytes(), remote);
    expect(ranges, ['bytes=0-999', 'bytes=1000-1999', 'bytes=2000-2299']);

    // Second call must come from disk without hitting the network.
    final rangesBefore = ranges.length;
    final cached = await cache.ensureCached(key: 'track_1_251_high_webm', stream: stream);
    expect(cached.path, file.path);
    expect(ranges.length, rangesBefore);
  });

  test('learns the total size from Content-Range when contentLength is unknown', () async {
    final remote = _bytes(1700);
    final client = MockClient((request) async => _rangeResponse(remote, request.headers['range']));
    final cache = StreamCache(client: client, directory: tempDir, chunkSize: 500);
    final stream = _stream('https://example.test/audio.webm', 0);

    final file = await cache.ensureCached(key: 'unknown_size', stream: stream);

    expect(await file.readAsBytes(), remote);
  });

  test('resumes from the last written byte after a mid-stream connection error', () async {
    final remote = _bytes(1200);
    final client = _TruncatingClient(remote);
    final cache = StreamCache(client: client, directory: tempDir, chunkSize: 1000);
    final stream = _stream('https://example.test/audio.webm', remote.length);

    final file = await cache.ensureCached(key: 'interrupted', stream: stream);

    expect(await file.readAsBytes(), remote);
  });

  test('retries transient 403 and refreshes a stale stream URL', () async {
    final remote = _bytes(1600);
    var refreshCalls = 0;
    final client = MockClient((request) async {
      final range = request.headers['range']!;
      final start = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
      if (request.url.host == 'stale.test' && start >= 1000) {
        return http.Response('forbidden', 403);
      }
      return _rangeResponse(remote, range);
    });
    final cache = StreamCache(client: client, directory: tempDir, chunkSize: 1000);
    final stale = _stream('https://stale.test/audio.webm', remote.length);

    final file = await cache.ensureCached(
      key: 'stale_url',
      stream: stale,
      refresh: () async {
        refreshCalls++;
        return _stream('https://fresh.test/audio.webm', remote.length);
      },
    );

    expect(await file.readAsBytes(), remote);
    expect(refreshCalls, greaterThanOrEqualTo(1));
  });

  test('falls back to open-ended/plain GET when later bounded ranges return 403', () async {
    final remote = _bytes(2200);
    final client = MockClient((request) async {
      final range = request.headers['range'];
      if (range != null) {
        final m = RegExp(r'^bytes=(\d+)-(\d+)$').firstMatch(range);
        if (m != null && int.parse(m.group(1)!) >= 1000) {
          return http.Response('forbidden', 403);
        }
        if (range.endsWith('-')) {
          final start = int.parse(RegExp(r'^bytes=(\d+)-$').firstMatch(range)!.group(1)!);
          final slice = remote.sublist(start);
          return http.Response.bytes(slice, 206, headers: {
            'content-range': 'bytes $start-${remote.length - 1}/${remote.length}',
            'content-length': '${slice.length}',
            'content-type': 'audio/webm',
          });
        }
      }
      return _rangeResponse(remote, range);
    });
    final cache = StreamCache(client: client, directory: tempDir, chunkSize: 1000);
    final stream = _stream('https://example.test/audio.webm', remote.length);

    final file = await cache.ensureCached(key: 'fallback_modes', stream: stream);

    expect(await file.readAsBytes(), remote);
  });

  test('falls back to a plain GET when open-ended ranges are also rejected', () async {
    final remote = _bytes(2300);
    final client = MockClient((request) async {
      if (request.headers.containsKey('range')) {
        final range = request.headers['range']!;
        if (!range.startsWith('bytes=0-') || range == 'bytes=0-') {
          return http.Response('forbidden', 403);
        }
      }
      return _rangeResponse(remote, null); // plain GET -> 200 full body
    });
    final cache = StreamCache(client: client, directory: tempDir, chunkSize: 1000);
    final stream = _stream('https://example.test/audio.webm', remote.length);

    final file = await cache.ensureCached(key: 'plain_fallback', stream: stream);

    expect(await file.readAsBytes(), remote);
  });

  test('supports a server that ignores Range and returns 200 for the whole file', () async {
    final remote = _bytes(1500);
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      return _rangeResponse(remote, null); // ignore range, full body
    });
    final cache = StreamCache(client: client, directory: tempDir, chunkSize: 600);
    final stream = _stream('https://example.test/audio.webm', remote.length);

    final file = await cache.ensureCached(key: 'ignore_range', stream: stream);

    expect(await file.readAsBytes(), remote);
    expect(requests, 1);
  });

  test('downloadToFile writes an explicit target for offline downloads', () async {
    final remote = _bytes(1800);
    final client = MockClient((request) async => _rangeResponse(remote, request.headers['range']));
    final cache = StreamCache(client: client, directory: tempDir, chunkSize: 800);
    final target = File('${tempDir.path}/track.m4a');
    final part = File('${tempDir.path}/.track.m4a.part');

    final file = await cache.downloadToFile(
      target: target,
      part: part,
      initial: _stream('https://example.test/audio.webm', remote.length),
    );

    expect(file.path, target.path);
    expect(await file.readAsBytes(), remote);
    expect(await part.exists(), isFalse);
  });

  test('cancellation removes the partial file', () async {
    final remote = _bytes(5000);
    final client = MockClient((request) async => _rangeResponse(remote, request.headers['range']));
    final cache = StreamCache(client: client, directory: tempDir, chunkSize: 1000);
    var received = 0;
    final stream = _stream('https://example.test/audio.webm', remote.length);

    await expectLater(
      cache.ensureCached(
        key: 'cancelled',
        stream: stream,
        isCancelled: () => received >= 1000,
        onProgress: (value, _) => received = value,
      ),
      throwsA(isA<StreamCacheCancelled>()),
    );

    final leftovers = await tempDir
        .list()
        .where((e) => e.path.endsWith('.part') || e.path.endsWith('.webm'))
        .toList();
    expect(leftovers, isEmpty);
  });
}
