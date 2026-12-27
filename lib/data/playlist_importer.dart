import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../core/format.dart';
import '../core/models.dart';
import '../core/music_api.dart';
import '../core/playlist_matcher.dart';

import 'library_controller.dart';

export '../core/playlist_matcher.dart';

/// Where a pasted playlist link comes from.
enum PlaylistImportSource { spotify, youtubeMusic }

/// A recognised playlist link / URI.
class ParsedPlaylistLink {
  const ParsedPlaylistLink({required this.source, required this.id});

  final PlaylistImportSource source;
  final String id;
}

/// Parses a Spotify or YouTube Music playlist URL, share text or URI.
ParsedPlaylistLink? parsePlaylistLink(String input) {
  final text = input.trim();
  if (text.isEmpty) return null;

  // Spotify URI: spotify:playlist:<id> or spotify:user:<user>:playlist:<id>
  final spotifyUri = RegExp(r'spotify:(?:user:[^:\s]+:)?playlist:([A-Za-z0-9]+)').firstMatch(text);
  if (spotifyUri != null) {
    return ParsedPlaylistLink(source: PlaylistImportSource.spotify, id: spotifyUri.group(1)!);
  }

  // Spotify web link (with optional locale and /embed/ prefix).
  final spotifyWeb = RegExp(r'(?:open|play)\.spotify\.com/(?:intl-[a-z-]+/)?(?:embed/)?playlist/([A-Za-z0-9]+)').firstMatch(text);
  if (spotifyWeb != null) {
    return ParsedPlaylistLink(source: PlaylistImportSource.spotify, id: spotifyWeb.group(1)!);
  }

  // YouTube Music / YouTube playlist link.
  final youtube = RegExp(r'(?:music\.)?youtube\.com/playlist\?(?:[^\s#]*&)?list=([A-Za-z0-9_-]+)').firstMatch(text);
  if (youtube != null) {
    return ParsedPlaylistLink(source: PlaylistImportSource.youtubeMusic, id: youtube.group(1)!);
  }

  // Raw YouTube list id (PL..., OLAK5uy_..., RD..., VL...).
  final bareList = RegExp(r'^(?:VL)?((?:PL|OLAK5uy_|RD|LL|FL)[A-Za-z0-9_-]{8,})$').firstMatch(text);
  if (bareList != null) {
    return ParsedPlaylistLink(source: PlaylistImportSource.youtubeMusic, id: bareList.group(1)!);
  }

  // Raw 22-character Spotify playlist id.
  if (RegExp(r'^[A-Za-z0-9]{22}$').hasMatch(text)) {
    return ParsedPlaylistLink(source: PlaylistImportSource.spotify, id: text);
  }
  return null;
}

/// Tracks + metadata read from an external playlist.
class ImportedPlaylistData {
  const ImportedPlaylistData({required this.title, required this.tracks, required this.source});

  final String title;
  final List<ImportedTrackCandidate> tracks;
  final PlaylistImportSource source;
}

/// Result of importing a playlist into the local library.
class PlaylistImportOutcome {
  const PlaylistImportOutcome({
    required this.playlist,
    required this.totalTracks,
    required this.matchedTracks,
    required this.unmatched,
    required this.sourceLabel,
  });

  final LocalPlaylist playlist;
  final int totalTracks;
  final int matchedTracks;
  final List<String> unmatched;
  final String sourceLabel;
}

class PlaylistImportProgress {
  const PlaylistImportProgress({required this.message, this.current, this.total});

  final String message;
  final int? current;
  final int? total;

  double? get fraction => current != null && total != null && total! > 0 ? (current! / total!).clamp(0.0, 1.0) : null;
}

class PlaylistImportException implements Exception {
  const PlaylistImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

class PlaylistImportCancelled implements Exception {
  const PlaylistImportCancelled();
}

typedef PlaylistProgressCallback = void Function(PlaylistImportProgress progress);
typedef CancelCheck = bool Function();

/// Imports public Spotify / YouTube Music playlists into OpenSora's local
/// library, matching Spotify tracks against the YouTube Music catalog by
/// title, artist and duration.
class PlaylistImporter {
  PlaylistImporter({required this.api, http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final MusicApi api;
  final http.Client _http;

  /// Releases the HTTP client used for Spotify embed requests.
  void close() => _http.close();

  static const String _spotifyUserAgent =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  /// Matches below this score are treated as not found.
  static const double minMatchScore = kPlaylistMinMatchScore;

  Future<PlaylistImportOutcome> importLink(
    String input,
    LibraryController library, {
    PlaylistProgressCallback? onProgress,
    CancelCheck? isCancelled,
  }) async {
    _checkCancelled(isCancelled);
    final parsed = parsePlaylistLink(input);
    if (parsed == null) {
      throw const PlaylistImportException(
        'Bağlantı tanınamadı. OpenSora Spotify veya YouTube Music çalma listesi bağlantılarını içe aktarabilir.',
      );
    }
    try {
      switch (parsed.source) {
        case PlaylistImportSource.spotify:
          return await _importSpotify(parsed.id, library, onProgress: onProgress, isCancelled: isCancelled);
        case PlaylistImportSource.youtubeMusic:
          return await _importYouTubeMusic(parsed.id, library, onProgress: onProgress, isCancelled: isCancelled);
      }
    } on PlaylistImportException {
      rethrow;
    } on PlaylistImportCancelled {
      rethrow;
    } on MusicApiException catch (e) {
      throw PlaylistImportException(e.message);
    } catch (_) {
      throw const PlaylistImportException('Çalma listesi alınamadı. Bağlantıyı ve internet bağlantını kontrol et.');
    }
  }

  void _checkCancelled(CancelCheck? isCancelled) {
    if (isCancelled?.call() ?? false) throw const PlaylistImportCancelled();
  }

  // ---------------------------------------------------------------------------
  // YouTube Music
  // ---------------------------------------------------------------------------

  Future<PlaylistImportOutcome> _importYouTubeMusic(
    String listId,
    LibraryController library, {
    PlaylistProgressCallback? onProgress,
    CancelCheck? isCancelled,
  }) async {
    onProgress?.call(const PlaylistImportProgress(message: 'YouTube Music listesi alınıyor…'));
    final browseId = 'VL$listId';
    CollectionResult first;
    try {
      first = await api.getCollection(browseId);
    } on MusicApiException {
      throw const PlaylistImportException(
        'YouTube Music listesi bulunamadı veya herkese açık değil. Bağlantıyı kontrol et (özel listeler için giriş gerekir).',
      );
    }
    _checkCancelled(isCancelled);

    final tracks = <Track>[];
    final seen = <String>{};
    void addTracks(Iterable<Track> incoming) {
      for (final t in incoming) {
        if (seen.add(t.videoId)) tracks.add(t);
      }
    }

    addTracks(first.tracks);
    var continuation = first.continuation;
    var pages = 0;
    while (continuation != null && continuation.isNotEmpty && pages < 80 && tracks.length < 1500) {
      _checkCancelled(isCancelled);
      onProgress?.call(PlaylistImportProgress(
        message: 'Şarkılar alınıyor',
        current: tracks.length,
        total: null,
      ));
      CollectionPage page;
      try {
        page = await api.getCollectionMore(browseId, continuation);
      } catch (_) {
        break;
      }
      if (page.tracks.isEmpty && (page.continuation == null || page.continuation == continuation)) break;
      addTracks(page.tracks);
      continuation = page.continuation;
      pages++;
    }
    _checkCancelled(isCancelled);

    if (tracks.isEmpty) {
      throw const PlaylistImportException('Bu YouTube Music listesi boş ya da herkese açık değil.');
    }
    final rawTitle = first.title.trim();
    final name = rawTitle.isEmpty || rawTitle == 'Çalma listesi' ? 'YouTube Music listesi' : rawTitle;
    final playlist = library.createPlaylist(name, initialTracks: tracks);
    return PlaylistImportOutcome(
      playlist: playlist,
      totalTracks: tracks.length,
      matchedTracks: tracks.length,
      unmatched: const [],
      sourceLabel: 'YouTube Music',
    );
  }

  // ---------------------------------------------------------------------------
  // Spotify
  // ---------------------------------------------------------------------------

  Future<PlaylistImportOutcome> _importSpotify(
    String playlistId,
    LibraryController library, {
    PlaylistProgressCallback? onProgress,
    CancelCheck? isCancelled,
  }) async {
    onProgress?.call(const PlaylistImportProgress(message: 'Spotify listesi alınıyor…'));
    final data = await fetchSpotifyPlaylist(playlistId);
    _checkCancelled(isCancelled);

    final candidates = data.tracks;
    final matches = List<Track?>.filled(candidates.length, null);
    final workerCount = math.min(4, candidates.length);
    var nextIndex = 0;
    var done = 0;

    Future<void> worker() async {
      while (true) {
        if (isCancelled?.call() ?? false) return;
        final index = nextIndex++;
        if (index >= candidates.length) return;
        Track? match;
        try {
          match = await _matchCandidate(candidates[index], isCancelled);
        } catch (_) {
          match = null;
        }
        matches[index] = match;
        done++;
        onProgress?.call(PlaylistImportProgress(
          message: 'Şarkılar eşleştiriliyor',
          current: done,
          total: candidates.length,
        ));
      }
    }

    onProgress?.call(PlaylistImportProgress(
      message: 'Şarkılar eşleştiriliyor',
      current: 0,
      total: candidates.length,
    ));
    await Future.wait([for (var i = 0; i < workerCount; i++) worker()]);
    _checkCancelled(isCancelled);

    final matched = <Track>[];
    final seen = <String>{};
    final unmatched = <String>[];
    for (var i = 0; i < candidates.length; i++) {
      final track = matches[i];
      if (track != null) {
        if (seen.add(track.videoId)) matched.add(track);
      } else {
        final c = candidates[i];
        unmatched.add(c.artists.isEmpty ? c.title : '${c.title} — ${c.artists}');
      }
    }
    if (matched.isEmpty) {
      throw const PlaylistImportException(
        'Hiçbir şarkı YouTube Music kataloğunda eşleştirilemedi. Liste herkese açık mı?',
      );
    }
    final title = data.title.trim().isEmpty ? 'Spotify çalma listesi' : data.title.trim();
    final playlist = library.createPlaylist(title, initialTracks: matched);
    return PlaylistImportOutcome(
      playlist: playlist,
      totalTracks: candidates.length,
      matchedTracks: matched.length,
      unmatched: unmatched,
      sourceLabel: 'Spotify',
    );
  }

  Future<Track?> _matchCandidate(ImportedTrackCandidate candidate, CancelCheck? isCancelled) async {
    final title = candidate.title.trim();
    if (title.isEmpty) return null;
    final firstArtist = firstArtistName(candidate.artists);
    final queries = <String>[];
    final fullQuery = '${titleForQuery(title)} ${firstArtist ?? candidate.artists.trim()}'.trim();
    if (fullQuery.isNotEmpty) queries.add(fullQuery);
    if (title.isNotEmpty && !queries.contains(title)) queries.add(title);

    Track? best;
    var bestScore = double.negativeInfinity;
    for (final query in queries) {
      _checkCancelled(isCancelled);
      List<MediaEntry> results;
      try {
        results = await api.search(query, filter: SearchFilter.songs);
      } catch (_) {
        continue;
      }
      for (final entry in results) {
        final track = entry.track;
        if (track == null) continue;
        final score = scoreTrackMatch(candidate, track);
        if (score > bestScore) {
          bestScore = score;
          best = track;
        }
      }
      // Good enough: no need to spend another search on the title-only fallback.
      if (bestScore >= 78) break;
    }
    if (best == null || bestScore < minMatchScore) return null;
    return best;
  }

  /// Fetches and parses a public Spotify playlist through its public embed page
  /// (no API key or login required; up to the first 100 tracks).
  Future<ImportedPlaylistData> fetchSpotifyPlaylist(String playlistId) async {
    final uri = Uri.https('open.spotify.com', '/embed/playlist/$playlistId');
    final res = await _http.get(uri, headers: {
      'User-Agent': _spotifyUserAgent,
      'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      'Accept-Language': 'tr-TR,tr;q=0.9,en;q=0.8',
    }).timeout(const Duration(seconds: 20));
    if (res.statusCode == 404) {
      throw const PlaylistImportException('Spotify listesi bulunamadı. Bağlantının herkese açık olduğundan emin ol.');
    }
    if (res.statusCode == 429) {
      throw const PlaylistImportException('Spotify çok fazla istek aldı; biraz sonra tekrar dene.');
    }
    if (res.statusCode != 200) {
      throw PlaylistImportException('Spotify listesi alınamadı (HTTP ${res.statusCode}).');
    }
    final html = utf8.decode(res.bodyBytes, allowMalformed: true);
    final data = parseSpotifyEmbedHtml(html);
    if (data == null) {
      throw const PlaylistImportException(
        'Spotify listesi okunamadı. Bağlantının herkese açık bir çalma listesi olduğundan emin ol.',
      );
    }
    if (data.tracks.isEmpty) {
      throw const PlaylistImportException('Spotify listesinde içe aktarılabilir şarkı bulunamadı.');
    }
    return data;
  }
}

/// Parses Spotify's public embed HTML (`__NEXT_DATA__` JSON).
ImportedPlaylistData? parseSpotifyEmbedHtml(String html) {
  final match = RegExp(r'<script id="__NEXT_DATA__" type="application/json">(.*?)</script>', dotAll: true).firstMatch(html);
  if (match == null) return null;
  dynamic decoded;
  try {
    decoded = jsonDecode(match.group(1)!);
  } catch (_) {
    return null;
  }
  final entity = _dig(decoded, const ['props', 'pageProps', 'state', 'data', 'entity']);
  if (entity is! Map) return null;
  final type = entity['type']?.toString();
  if (type != null && type != 'playlist') return null;

  final title = cleanText((entity['name'] ?? entity['title'] ?? '').toString());
  final tracks = <ImportedTrackCandidate>[];
  final rawList = entity['trackList'];
  if (rawList is List) {
    for (final raw in rawList) {
      if (raw is! Map) continue;
      final entityType = raw['entityType']?.toString();
      if (entityType != null && entityType != 'track') continue;
      final trackTitle = cleanText((raw['title'] ?? '').toString());
      if (trackTitle.isEmpty) continue;
      final artists = cleanText((raw['subtitle'] ?? '').toString());
      final duration = raw['duration'];
      final durationMs = duration is num && duration > 0 ? duration.toInt() : null;
      tracks.add(ImportedTrackCandidate(title: trackTitle, artists: artists, durationMs: durationMs));
    }
  }
  return ImportedPlaylistData(
    title: title.isEmpty ? 'Spotify çalma listesi' : title,
    tracks: tracks,
    source: PlaylistImportSource.spotify,
  );
}

dynamic _dig(dynamic value, List<String> path) {
  var current = value;
  for (final key in path) {
    if (current is Map && current.containsKey(key)) {
      current = current[key];
    } else {
      return null;
    }
  }
  return current;
}
