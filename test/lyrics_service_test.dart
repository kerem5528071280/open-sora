import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opensora/core/lyrics.dart';
import 'package:opensora/core/lyrics_service.dart';
import 'package:opensora/core/models.dart';
import 'package:opensora/core/music_api.dart';

http.Response _json(Object body, {int status = 200}) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  const track = Track(
    videoId: 'WQvqf1lLQws',
    title: 'Sebebi Yar',
    artists: [ArtistRef(name: 'BLOK3')],
  );

  group('parseLiriqoPrimary', () {
    test('parses word timings, provider label and strips credits', () {
      final result = parseLiriqoPrimary({
        'provider': 'qq_portato',
        'syncLevel': 'word',
        'timed': [
          {
            'id': 0,
            'text': 'Lyrics by：Hakan Aydın',
            'start': 935,
            'end': 1591,
            'words': [
              {'text': 'Lyrics ', 'start': 935, 'end': 1095},
              {'text': 'by：', 'start': 1095, 'end': 1255},
            ],
          },
          {
            'id': 2,
            'text': "Dalıyo' gözlerim",
            'start': 2343,
            'end': 3431,
            'words': [
              {'text': "Dalıyo' ", 'start': 2343, 'end': 2900},
              {'text': 'gözlerim', 'start': 2900, 'end': 3431},
            ],
          },
        ],
      });
      expect(result, isNotNull);
      expect(result!.source, 'LiriQo • QQ Music');
      expect(result.lines.length, 1);
      expect(result.lines.first.text, "Dalıyo' gözlerim");
      expect(result.lines.first.words.length, 2);
      expect(result.syncLevel, LyricsSyncLevel.word);
      expect(result.isSynced, isTrue);
    });

    test('restores spaces when tokens carry none (Apple Music word/syllable timing)', () {
      final result = parseLiriqoPrimary({
        'provider': 'apple_music_liriqo',
        'timed': [
          {
            'id': 0,
            'text': "I can't see clearly",
            'start': 1000,
            'end': 4000,
            'words': [
              {'text': 'I', 'start': 1000, 'end': 1300},
              {'text': "can't", 'start': 1300, 'end': 1800},
              {'text': 'see', 'start': 1800, 'end': 2500},
              {'text': 'clearly', 'start': 2500, 'end': 4000},
            ],
          },
          {
            'id': 1,
            'text': 'Hello world',
            'start': 5000,
            'end': 8000,
            'words': [
              {'text': 'Hel', 'start': 5000, 'end': 5400},
              {'text': 'lo', 'start': 5400, 'end': 5800},
              {'text': 'world', 'start': 5800, 'end': 8000},
            ],
          },
        ],
      });
      expect(result, isNotNull);
      expect(result!.lines.first.words.map((w) => w.text).join(), "I can't see clearly");
      expect(result.lines.first.words.first.text, 'I');
      expect(result.lines.first.words[1].text, " can't");
      expect(result.lines[1].words.map((w) => w.text).join(), 'Hello world');
      expect(result.lines[1].words.first.text, 'Hel');
      expect(result.syncLevel, LyricsSyncLevel.syllable);
    });

    test('falls back to line timing when words are absent and skips instrumental breaks with time', () {
      final result = parseLiriqoPrimary({
        'provider': 'ytm_line',
        'timed': [
          {'id': 0, 'text': 'First line', 'start': 1000, 'end': 3000},
          {'id': 1, 'text': 'Second line', 'start': 4000, 'end': 6000},
        ],
      });
      expect(result!.source, 'LiriQo • YouTube Music');
      expect(result.syncLevel, LyricsSyncLevel.line);
      expect(result.lines.length, 2);
      expect(result.lines.last.endTime, 6000);
    });
  });

  group('LyricsService.watchLyrics', () {
    test('emits line-synced lyrics first and upgrades to word sync', () async {
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        if (request.url.host == 'lrclib.net') {
          return _json({
            'syncedLyrics': '[00:01.00]First line\n[00:04.00]Second line',
            'plainLyrics': 'First line\nSecond line',
          });
        }
        if (request.url.host == 'api.liriqo-alfarrizi.my.id') {
          await Future<void>.delayed(const Duration(milliseconds: 40));
          return _json({
            'primary': {
              'provider': 'qq_portato',
              'timed': [
                {
                  'id': 0,
                  'text': 'First line',
                  'start': 1000,
                  'end': 3000,
                  'words': [
                    {'text': 'First ', 'start': 1000, 'end': 1600},
                    {'text': 'line', 'start': 1600, 'end': 3000},
                  ],
                },
              ],
            },
          });
        }
        return http.Response('not found', 404);
      });
      final service = LyricsService(api: MusicApi(hl: 'tr', gl: 'TR'), httpClient: client, useYoutubeFallback: false);

      final events = await service.watchLyrics(track).toList();
      expect(events.length, 2);
      expect(events.first!.source, 'LRCLIB');
      expect(events.first!.syncLevel, LyricsSyncLevel.line);
      expect(events.last!.source, 'LiriQo • QQ Music');
      expect(events.last!.syncLevel, LyricsSyncLevel.word);
      expect(requests, 2);

      // Cached word-level result is served immediately without network calls.
      final cachedEvents = await service.watchLyrics(track).toList();
      expect(cachedEvents.length, 1);
      expect(cachedEvents.single!.syncLevel, LyricsSyncLevel.word);
      expect(requests, 2);
    });

    test('concurrent listeners share one request and both receive partial + upgrade', () async {
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        if (request.url.host == 'lrclib.net') {
          return _json({
            'syncedLyrics': '[00:01.00]First line\n[00:04.00]Second line',
          });
        }
        if (request.url.host == 'api.liriqo-alfarrizi.my.id') {
          await Future<void>.delayed(const Duration(milliseconds: 40));
          return _json({
            'primary': {
              'provider': 'qq_portato',
              'timed': [
                {
                  'id': 0,
                  'text': 'First line',
                  'start': 1000,
                  'end': 3000,
                  'words': [
                    {'text': 'First ', 'start': 1000, 'end': 1600},
                    {'text': 'line', 'start': 1600, 'end': 3000},
                  ],
                },
              ],
            },
          });
        }
        return http.Response('not found', 404);
      });
      final service = LyricsService(api: MusicApi(hl: 'tr', gl: 'TR'), httpClient: client, useYoutubeFallback: false);

      final first = service.watchLyrics(track).toList();
      final second = service.watchLyrics(track).toList();
      final results = await Future.wait([first, second]);
      for (final events in results) {
        expect(events.first!.syncLevel, LyricsSyncLevel.line);
        expect(events.last!.syncLevel, LyricsSyncLevel.word);
        expect(events.last!.source, 'LiriQo • QQ Music');
      }
      expect(requests, 2);
    });

    test('emits null when every source fails', () async {
      final client = MockClient((request) async => http.Response('no', 404));
      final service = LyricsService(api: MusicApi(hl: 'tr', gl: 'TR'), httpClient: client, useYoutubeFallback: false);
      final events = await service.watchLyrics(track).toList();
      expect(events, [null]);
    });
  });
}
