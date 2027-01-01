import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opensora/core/models.dart';
import 'package:opensora/core/music_api.dart';
import 'package:opensora/data/library_controller.dart';
import 'package:opensora/data/playlist_importer.dart';

Track _track(String id, String title, String artist, {int seconds = 200}) => Track(
      videoId: id,
      title: title,
      artists: [ArtistRef(name: artist)],
      duration: Duration(seconds: seconds),
    );

class _FakeMusicApi extends MusicApi {
  _FakeMusicApi({this.collection, this.pages = const [], this.searchResults = const {}})
      : super(hl: 'tr', gl: 'TR');

  final CollectionResult? collection;
  final List<CollectionPage> pages;
  final Map<String, List<Track>> searchResults;
  final List<String> searchQueries = [];

  @override
  Future<CollectionResult> getCollection(String browseId, {String? params}) async {
    final result = collection;
    if (result == null) throw MusicApiException('not found');
    return result;
  }

  @override
  Future<CollectionPage> getCollectionMore(
    String browseId,
    String continuation, {
    String? params,
    String? albumTitle,
    String? albumBrowseId,
    List<ArtistRef>? artistHint,
  }) async {
    if (pages.isEmpty) return const CollectionPage(tracks: [], continuation: null);
    return pages.removeAt(0);
  }

  @override
  Future<List<MediaEntry>> search(String query, {SearchFilter filter = SearchFilter.songs}) async {
    searchQueries.add(query);
    final lower = query.toLowerCase();
    final tracks = <Track>[];
    for (final entry in searchResults.entries) {
      if (lower.contains(entry.key.toLowerCase())) tracks.addAll(entry.value);
    }
    return [
      for (final t in tracks)
        MediaEntry(
          kind: MediaKind.song,
          id: t.videoId,
          title: t.title,
          thumbnail: t.thumbnail,
          videoId: t.videoId,
          duration: t.duration,
          track: t,
        ),
    ];
  }
}

String _spotifyHtml() {
  final nextData = {
    'props': {
      'pageProps': {
        'state': {
          'data': {
            'entity': {
              'type': 'playlist',
              'name': 'Test Listesi',
              'trackList': [
                {
                  'uri': 'spotify:track:a',
                  'title': 'Blinding Lights',
                  'subtitle': 'The Weeknd',
                  'duration': 200000,
                  'entityType': 'track',
                },
                {
                  'uri': 'spotify:track:b',
                  'title': 'Tamamen Bilinmeyen Parça',
                  'subtitle': 'Hiç Kimse',
                  'duration': 180000,
                  'entityType': 'track',
                },
              ],
            },
          },
        },
      },
    },
  };
  return '<html><body><script id="__NEXT_DATA__" type="application/json">${jsonEncode(nextData)}</script></body></html>';
}

String _linerHtml() {
  return '''
<html><head><title>Liner test</title></head><body>
<h1 class="title">Liner Karışık &amp; Güzel</h1>
<ol class="tracks">
<li><a class="row" href="liner://track?id=C0ruAy8TpPo"><span class="n">1</span><img class="thumb" src="https://covers.tryliner.fun/a.jpg" alt="" width="40" height="40"><span><span class="name">Let You Break My Heart Again</span><span class="by">Laufey, Philharmonia Orchestra</span></span><span class="dur">4:30</span></a></li>
<li><a class="row" href="liner://track?id=sc%3A123"><span class="n">2</span><img class="thumb" src="https://covers.tryliner.fun/b.jpg" alt="" width="40" height="40"><span><span class="name">Yabancı Şarkı</span><span class="by">Bilinmeyen Sanatçı</span></span><span class="dur">3:05</span></a></li>
</ol></body></html>
''';
}

void main() {
  group('parsePlaylistLink', () {
    test('parses Spotify URLs, URIs and share text', () {
      expect(parsePlaylistLink('https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc')?.source, PlaylistImportSource.spotify);
      expect(parsePlaylistLink('https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc')?.id, '37i9dQZF1DXcBWIGoYBM5M');
      expect(parsePlaylistLink('https://open.spotify.com/intl-tr/playlist/37i9dQZF1DXcBWIGoYBM5M')?.id, '37i9dQZF1DXcBWIGoYBM5M');
      expect(parsePlaylistLink('https://open.spotify.com/embed/playlist/37i9dQZF1DXcBWIGoYBM5M')?.id, '37i9dQZF1DXcBWIGoYBM5M');
      expect(parsePlaylistLink('spotify:playlist:37i9dQZF1DXcBWIGoYBM5M')?.source, PlaylistImportSource.spotify);
      expect(parsePlaylistLink('Dinle: https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=x')?.id, '37i9dQZF1DXcBWIGoYBM5M');
    });

    test('parses YouTube Music / YouTube playlist URLs and raw ids', () {
      final a = parsePlaylistLink('https://music.youtube.com/playlist?list=PL1234567890abcdef&si=xyz');
      expect(a?.source, PlaylistImportSource.youtubeMusic);
      expect(a?.id, 'PL1234567890abcdef');
      expect(parsePlaylistLink('https://www.youtube.com/playlist?list=OLAK5uy_abcdefghijk')?.id, 'OLAK5uy_abcdefghijk');
      expect(parsePlaylistLink('VLPL1234567890abcdef')?.id, 'PL1234567890abcdef');
      expect(parsePlaylistLink('PL1234567890abcdef')?.source, PlaylistImportSource.youtubeMusic);
    });

    test('returns null for unrelated text', () {
      expect(parsePlaylistLink(''), isNull);
      expect(parsePlaylistLink('merhaba dünya'), isNull);
      expect(parsePlaylistLink('https://example.com/playlist/abc'), isNull);
    });

    test('parses Liner share links, legacy links and deeplinks', () {
      const uuid = '4c79f45f-515a-4ff3-8aaf-2b8296f12f45';
      final current = parsePlaylistLink('https://liner.wtf/p/$uuid');
      expect(current?.source, PlaylistImportSource.liner);
      expect(current?.id, uuid);
      final legacy = parsePlaylistLink('https://link.tryliner.fun/playlist?id=$uuid&si=x');
      expect(legacy?.source, PlaylistImportSource.liner);
      expect(legacy?.id, uuid);
      final deeplink = parsePlaylistLink('liner://playlist?id=$uuid');
      expect(deeplink?.source, PlaylistImportSource.liner);
      expect(deeplink?.id, uuid);
      final catalog = parsePlaylistLink('liner://playlist?id=VLPL1234567890abcdef');
      expect(catalog?.source, PlaylistImportSource.youtubeMusic);
      expect(catalog?.id, 'PL1234567890abcdef');
    });
  });

  group('parseLinerShareHtml', () {
    test('extracts playlist title and ordered track rows', () {
      final data = parseLinerShareHtml(_linerHtml());
      expect(data.title, 'Liner Karışık & Güzel');
      expect(data.tracks, hasLength(2));
      expect(data.totalTrackCount, isNull);
      expect(data.tracks.first.id, 'C0ruAy8TpPo');
      expect(data.tracks.first.title, 'Let You Break My Heart Again');
      expect(data.tracks.first.artists, 'Laufey, Philharmonia Orchestra');
      expect(data.tracks.first.durationMs, 270000);
      expect(data.tracks.first.thumbnail, 'https://covers.tryliner.fun/a.jpg');
      expect(data.tracks[1].id, 'sc:123');
      expect(data.tracks[1].durationMs, 185000);
    });

    test('reads the total count when Liner truncates the share page at 100 tracks', () {
      final data = parseLinerShareHtml('${_linerHtml()}<p class="hint more">The first 100 of 149 tracks. Open in Liner to see all of them.</p>');
      expect(data.tracks, hasLength(2));
      expect(data.totalTrackCount, 149);
    });
  });

  group('parseSpotifyEmbedHtml', () {
    test('extracts title and tracks with artists and durations', () {
      final data = parseSpotifyEmbedHtml(_spotifyHtml());
      expect(data, isNotNull);
      expect(data!.title, 'Test Listesi');
      expect(data.source, PlaylistImportSource.spotify);
      expect(data.tracks.length, 2);
      expect(data.tracks.first.title, 'Blinding Lights');
      expect(data.tracks.first.artists, 'The Weeknd');
      expect(data.tracks.first.durationMs, 200000);
    });

    test('returns null for invalid html or non-playlist entity', () {
      expect(parseSpotifyEmbedHtml('<html></html>'), isNull);
      expect(parseSpotifyEmbedHtml('<script id="__NEXT_DATA__" type="application/json">not json</script>'), isNull);
      final album = jsonEncode({
        'props': {
          'pageProps': {
            'state': {
              'data': {
                'entity': {'type': 'album', 'name': 'X', 'trackList': []},
              },
            },
          },
        },
      });
      expect(parseSpotifyEmbedHtml('<script id="__NEXT_DATA__" type="application/json">$album</script>'), isNull);
    });
  });

  group('track matching', () {
    const candidate = ImportedTrackCandidate(title: 'Blinding Lights', artists: 'The Weeknd', durationMs: 200000);

    test('prefers the exact title/artist/duration match', () {
      final official = _track('a', 'Blinding Lights', 'The Weeknd', seconds: 200);
      final cover = _track('b', 'Blinding Lights (Cover)', 'Some Cover Band', seconds: 200);
      final live = _track('c', 'Blinding Lights - Live', 'The Weeknd', seconds: 280);
      final tracks = [cover, live, official];
      final best = bestTrackMatch(candidate, tracks);
      expect(best?.videoId, 'a');
      expect(scoreTrackMatch(candidate, official), greaterThan(scoreTrackMatch(candidate, cover)));
      expect(scoreTrackMatch(candidate, official), greaterThan(scoreTrackMatch(candidate, live)));
    });

    test('rejects unrelated results', () {
      final unrelated = _track('x', 'Başka Bir Şarkı', 'Başka Sanatçı', seconds: 120);
      expect(bestTrackMatch(candidate, [unrelated]), isNull);
    });

    test('turntable Turkish characters and noisy suffixes are normalized', () {
      const c = ImportedTrackCandidate(title: 'Tükeneceğiz', artists: 'Sezen Aksu', durationMs: 260000);
      final r = _track('t', 'Tükeneceğiz (Official Video)', 'Sezen Aksu', seconds: 260);
      expect(bestTrackMatch(c, [r])?.videoId, 't');
      expect(titleCore('Şımarık (Remastered 2020)'), 'simarik');
    });

    test('candidate remix matches remix result better than the original', () {
      const remix = ImportedTrackCandidate(title: 'Blinding Lights (Joris Voorn Remix)', artists: 'The Weeknd, Joris Voorn', durationMs: 239000);
      final orig = _track('o', 'Blinding Lights', 'The Weeknd', seconds: 200);
      final remixTrack = _track('r', 'Blinding Lights (Joris Voorn Remix)', 'The Weeknd, Joris Voorn', seconds: 239);
      expect(scoreTrackMatch(remix, remixTrack), greaterThan(scoreTrackMatch(remix, orig)));
    });
  });

  group('PlaylistImporter', () {
    test('imports a paginated YouTube Music playlist into a local playlist', () async {
      final api = _FakeMusicApi(
        collection: CollectionResult(
          title: 'Sezen Aksu Klasikleri',
          subtitle: 'Sezen Aksu',
          secondSubtitle: '',
          thumbnail: '',
          tracks: [_track('v1', 'Bir', 'Sezen Aksu'), _track('v2', 'İki', 'Sezen Aksu')],
          continuation: 'page2',
        ),
        pages: [
          CollectionPage(tracks: [_track('v2', 'İki', 'Sezen Aksu'), _track('v3', 'Üç', 'Sezen Aksu')], continuation: 'page3'),
          CollectionPage(tracks: [_track('v4', 'Dört', 'Sezen Aksu')], continuation: null),
        ],
      );
      final library = LibraryController();
      final importer = PlaylistImporter(api: api, httpClient: MockClient((_) async => http.Response('', 404)));
      final progress = <String>[];
      final outcome = await importer.importLink(
        'https://music.youtube.com/playlist?list=PLtest',
        library,
        onProgress: (p) => progress.add('${p.message}|${p.current}/${p.total}'),
      );
      expect(outcome.sourceLabel, 'YouTube Music');
      expect(outcome.playlist.name, 'Sezen Aksu Klasikleri');
      expect(outcome.playlist.tracks.map((t) => t.videoId), ['v1', 'v2', 'v3', 'v4']);
      expect(outcome.totalTracks, 4);
      expect(outcome.unmatched, isEmpty);
      expect(library.playlists.length, 1);
      expect(progress, isNotEmpty);
      await library.flush();
      library.dispose();
    });

    test('imports Spotify playlist, matches tracks and reports unmatched ones', () async {
      final api = _FakeMusicApi(searchResults: {
        'Blinding Lights': [_track('bl', 'Blinding Lights', 'The Weeknd', seconds: 200)],
      });
      final client = MockClient((request) async {
        if (request.url.host == 'open.spotify.com' && request.url.path.contains('/embed/playlist/testid')) {
          return http.Response(_spotifyHtml(), 200, headers: {'content-type': 'text/html; charset=utf-8'});
        }
        return http.Response('not found', 404);
      });
      final library = LibraryController();
      final importer = PlaylistImporter(api: api, httpClient: client);
      final outcome = await importer.importLink('https://open.spotify.com/playlist/testid?si=abc', library);
      expect(outcome.sourceLabel, 'Spotify');
      expect(outcome.playlist.name, 'Test Listesi');
      expect(outcome.playlist.tracks.map((t) => t.videoId), ['bl']);
      expect(outcome.totalTracks, 2);
      expect(outcome.matchedTracks, 1);
      expect(outcome.unmatched.single, contains('Tamamen Bilinmeyen Parça'));
      expect(library.playlists.length, 1);
      await library.flush();
      library.dispose();
    });

    test('imports a public Liner playlist directly by YouTube ids and matches other sources', () async {
      final api = _FakeMusicApi(searchResults: {
        'Yabancı Şarkı': [_track('yt-sc', 'Yabancı Şarkı', 'Bilinmeyen Sanatçı', seconds: 185)],
      });
      final client = MockClient((request) async {
        if (request.url.host == 'liner.wtf' && request.url.path == '/p/4c79f45f-515a-4ff3-8aaf-2b8296f12f45') {
          return http.Response(_linerHtml(), 200, headers: {'content-type': 'text/html; charset=utf-8'});
        }
        return http.Response('not found', 404);
      });
      final library = LibraryController();
      final importer = PlaylistImporter(api: api, httpClient: client);
      final outcome = await importer.importLink('https://liner.wtf/p/4c79f45f-515a-4ff3-8aaf-2b8296f12f45', library);
      expect(outcome.sourceLabel, 'Liner');
      expect(outcome.playlist.name, 'Liner Karışık & Güzel');
      expect(outcome.totalTracks, 2);
      expect(outcome.matchedTracks, 2);
      expect(outcome.unmatched, isEmpty);
      expect(outcome.playlist.tracks.map((t) => t.videoId), ['C0ruAy8TpPo', 'yt-sc']);
      expect(outcome.playlist.tracks.first.artistLine, 'Laufey, Philharmonia Orchestra');
      expect(outcome.playlist.tracks.first.duration, const Duration(minutes: 4, seconds: 30));
      expect(library.playlists.length, 1);
      await library.flush();
      library.dispose();
    });

    test('throws friendly error for invalid links and unknown Spotify playlists', () async {
      final api = _FakeMusicApi();
      final client = MockClient((_) async => http.Response('missing', 404));
      final importer = PlaylistImporter(api: api, httpClient: client);
      final library = LibraryController();
      await expectLater(
        () => importer.importLink('bu bir bağlantı değil', library),
        throwsA(isA<PlaylistImportException>()),
      );
      await expectLater(
        () => importer.importLink('https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M', library),
        throwsA(isA<PlaylistImportException>()),
      );
      expect(library.playlists, isEmpty);
      library.dispose();
    });

    test('cancellation stops before creating a playlist', () async {
      final api = _FakeMusicApi(
        collection: const CollectionResult(
          title: 'Boş',
          subtitle: '',
          secondSubtitle: '',
          thumbnail: '',
          tracks: [],
          continuation: 'next',
        ),
        pages: [CollectionPage(tracks: [_track('x', 'X', 'Y')], continuation: null)],
      );
      final library = LibraryController();
      final importer = PlaylistImporter(api: api, httpClient: MockClient((_) async => http.Response('', 404)));
      var calls = 0;
      await expectLater(
        () => importer.importLink(
          'https://music.youtube.com/playlist?list=PLtest',
          library,
          isCancelled: () => ++calls > 1,
        ),
        throwsA(isA<PlaylistImportCancelled>()),
      );
      expect(library.playlists, isEmpty);
      library.dispose();
    });
  });
}
