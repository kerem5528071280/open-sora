import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/models.dart';
import '../core/music_api.dart';
import '../data/library_controller.dart';
import '../data/settings_controller.dart';

class ResolvedStream {
  const ResolvedStream({
    required this.url,
    required this.isLocal,
    this.itag = 0,
    this.mimeType = '',
    this.expiresAt,
    this.source = 'youtube',
    this.contentLength = 0,
  });

  final String url;
  final bool isLocal;
  final int itag;
  final String mimeType;
  final DateTime? expiresAt;
  final String source;

  /// Size of the remote stream in bytes (0 when unknown).
  final int contentLength;

  /// YouTube's media URLs are IP-bound and play fine without extra headers, so
  /// mpv/ExoPlayer fetch them directly. Passing headers here would make
  /// just_audio route the stream through its local proxy, which breaks mpv.
  Map<String, String>? get headers => null;
}

/// Turns a [Track] into something playable: local download → cached URL →
/// InnerTube (visionOS client, IOS fallback) → yt-dlp fallback on desktop.
class StreamResolver {
  StreamResolver({required this.api, required this.library, required this.settings});

  final MusicApi api;
  final LibraryController library;
  final SettingsController settings;

  final Map<String, ResolvedStream> _cache = {};
  final Map<String, Future<ResolvedStream>> _inflight = {};

  void clearCache() => _cache.clear();

  void invalidate(String videoId) {
    _cache.removeWhere((key, _) => key.startsWith('$videoId:') || key.startsWith('dl:$videoId'));
  }

  String _key(String videoId, {required bool forDownload}) =>
      forDownload ? 'dl:$videoId' : '$videoId:${settings.quality.name}';

  Future<ResolvedStream> resolve(Track track, {bool forDownload = false}) async {
    // 1) Existing download wins (offline playback).
    if (!forDownload) {
      final local = library.downloadOf(track.videoId);
      if (local != null) {
        final f = File(local.path);
        if (await f.exists()) {
          return ResolvedStream(url: local.path, isLocal: true, itag: local.itag, mimeType: local.mimeType);
        }
      }
    }
    final key = _key(track.videoId, forDownload: forDownload);
    final cached = _cache[key];
    if (cached != null) {
      final exp = cached.expiresAt;
      if (exp == null || exp.isAfter(DateTime.now().add(const Duration(minutes: 5)))) return cached;
      _cache.remove(key);
    }
    final pending = _inflight[key];
    if (pending != null) return pending;
    final future = _resolveRemote(track.videoId, key, forDownload: forDownload);
    _inflight[key] = future;
    try {
      return await future;
    } finally {
      _inflight.remove(key);
    }
  }

  /// Drops cached stream info and resolves a fresh media URL. Used by the
  /// media proxy when a URL starts rejecting later byte ranges mid-playback.
  Future<ResolvedStream> refresh(Track track, {bool forDownload = false}) async {
    final key = _key(track.videoId, forDownload: forDownload);
    _cache.remove(key);
    _inflight.remove(key);
    return resolve(track, forDownload: forDownload);
  }

  Future<ResolvedStream> _resolveRemote(String videoId, String key, {required bool forDownload}) async {
    Object? firstError;
    // 2) InnerTube player endpoint (visionOS client → direct audio URLs).
    try {
      final info = await api.getStreamInfo(videoId, quality: settings.quality, preferM4a: forDownload);
      final res = ResolvedStream(
        url: info.url,
        isLocal: false,
        itag: info.itag,
        mimeType: info.mimeType,
        expiresAt: info.expiresAt,
        contentLength: info.contentLength,
      );
      _cache[key] = res;
      return res;
    } on MusicApiException catch (e) {
      firstError = e;
      // Unplayable content won't get better with a fallback extractor.
      if (e.message.contains('oynatılamıyor')) rethrow;
    } catch (e) {
      firstError = e;
    }

    // 3) yt-dlp (desktop only, optional).
    if (settings.useYtDlp && (Platform.isLinux || Platform.isWindows || Platform.isMacOS)) {
      try {
        final url = await _resolveWithYtDlp(videoId);
        var contentLength = 0;
        try {
          contentLength = int.tryParse(Uri.parse(url).queryParameters['clen'] ?? '') ?? 0;
        } catch (_) {}
        final res = ResolvedStream(
          url: url,
          isLocal: false,
          source: 'yt-dlp',
          expiresAt: DateTime.now().add(const Duration(hours: 5)),
          contentLength: contentLength,
        );
        _cache[key] = res;
        return res;
      } catch (_) {
        // Keeps firstError from the InnerTube attempt.
      }
    }
    throw MusicApiException(
      firstError is MusicApiException ? '${firstError.message} Yedek çıkarıcı da başarısız oldu.' : 'Akış adresi çözülemedi.',
      isNetwork: true,
    );
  }

  Future<String> _resolveWithYtDlp(String videoId) async {
    final result = await Process.run(
      'yt-dlp',
      [
        '-f',
        'bestaudio[ext=m4a]/bestaudio',
        '-g',
        '--no-playlist',
        '--no-warnings',
        'https://music.youtube.com/watch?v=$videoId',
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    ).timeout(const Duration(seconds: 25));
    if (result.exitCode != 0) {
      throw MusicApiException('yt-dlp başarısız oldu.');
    }
    for (final line in (result.stdout as String).split('\n')) {
      final l = line.trim();
      if (l.startsWith('http')) return l;
    }
    throw MusicApiException('yt-dlp bir adres döndürmedi.');
  }

  /// Warms the cache for the next track without blocking playback.
  Future<void> prefetch(Track? track) async {
    if (track == null) return;
    try {
      await resolve(track);
    } catch (_) {
      // ignore prefetch errors
    }
  }
}
