// Smoke test for the data layer: hits the real InnerTube / LRCLIB endpoints.
// Run from the project root:  dart run tool/smoke.dart
import 'package:http/http.dart' as http;
import 'package:opensora/core/lyrics.dart';
import 'package:opensora/core/lyrics_service.dart';
import 'package:opensora/core/models.dart';
import 'package:opensora/core/music_api.dart';

Future<void> main() async {
  final api = MusicApi();
  final httpClient = http.Client();
  final lyrics = LyricsService(api: api, httpClient: httpClient);
  var failures = 0;

  void check(String label, bool ok, [String extra = '']) {
    print('${ok ? 'OK  ' : 'FAIL'}  $label${extra.isEmpty ? '' : '  →  $extra'}');
    if (!ok) failures++;
  }

  try {
    // 1) Search
    final songs = await api.search('sezen aksu', filter: SearchFilter.songs);
    check('search songs', songs.isNotEmpty && songs.first.track != null, '${songs.length} items, first="${songs.isEmpty ? '' : songs.first.title}" by "${songs.isEmpty ? '' : songs.first.track!.artistLine}" dur=${songs.isEmpty ? '' : songs.first.duration}');

    final albums = await api.search('sezen aksu', filter: SearchFilter.albums);
    check('search albums', albums.isNotEmpty && albums.first.browseId != null, '${albums.length} items, first="${albums.isEmpty ? '' : albums.first.title}" id=${albums.isEmpty ? '' : albums.first.browseId} params=${albums.isEmpty ? '' : albums.first.browseParams}');

    final artists = await api.search('sezen aksu', filter: SearchFilter.artists);
    check('search artists', artists.isNotEmpty && artists.first.browseId != null, '${artists.length} items, first="${artists.isEmpty ? '' : artists.first.title}" id=${artists.isEmpty ? '' : artists.first.browseId}');

    final playlists = await api.search('sezen aksu', filter: SearchFilter.playlists);
    check('search playlists', playlists.isNotEmpty && playlists.first.browseId != null, '${playlists.length} items, first="${playlists.isEmpty ? '' : playlists.first.title}" id=${playlists.isEmpty ? '' : playlists.first.browseId}');

    final videos = await api.search('sezen aksu', filter: SearchFilter.videos);
    check('search videos', videos.isNotEmpty, '${videos.length} items, first kind=${videos.isEmpty ? '' : videos.first.kind}');

    // 2) Home
    final home = await api.getHome();
    check('home', home.isNotEmpty, '${home.length} sections: ${home.take(4).map((s) => '${s.title}(${s.items.length})').join(', ')}');
    final songCount = home.fold<int>(0, (sum, s) => sum + s.items.where((i) => i.track != null).length);
    final albumCount = home.fold<int>(0, (sum, s) => sum + s.items.where((i) => i.kind == MediaKind.album).length);
    final playlistCount = home.fold<int>(0, (sum, s) => sum + s.items.where((i) => i.kind == MediaKind.playlist).length);
    print('      home items: $songCount songs, $albumCount albums, $playlistCount playlists');

    // 3) Album
    if (albums.isNotEmpty) {
      final a = albums.first;
      final col = await api.getCollection(a.browseId!, params: a.browseParams);
      check('collection (album)', col.tracks.isNotEmpty && col.isAlbum, '"${col.title}" by "${col.subtitle}" ${col.tracks.length} tracks, cont=${col.continuation != null}');
      final t = col.tracks.first;
      check('album track metadata', t.artists.isNotEmpty && t.duration != null, '${t.title} — ${t.artistLine} — ${t.duration} — album=${t.album}');
      if (col.continuation != null) {
        final page = await api.getCollectionMore(a.browseId!, col.continuation!, params: a.browseParams, albumTitle: col.title, albumBrowseId: a.browseId);
        check('collection more (album)', page.tracks.isNotEmpty, '+${page.tracks.length} tracks, cont=${page.continuation != null}');
      }
    }

    // 4) Playlist
    if (playlists.isNotEmpty) {
      final p = playlists.first;
      final col = await api.getCollection(p.browseId!, params: p.browseParams);
      check('collection (playlist)', col.tracks.isNotEmpty && !col.isAlbum, '"${col.title}" ${col.tracks.length} tracks, cont=${col.continuation != null}');
      if (col.continuation != null) {
        final page = await api.getCollectionMore(p.browseId!, col.continuation!, params: p.browseParams);
        check('collection more (playlist)', page.tracks.isNotEmpty, '+${page.tracks.length} tracks, cont=${page.continuation != null}');
      }
    }

    // 5) Artist
    if (artists.isNotEmpty) {
      final art = await api.getArtist(artists.first.browseId!);
      check('artist', art.topSongs.isNotEmpty || art.sections.isNotEmpty, '"${art.name}" top=${art.topSongs.length}, sections=${art.sections.map((s) => s.title).join(' / ')}, monthly="${art.monthlyListeners}", radio=${art.radioPlaylistId}');
      if (art.topSongs.isNotEmpty) {
        final t = art.topSongs.first;
        // Note: artist top-song rows carry no duration in the InnerTube payload.
        check('artist top song metadata', t.artists.isNotEmpty && t.album != null, '${t.title} — ${t.artistLine} — album=${t.album} — dur=${t.duration}');
      }
      if (art.radioPlaylistId != null) {
        final radio = await api.getNext(videoId: art.radioVideoId, playlistId: art.radioPlaylistId, params: art.radioParams);
        check('artist radio', radio.tracks.isNotEmpty, '${radio.tracks.length} tracks, first="${radio.tracks.isEmpty ? '' : radio.tracks.first.title}"');
      }
    }

    // 6) Next / radio
    if (songs.isNotEmpty) {
      final seed = songs.first.track!;
      final next = await api.getNext(videoId: seed.videoId, playlistId: 'RDAMVM${seed.videoId}');
      check('next radio', next.tracks.isNotEmpty, '${next.tracks.length} tracks, lyricsId=${next.lyricsBrowseId}');
      if (next.lyricsBrowseId != null) {
        final text = await api.getLyricsText(next.lyricsBrowseId!);
        check('yt lyrics text', text != null && text.trim().isNotEmpty, '${text?.length ?? 0} chars');
      }

      // 7) Stream info (visionOS client, IOS fallback)
      final stream = await api.getStreamInfo(seed.videoId);
      // Many googlevideo URLs reject open-ended ranges; probe with a bounded
      // range (same chunk size the resolver proxy uses).
      final probe = await httpClient.get(
        Uri.parse(stream.url),
        headers: {'User-Agent': kVisionUserAgent, 'Range': 'bytes=0-999999'},
      );
      check('stream info', (probe.statusCode == 200 || probe.statusCode == 206) && stream.contentLength > 0, 'itag=${stream.itag} ${stream.mimeType} ${stream.bitrate}kbps clen=${stream.contentLength} http=${probe.statusCode} bytes=${probe.bodyBytes.length}');

      final m4a = await api.getStreamInfo(seed.videoId, preferM4a: true);
      final probeM4a = await httpClient.get(
        Uri.parse(m4a.url),
        headers: {'User-Agent': kVisionUserAgent, 'Range': 'bytes=0-999999'},
      );
      check('stream info (m4a download)', (probeM4a.statusCode == 200 || probeM4a.statusCode == 206) && m4a.contentLength > 0, 'itag=${m4a.itag} ${m4a.mimeType} ${m4a.bitrate}kbps clen=${m4a.contentLength} http=${probeM4a.statusCode} bytes=${probeM4a.bodyBytes.length}');

      // 8) Lyrics service (LRCLIB fast line-sync → LiriQo/Better Lyrics upgrade → YT Music fallback)
      final lyr = await lyrics.getLyrics(seed);
      check('lyrics service', lyr != null && lyr.lines.isNotEmpty, lyr == null ? 'none' : '${lyr.lines.length} lines, level=${lyr.syncLevel.name}, synced=${lyr.isSynced}, source=${lyr.source}');

      // 8b) Lyrics stream emits a usable result; word/syllable timing is used
      // whenever a rich provider has it (availability varies by track).
      final streamEvents = await lyrics
          .watchLyrics(
            const Track(
              videoId: 'WQvqf1lLQws',
              title: 'Sebebi Yar',
              artists: [ArtistRef(name: 'BLOK3')],
              duration: Duration(milliseconds: 186501),
            ),
            force: true,
          )
          .toList();
      final streamLyr = streamEvents.whereType<LyricsResult>().lastOrNull;
      check(
        'lyrics stream',
        streamLyr != null && streamLyr.lines.isNotEmpty,
        streamEvents.map((r) => r == null ? 'null' : '${r.syncLevel.name}:${r.source}(${r.lines.length})').join(' → '),
      );

      // 9) Parse an LRC sample
      final sample = parseLrc('[00:12.34] first line\n[00:15.5][00:20.000] repeated line\n[ar:Test]');
      check('parseLrc', sample.length == 3 && sample.first.time == 12340 && sample[1].time == 15500 && sample[2].time == 20000, sample.map((l) => '${l.time}:${l.text}').join(' | '));
    }
  } catch (e, st) {
    print('EXCEPTION: $e\n$st');
    failures++;
  } finally {
    httpClient.close();
  }

  print(failures == 0 ? '\nAll smoke checks passed.' : '\n$failures check(s) failed.');
}
