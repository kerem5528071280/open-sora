import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'lyrics.dart';
import 'models.dart';
import 'music_api.dart';

/// Lyrics provider: LRCLIB first (free, no key, often time-synced), then the
/// official YouTube Music lyrics as a plain-text fallback.
class LyricsService {
  LyricsService({required this.api, http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final MusicApi api;
  final http.Client _http;

  final Map<String, LyricsResult?> _cache = {};
  final Map<String, Future<LyricsResult?>> _inflight = {};

  Future<LyricsResult?> getLyrics(Track track, {bool force = false}) async {
    if (!force && _cache.containsKey(track.videoId)) return _cache[track.videoId];
    final pending = _inflight[track.videoId];
    if (pending != null) return pending;
    final future = _fetch(track);
    _inflight[track.videoId] = future;
    try {
      final result = await future;
      _cache[track.videoId] = result;
      return result;
    } catch (_) {
      return _cache[track.videoId];
    } finally {
      _inflight.remove(track.videoId);
    }
  }

  Future<LyricsResult?> _fetch(Track track) async {
    final lrclib = await _fromLrclib(track);
    if (lrclib != null) return lrclib;
    return _fromYoutubeMusic(track);
  }

  Future<LyricsResult?> _fromLrclib(Track track) async {
    const headers = {'User-Agent': 'OpenSora/0.1.0 (https://github.com/opensora)'};
    try {
      final params = <String, String>{
        'track_name': track.title,
        if (track.artistLine != 'Bilinmeyen sanatçı') 'artist_name': track.artistLine,
        if (track.album != null && track.album!.isNotEmpty) 'album_name': track.album!,
        if (track.duration != null) 'duration': '${track.duration!.inSeconds}',
      };
      Map<String, dynamic>? json;
      final res = await _http
          .get(Uri.https('lrclib.net', '/api/get', params), headers: headers)
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map) json = Map<String, dynamic>.from(decoded);
      } else if (res.statusCode == 404) {
        final query = '${track.title} ${track.artistLine == 'Bilinmeyen sanatçı' ? '' : track.artistLine}'.trim();
        final searchRes = await _http
            .get(Uri.https('lrclib.net', '/api/search', {'q': query}), headers: headers)
            .timeout(const Duration(seconds: 8));
        if (searchRes.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(searchRes.bodyBytes));
          if (decoded is List && decoded.isNotEmpty) {
            Map<String, dynamic>? pick;
            for (final e in decoded) {
              if (e is Map && (e['syncedLyrics'] as String?)?.trim().isNotEmpty == true) {
                pick = Map<String, dynamic>.from(e);
                break;
              }
            }
            pick ??= decoded.first is Map ? Map<String, dynamic>.from(decoded.first as Map) : null;
            json = pick;
          }
        }
      }
      if (json == null) return null;
      final synced = json['syncedLyrics'] as String?;
      final plain = json['plainLyrics'] as String?;
      if (synced != null && synced.trim().isNotEmpty) {
        final lines = parseLrc(synced);
        if (lines.isNotEmpty) return LyricsResult(lines: lines, source: 'LRCLIB');
      }
      if (plain != null && plain.trim().isNotEmpty) {
        final lines = plainToLines(plain);
        if (lines.isNotEmpty) return LyricsResult(lines: lines, source: 'LRCLIB');
      }
      if (json['instrumental'] == true) {
        return const LyricsResult(lines: [], source: 'LRCLIB', instrumental: true);
      }
    } catch (_) {
      // Ignore and try the next source.
    }
    return null;
  }

  Future<LyricsResult?> _fromYoutubeMusic(Track track) async {
    try {
      final radio = await api.getNext(videoId: track.videoId, playlistId: 'RDAMVM${track.videoId}');
      final id = radio.lyricsBrowseId;
      if (id != null) {
        final text = await api.getLyricsText(id);
        if (text != null && text.trim().isNotEmpty) {
          return LyricsResult(lines: plainToLines(text), source: 'YouTube Music');
        }
      }
    } catch (_) {
      // no lyrics available
    }
    return null;
  }
}
