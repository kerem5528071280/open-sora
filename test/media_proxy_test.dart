import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opensora/core/media_proxy.dart';
import 'package:opensora/core/stream_resolver.dart';

Uint8List _bytes(int length) => Uint8List.fromList(List.generate(length, (i) => (i * 37 + 11) % 256));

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

Future<Uint8List> _read(HttpClient client, Uri uri, {String? range}) async {
  final req = await client.getUrl(uri);
  if (range != null) req.headers.set(HttpHeaders.rangeHeader, range);
  final res = await req.close();
  expect(res.statusCode, anyOf(200, 206));
  final builder = BytesBuilder(copy: false);
  await for (final chunk in res) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}

void main() {
  test('streams across multiple upstream chunks without truncating at one chunk', () async {
    final remote = _bytes(250);
    final ranges = <String>[];
    final proxy = ChunkedMediaProxy(
      chunkSize: 100,
      client: MockClient((request) async {
        final range = request.headers['range'];
        if (range != null) ranges.add(range);
        return _rangeResponse(remote, range);
      }),
    );
    addTearDown(proxy.close);
    final uri = await proxy.serve(ResolvedStream(
      url: 'https://example.test/audio.webm',
      isLocal: false,
      mimeType: 'audio/webm',
      contentLength: remote.length,
    ));
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final received = await _read(client, uri, range: 'bytes=0-');
    expect(received, remote);
    expect(ranges, ['bytes=0-99', 'bytes=100-199', 'bytes=200-249']);
  });

  test('refreshes the resolved URL when later byte ranges keep returning 403', () async {
    final remote = _bytes(260);
    var refreshCalls = 0;
    final proxy = ChunkedMediaProxy(
      chunkSize: 100,
      client: MockClient((request) async {
        final range = request.headers['range']!;
        final start = int.tryParse(RegExp(r'^bytes=(\d+)-').firstMatch(range)?.group(1) ?? '0') ?? 0;
        if (request.url.host == 'stale.test' && start >= 100) {
          return http.Response('forbidden', 403);
        }
        return _rangeResponse(remote, range);
      }),
    );
    addTearDown(proxy.close);
    final uri = await proxy.serve(
      ResolvedStream(
        url: 'https://stale.test/audio.webm',
        isLocal: false,
        mimeType: 'audio/webm',
        contentLength: remote.length,
      ),
      refresh: () async {
        refreshCalls++;
        return ResolvedStream(
          url: 'https://fresh.test/audio.webm',
          isLocal: false,
          mimeType: 'audio/webm',
          contentLength: remote.length,
        );
      },
    );
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final received = await _read(client, uri, range: 'bytes=0-');
    expect(received, remote);
    expect(refreshCalls, greaterThanOrEqualTo(1));
  });

  test('retries a transient 403 on a later chunk and supports seek ranges', () async {
    final remote = _bytes(260);
    var failedOnce = false;
    final ranges = <String>[];
    final proxy = ChunkedMediaProxy(
      chunkSize: 100,
      client: MockClient((request) async {
        final range = request.headers['range']!;
        ranges.add(range);
        if (range == 'bytes=100-199' && !failedOnce) {
          failedOnce = true;
          return http.Response('forbidden', 403);
        }
        return _rangeResponse(remote, range);
      }),
    );
    addTearDown(proxy.close);
    final uri = await proxy.serve(ResolvedStream(
      url: 'https://example.test/audio.webm',
      isLocal: false,
      mimeType: 'audio/webm',
      contentLength: remote.length,
    ));
    final client = HttpClient();
    addTearDown(() => client.close(force: true));

    final full = await _read(client, uri, range: 'bytes=0-');
    expect(full, remote);
    expect(ranges.where((r) => r == 'bytes=100-199').length, 2);

    final tail = await _read(client, uri, range: 'bytes=60-159');
    expect(tail, remote.sublist(60, 160));
  });
}
