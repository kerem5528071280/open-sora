import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'lyrics.dart';
import 'models.dart';
import 'music_api.dart';

/// Resolves lyrics for a track, upgrading automatically when a richer source
/// is available:
///
/// 1. **LRCLIB** (fast, line-synced or plain) — shown immediately.
/// 2. **LiriQo** (word/syllable-synced, by YouTube video id) and, when album and
///    duration are known, **Better Lyrics** TTML (syllable-synced) run in
///    parallel and upgrade the result when they answer.
/// 3. **YouTube Music** plain lyrics as a last resort.
///
/// [watchLyrics] emits partial results as they arrive so line-level lyrics can
/// appear right away and switch to karaoke word timing a moment later.
class LyricsService {
  LyricsService({
    required this.api,
    http.Client? httpClient,
    this.useYoutubeFallback = true,
  }) : _http = httpClient ?? http.Client();

  final MusicApi api;
  final http.Client _http;

  /// Whether to query YouTube Music for plain lyrics as a last resort.
  final bool useYoutubeFallback;

  static const String _userAgent = 'OpenSora/0.1.4 (Flutter; lyrics)';
  static const String _clientId = 'opensora-flutter-0.1';
  static const Duration _richTimeout = Duration(seconds: 12);
  static const Duration _fastTimeout = Duration(seconds: 6);
  static const Duration _wordTtl = Duration(hours: 6);
  static const Duration _lineTtl = Duration(hours: 1);

  final Map<String, _CacheEntry> _cache = {};

  /// In-flight resolutions keyed by video id, so concurrent UI listeners (full
  /// player + lyrics sheet + fullscreen view) share one network request.
  final Map<String, _Resolution> _pending = {};

  Future<LyricsResult?> getLyrics(Track track, {bool force = false}) async {
    final cached = _cache[track.videoId];
    if (!force && cached != null && cached.isFresh) return cached.result;
    return _resolve(track);
  }

  /// Emits the best lyrics known so far and then the upgraded result when a
  /// word/syllable-synced source responds. Emits `null` when nothing is found.
  Stream<LyricsResult?> watchLyrics(Track track, {bool force = false}) {
    final controller = StreamController<LyricsResult?>();
    var closed = false;
    void emit(LyricsResult? r) {
      if (!closed && !controller.isClosed) controller.add(r);
    }

    controller.onCancel = () {
      closed = true;
    };

    () async {
      try {
        final cached = _cache[track.videoId];
        if (!force && cached != null && cached.isFresh) {
          emit(cached.result);
          return;
        }
        var emitted = false;
        final result = await _resolve(
          track,
          onUpdate: (candidate) {
            if (candidate == null) return;
            emitted = true;
            emit(candidate);
          },
        );
        if (result == null) {
          if (!emitted) emit(null);
        } else if (!emitted) {
          emit(result);
        }
      } catch (_) {
        emit(null);
      } finally {
        closed = true;
        if (!controller.isClosed) await controller.close();
      }
    }();

    return controller.stream;
  }

  Future<LyricsResult?> _resolve(Track track, {void Function(LyricsResult?)? onUpdate}) {
    final existing = _pending[track.videoId];
    if (existing != null) {
      if (onUpdate != null) existing.listeners.add(onUpdate);
      return existing.future;
    }
    final resolution = _Resolution();
    if (onUpdate != null) resolution.listeners.add(onUpdate);
    resolution.future = _resolveTrack(track, resolution.listeners).whenComplete(() {
      if (identical(_pending[track.videoId], resolution)) {
        _pending.remove(track.videoId);
      }
    });
    _pending[track.videoId] = resolution;
    return resolution.future;
  }

  Future<LyricsResult?> _resolveTrack(Track track, Set<void Function(LyricsResult?)> listeners) async {
    LyricsResult? best;

    void consider(LyricsResult? candidate) {
      if (candidate == null || candidate.isEmpty) return;
      if (best == null || candidate.quality > best!.quality) {
        best = candidate;
        for (final listener in List.of(listeners)) {
          listener(candidate);
        }
      }
    }

    // Fast line-synced source and rich word/syllable sources race; the first
    // usable result is emitted immediately, a richer one replaces it later.
    final fastFuture = _safe(_fromLrclib(track)).then((r) {
      consider(r);
      return r;
    });
    final richFuture = _safe(_fromRichSources(track)).then((r) {
      consider(r);
      return r;
    });

    final results = await Future.wait<LyricsResult?>([fastFuture, richFuture]);
    if (best == null && useYoutubeFallback) {
      final plain = await _safe(_fromYoutubeMusic(track));
      consider(plain);
    }

    final result = best ?? results.whereType<LyricsResult>().firstOrNull;
    if (result != null) {
      _cache[track.videoId] = _CacheEntry(result, DateTime.now());
    }
    return result;
  }

  Future<T?> _safe<T>(Future<T?> future) async {
    try {
      return await future;
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // LRCLIB
  // ---------------------------------------------------------------------------

  Future<LyricsResult?> _fromLrclib(Track track) async {
    const headers = {'User-Agent': _userAgent, 'Accept': 'application/json'};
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
          .timeout(_fastTimeout);
      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map) json = Map<String, dynamic>.from(decoded);
      } else if (res.statusCode == 404) {
        final query = '${track.title} ${track.artistLine == 'Bilinmeyen sanatçı' ? '' : track.artistLine}'.trim();
        final searchRes = await _http
            .get(Uri.https('lrclib.net', '/api/search', {'q': query}), headers: headers)
            .timeout(_fastTimeout);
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
      // Ignore and fall back to the next source.
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Rich sources: LiriQo (word/syllable by video id) + Better Lyrics TTML
  // ---------------------------------------------------------------------------

  Future<LyricsResult?> _fromRichSources(Track track) async {
    final liriFuture = _safe(_fromLiriqo(track));
    final betterFuture = _betterLyricsEligible(track)
        ? _safe(_fromBetterLyrics(track))
        : Future<LyricsResult?>.value(null);
    final liri = await liriFuture;
    final better = await betterFuture;
    if (liri == null) return better;
    if (better == null) return liri;
    // Prefer the richer timing; on a tie keep LiriQo's response (matched by id).
    return better.quality > liri.quality ? better : liri;
  }

  bool _betterLyricsEligible(Track track) {
    final duration = track.duration?.inSeconds ?? 0;
    return duration > 0 &&
        track.title.trim().isNotEmpty &&
        track.artistLine != 'Bilinmeyen sanatçı' &&
        track.artistLine.trim().isNotEmpty;
  }

  Future<LyricsResult?> _fromLiriqo(Track track) async {
    if (track.videoId.isEmpty) return null;
    final uri = Uri.https('api.liriqo-alfarrizi.my.id', '/v1/lyrics', {'v': track.videoId});
    final res = await _http.get(
      uri,
      headers: {
        'User-Agent': _userAgent,
        'X-Client-ID': _clientId,
        'Accept': 'application/json',
      },
    ).timeout(_richTimeout);
    if (res.statusCode != 200) return null;
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! Map) return null;
    final primary = decoded['primary'];
    if (primary is! Map) return null;
    return parseLiriqoPrimary(Map<String, dynamic>.from(primary));
  }

  Future<LyricsResult?> _fromBetterLyrics(Track track) async {
    final album = track.album?.trim() ?? '';
    final uri = Uri.https('api.betterlyrics.org', '/getLyrics', {
      's': track.title.trim(),
      'a': track.artistLine.trim(),
      if (album.isNotEmpty) 'al': album,
      'd': '${track.duration!.inSeconds}',
    });
    final res = await _http
        .get(uri, headers: {'User-Agent': _userAgent, 'Accept': 'application/json'})
        .timeout(_fastTimeout);
    if (res.statusCode != 200) return null;
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! Map) return null;
    final ttml = decoded['ttml'];
    if (ttml is! String || ttml.trim().isEmpty) return null;
    final lines = filterCreditLines(parseTtmlLines(ttml));
    if (lines.isEmpty) return null;
    return LyricsResult(lines: lines, source: 'Better Lyrics');
  }

  // ---------------------------------------------------------------------------
  // YouTube Music plain fallback
  // ---------------------------------------------------------------------------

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

class _CacheEntry {
  _CacheEntry(this.result, this.fetchedAt);

  final LyricsResult result;
  final DateTime fetchedAt;

  bool get isFresh {
    final ttl = result.syncLevel.index >= LyricsSyncLevel.word.index ? LyricsService._wordTtl : LyricsService._lineTtl;
    return DateTime.now().difference(fetchedAt) < ttl;
  }
}

/// A shared in-flight lyrics resolution with a set of partial-result listeners.
class _Resolution {
  late Future<LyricsResult?> future;
  final Set<void Function(LyricsResult?)> listeners = {};
}

/// Parses LiriQo's `primary` lyrics object into our model.
///
/// LiriQo returns `timed` lines with `{id, text, start, end, words}`; each word
/// is `{text, start, end}` in milliseconds. Providers expose word, syllable,
/// character or line timing; missing word arrays fall back to line timing.
LyricsResult? parseLiriqoPrimary(Map<String, dynamic> primary) {
  final timed = primary['timed'];
  if (timed is! List) return null;
  final lines = <LyricLine>[];
  for (final item in timed) {
    if (item is! Map) continue;
    final rawStart = item['start'];
    final rawEnd = item['end'];
    final begin = rawStart is num ? rawStart.toInt() : null;
    final end = rawEnd is num ? rawEnd.toInt() : null;
    final rawText = item['text'];
    var text = rawText is String ? rawText.replaceAll(RegExp(r'\s+'), ' ').trim() : '';
    final words = <LyricWord>[];
    final rawWords = item['words'];
    if (rawWords is List) {
      for (final w in rawWords) {
        if (w is! Map) continue;
        final wt = w['text'];
        final ws = w['start'];
        final we = w['end'];
        if (wt is! String) continue;
        final startMs = ws is num ? ws.toInt() : null;
        if (startMs == null) continue;
        final endMs = we is num ? we.toInt() : startMs;
        words.add(LyricWord(
          text: wt,
          startMs: startMs,
          endMs: endMs > startMs ? endMs : startMs,
          background: w['isBackground'] == true,
        ));
      }
    }
    if (begin == null && words.isEmpty) continue;
    final lineStart = begin ?? words.first.startMs;
    if (text.isEmpty && words.isNotEmpty) {
      text = words.map((w) => w.text).join().replaceAll(RegExp(r'\s+'), ' ').trim();
    }
    final instrumental = item['isInstrumental'] == true || (text.isEmpty && words.isEmpty);
    if (text.isEmpty && !instrumental) continue;
    if (text.isEmpty && (end == null || end <= lineStart)) continue;
    lines.add(LyricLine(
      time: lineStart,
      endTime: end != null && end > lineStart ? end : null,
      text: text,
      words: words.isEmpty ? const [] : List.unmodifiable(words),
      instrumental: instrumental && text.isEmpty,
    ));
  }
  if (lines.isEmpty) return null;
  lines.sort((a, b) => (a.time ?? 0).compareTo(b.time ?? 0));
  final cleaned = filterCreditLines(finalizeLyricTimes(lines));
  if (cleaned.isEmpty) return null;
  final provider = primary['provider']?.toString() ?? '';
  final label = liriqoProviderLabel(provider);
  return LyricsResult(lines: cleaned, source: 'LiriQo • $label');
}

/// Friendly display name for a LiriQo provider id.
String liriqoProviderLabel(String id) {
  switch (id) {
    case 'qq_portato':
      return 'QQ Music';
    case 'apple_music_liriqo':
      return 'Apple Music';
    case 'unison_community':
      return 'Unison';
    case 'netease':
      return 'NetEase';
    case 'kugou_legato':
      return 'KuGou';
    case 'kuwo':
      return 'Kuwo';
    case 'migu':
      return 'Migu';
    case 'petitlyrics':
      return 'PetitLyrics';
    case 'lrclib':
      return 'LRCLIB';
    case 'ytm_line':
      return 'YouTube Music';
    default:
      return id.isEmpty ? 'LiriQo' : id;
  }
}
