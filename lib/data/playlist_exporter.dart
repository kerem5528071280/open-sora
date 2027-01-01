import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../core/app_config.dart';
import '../core/models.dart';
import '../core/oauth_loopback.dart';
import '../core/playlist_matcher.dart';

class PlaylistExportException implements Exception {
  const PlaylistExportException(this.message);

  final String message;

  @override
  String toString() => message;
}

class PlaylistExportProgress {
  const PlaylistExportProgress({required this.message, this.current, this.total});

  final String message;
  final int? current;
  final int? total;

  double? get fraction => current != null && total != null && total! > 0 ? (current! / total!).clamp(0.0, 1.0) : null;
}

class PlaylistExportOutcome {
  const PlaylistExportOutcome({
    required this.platformLabel,
    required this.playlistName,
    required this.playlistId,
    required this.total,
    required this.added,
    this.unmatched = const [],
    this.warning,
  });

  final String platformLabel;
  final String playlistName;
  final String playlistId;
  final int total;
  final int added;
  final List<String> unmatched;
  final String? warning;
}

typedef ExportProgressCallback = void Function(PlaylistExportProgress progress);

class OAuthToken {
  const OAuthToken({required this.accessToken, this.refreshToken, required this.expiresAt});

  final String accessToken;
  final String? refreshToken;
  final DateTime expiresAt;

  bool get isExpired => DateTime.now().isAfter(expiresAt.subtract(const Duration(seconds: 60)));

  factory OAuthToken.fromJson(Map<String, dynamic> json) => OAuthToken(
        accessToken: json['accessToken'] as String? ?? '',
        refreshToken: json['refreshToken'] as String?,
        expiresAt: DateTime.fromMillisecondsSinceEpoch((json['expiresAt'] as num?)?.toInt() ?? 0),
      );

  Map<String, dynamic> toJson() => {
        'accessToken': accessToken,
        if (refreshToken != null) 'refreshToken': refreshToken,
        'expiresAt': expiresAt.millisecondsSinceEpoch,
      };
}

/// Stores OAuth tokens in an app-private JSON file (chmod 600 on Linux).
class OAuthTokenStore {
  OAuthTokenStore({Directory? directory}) : _dir = directory;

  Directory? _dir;
  File? _file;
  Map<String, dynamic> _data = {};
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    final dir = _dir ?? Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}opensora');
    _dir = dir;
    await dir.create(recursive: true);
    _file = File('${dir.path}${Platform.pathSeparator}oauth_tokens.json');
    if (await _file!.exists()) {
      try {
        final decoded = jsonDecode(await _file!.readAsString());
        if (decoded is Map) _data = Map<String, dynamic>.from(decoded);
      } catch (_) {
        _data = {};
      }
    }
    _initialized = true;
  }

  Future<void> _save() async {
    final file = _file;
    if (file == null) return;
    try {
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(_data), flush: true);
      await tmp.rename(file.path);
      if (Platform.isLinux) {
        unawaited(Process.run('chmod', ['600', file.path]).then((_) {}, onError: (_) {}));
      }
    } catch (_) {
      // Ignore storage errors; tokens stay in memory for this session.
    }
  }

  Future<OAuthToken?> get(String key) async {
    if (!_initialized) await init();
    final raw = _data[key];
    if (raw is! Map) return null;
    final token = OAuthToken.fromJson(Map<String, dynamic>.from(raw));
    return token.accessToken.isEmpty ? null : token;
  }

  Future<void> save(String key, OAuthToken token) async {
    if (!_initialized) await init();
    _data[key] = token.toJson();
    await _save();
  }

  Future<void> remove(String key) async {
    if (!_initialized) await init();
    _data.remove(key);
    await _save();
  }
}

/// Exports OpenSora playlists to Spotify / YouTube Music using official OAuth.
///
/// Client ids are compile-time configuration (see [AppConfig]). No client
/// secrets are required for Spotify PKCE; Google's installed-app client may
/// provide an optional client secret via `--dart-define=GOOGLE_CLIENT_SECRET`.
class PlaylistExporter {
  PlaylistExporter({
    http.Client? httpClient,
    OAuthTokenStore? tokenStore,
    Future<bool> Function(Uri uri)? browserLauncher,
    String? spotifyClientId,
    String? googleClientId,
    String? googleClientSecret,
    int? spotifyRedirectPort,
    int? googleRedirectPort,
  })  : _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null,
        _tokens = tokenStore ?? OAuthTokenStore(),
        _browserLauncher = browserLauncher,
        _spotifyClientId = spotifyClientId ?? AppConfig.spotifyClientId,
        _googleClientId = googleClientId ?? AppConfig.googleClientId,
        _googleClientSecret = googleClientSecret ?? AppConfig.googleClientSecret,
        _spotifyRedirectPort = spotifyRedirectPort ?? AppConfig.spotifyRedirectPort,
        _googleRedirectPort = googleRedirectPort ?? AppConfig.googleRedirectPort;

  final http.Client _http;
  final bool _ownsHttp;
  final OAuthTokenStore _tokens;
  final Future<bool> Function(Uri uri)? _browserLauncher;
  final String _spotifyClientId;
  final String _googleClientId;
  final String _googleClientSecret;
  final int _spotifyRedirectPort;
  final int _googleRedirectPort;

  bool get spotifyConfigured => _spotifyClientId.trim().isNotEmpty;
  bool get youtubeConfigured => _googleClientId.trim().isNotEmpty;
  bool get isYouTubeConfigured => youtubeConfigured;
  bool get isSpotifyConfigured => spotifyConfigured;

  Future<void> init() => _tokens.init();

  Future<bool> isSpotifyConnected() async => (await _tokens.get('spotify')) != null;
  Future<bool> isYouTubeConnected() async => (await _tokens.get('youtube')) != null;

  Future<void> disconnectSpotify() => _tokens.remove('spotify');
  Future<void> disconnectYouTubeMusic() => _tokens.remove('youtube');

  // ---------------------------------------------------------------------------
  // Spotify
  // ---------------------------------------------------------------------------

  String get _spotifyRedirectUri => 'http://127.0.0.1:$_spotifyRedirectPort/callback';

  Future<OAuthToken> connectSpotify() async {
    if (!spotifyConfigured) {
      throw const PlaylistExportException(
        'Spotify dışa aktarma yapılandırılmamış. Uygulamayı --dart-define=SPOTIFY_CLIENT_ID=... ile derle.',
      );
    }
    final verifier = generatePkceVerifier();
    final challenge = pkceChallenge(verifier);
    final state = generateOAuthState();
    final authUri = Uri.https('accounts.spotify.com', '/authorize', {
      'client_id': _spotifyClientId,
      'response_type': 'code',
      'redirect_uri': _spotifyRedirectUri,
      'scope': 'playlist-modify-private playlist-modify-public user-read-private',
      'code_challenge_method': 'S256',
      'code_challenge': challenge,
      'state': state,
    });
    final code = await runOAuthLoopback(
      authUri: authUri,
      port: _spotifyRedirectPort,
      expectedState: state,
      launcher: _browserLauncher,
      successMessage: 'Spotify bağlandı. Bu sekmeyi kapatıp OpenSora\'ya dönebilirsin.',
    );
    final token = await _exchangeSpotifyCode(code, verifier);
    await _tokens.save('spotify', token);
    return token;
  }

  Future<OAuthToken> _exchangeSpotifyCode(String code, String verifier) async {
    final res = await _http.post(
      Uri.https('accounts.spotify.com', '/api/token'),
      headers: {'content-type': 'application/x-www-form-urlencoded'},
      body: {
        'client_id': _spotifyClientId,
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': _spotifyRedirectUri,
        'code_verifier': verifier,
      },
    );
    return _parseSpotifyTokenResponse(res);
  }

  Future<OAuthToken> _refreshSpotifyToken(String refreshToken) async {
    final res = await _http.post(
      Uri.https('accounts.spotify.com', '/api/token'),
      headers: {'content-type': 'application/x-www-form-urlencoded'},
      body: {
        'client_id': _spotifyClientId,
        'grant_type': 'refresh_token',
        'refresh_token': refreshToken,
      },
    );
    final token = _parseSpotifyTokenResponse(res, previousRefreshToken: refreshToken);
    await _tokens.save('spotify', token);
    return token;
  }

  OAuthToken _parseSpotifyTokenResponse(http.Response res, {String? previousRefreshToken}) {
    Map<String, dynamic> json = const {};
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map) json = Map<String, dynamic>.from(decoded);
    } catch (_) {}
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final err = json['error'];
      final desc = json['error_description'];
      final message = desc is String && desc.isNotEmpty
          ? desc
          : err is String
              ? 'Spotify token hatası: $err'
              : 'Spotify oturumu açılamadı (HTTP ${res.statusCode}).';
      throw PlaylistExportException(message);
    }
    final access = json['access_token'];
    if (access is! String || access.isEmpty) {
      throw const PlaylistExportException('Spotify erişim anahtarı alınamadı.');
    }
    final expiresIn = (json['expires_in'] as num?)?.toInt() ?? 3600;
    return OAuthToken(
      accessToken: access,
      refreshToken: json['refresh_token'] as String? ?? previousRefreshToken,
      expiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
    );
  }

  Future<OAuthToken> _ensureSpotifyToken() async {
    final stored = await _tokens.get('spotify');
    if (stored != null && !stored.isExpired) return stored;
    if (stored?.refreshToken != null) {
      try {
        return await _refreshSpotifyToken(stored!.refreshToken!);
      } on PlaylistExportException {
        // Fall through to a fresh browser login.
      }
    }
    return connectSpotify();
  }

  Future<http.Response> _spotifyApi(
    String method,
    String path,
    OAuthToken token, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    final uri = Uri.https('api.spotify.com', path, query);
    final headers = {
      'authorization': 'Bearer ${token.accessToken}',
      'content-type': 'application/json',
      'accept': 'application/json',
    };
    for (var attempt = 0; attempt < 3; attempt++) {
      final response = method == 'GET'
          ? await _http.get(uri, headers: headers).timeout(const Duration(seconds: 25))
          : await _http
              .post(uri, headers: headers, body: body == null ? null : jsonEncode(body))
              .timeout(const Duration(seconds: 25));
      if (response.statusCode == 429 && attempt < 2) {
        final retryAfter = int.tryParse(response.headers['retry-after'] ?? '') ?? (attempt + 1);
        await Future<void>.delayed(Duration(seconds: retryAfter.clamp(1, 5)));
        continue;
      }
      if (response.statusCode == 401) {
        throw const PlaylistExportException('Spotify oturumunun süresi doldu. Tekrar bağlanıp dene.');
      }
      return response;
    }
    throw const PlaylistExportException('Spotify çok fazla istek aldı; biraz sonra tekrar dene.');
  }

  String _spotifyError(http.Response res, String fallback) {
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map) {
        final err = decoded['error'];
        if (err is Map && err['message'] is String) return err['message'] as String;
        if (err is String && err.isNotEmpty) return err;
      }
    } catch (_) {}
    if (res.statusCode == 403) {
      return 'Spotify izni reddedildi. Uygulama Development Mode\'daysa Spotify hesabını kullanıcılara eklemen gerekebilir.';
    }
    return '$fallback (HTTP ${res.statusCode})';
  }

  Future<String?> _findSpotifyUri(Track track, OAuthToken token) async {
    final candidate = ImportedTrackCandidate(
      title: track.title,
      artists: track.artistLine,
      durationMs: track.duration?.inMilliseconds,
    );
    if (candidate.title.trim().isEmpty) return null;
    final firstArtist = firstArtistName(track.artistLine) ?? '';
    final queries = <String>[];
    final full = 'track:${titleForQuery(track.title)}${firstArtist.isEmpty ? '' : ' artist:$firstArtist'}'.trim();
    if (full.isNotEmpty) queries.add(full);
    final plain = '${track.title} ${track.artistLine}'.trim();
    if (plain.isNotEmpty && plain != full) queries.add(plain);

    String? bestUri;
    var bestScore = double.negativeInfinity;
    for (final query in queries) {
      final res = await _spotifyApi('GET', '/v1/search', token, query: {'q': query, 'type': 'track', 'limit': '5'});
      if (res.statusCode < 200 || res.statusCode >= 300) break;
      Map<String, dynamic> json;
      try {
        json = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
      } catch (_) {
        continue;
      }
      final items = ((json['tracks'] as Map?)?['items'] as List?) ?? const [];
      for (final raw in items.whereType<Map>()) {
        final item = Map<String, dynamic>.from(raw);
        final name = item['name'] as String? ?? '';
        if (name.isEmpty) continue;
        final artists = (item['artists'] as List? ?? const [])
            .whereType<Map>()
            .map((a) => (a['name'] ?? '').toString())
            .where((s) => s.isNotEmpty)
            .join(', ');
        final durationMs = (item['duration_ms'] as num?)?.toInt();
        final result = Track(
          videoId: (item['id'] ?? item['uri'] ?? '').toString(),
          title: name,
          artists: artists.isEmpty ? const [] : [ArtistRef(name: artists)],
          duration: durationMs != null ? Duration(milliseconds: durationMs) : null,
        );
        final score = scoreTrackMatch(candidate, result);
        final uri = item['uri'] as String?;
        if (uri != null && uri.isNotEmpty && score > bestScore) {
          bestScore = score;
          bestUri = uri;
        }
      }
      if (bestScore >= 78) break;
    }
    return bestScore >= kPlaylistMinMatchScore ? bestUri : null;
  }

  Future<PlaylistExportOutcome> exportToSpotify(
    LocalPlaylist playlist, {
    ExportProgressCallback? onProgress,
  }) async {
    if (playlist.tracks.isEmpty) throw const PlaylistExportException('Bu çalma listesi boş.');
    onProgress?.call(const PlaylistExportProgress(message: 'Spotify\'a bağlanılıyor…'));
    final token = await _ensureSpotifyToken();

    final me = await _spotifyApi('GET', '/v1/me', token);
    if (me.statusCode < 200 || me.statusCode >= 300) {
      throw PlaylistExportException(_spotifyError(me, 'Spotify profili alınamadı'));
    }
    final userId = (Map<String, dynamic>.from(jsonDecode(me.body) as Map)['id'] ?? '').toString();
    if (userId.isEmpty) throw const PlaylistExportException('Spotify kullanıcı kimliği alınamadı.');

    final create = await _spotifyApi('POST', '/v1/users/$userId/playlists', token, body: {
      'name': playlist.name,
      'public': false,
      'description': 'OpenSora ile aktarıldı',
    });
    if (create.statusCode < 200 || create.statusCode >= 300) {
      throw PlaylistExportException(_spotifyError(create, 'Spotify çalma listesi oluşturulamadı'));
    }
    final createdId = ((Map<String, dynamic>.from(jsonDecode(create.body) as Map)['id']) ?? '').toString();
    if (createdId.isEmpty) throw const PlaylistExportException('Spotify çalma listesi kimliği alınamadı.');

    final uris = <String>[];
    final unmatched = <String>[];
    final total = playlist.tracks.length;
    for (var i = 0; i < total; i++) {
      final track = playlist.tracks[i];
      onProgress?.call(PlaylistExportProgress(
        message: 'Spotify\'da şarkılar eşleştiriliyor',
        current: i + 1,
        total: total,
      ));
      String? uri;
      try {
        uri = await _findSpotifyUri(track, token);
      } catch (_) {
        uri = null;
      }
      if (uri == null) {
        unmatched.add(track.artistLine.isEmpty ? track.title : '${track.title} — ${track.artistLine}');
      } else {
        uris.add(uri);
      }
    }

    var added = 0;
    String? warning;
    for (var offset = 0; offset < uris.length; offset += 100) {
      final batch = uris.sublist(offset, offset + 100 > uris.length ? uris.length : offset + 100);
      onProgress?.call(PlaylistExportProgress(
        message: 'Spotify listesine ekleniyor',
        current: added,
        total: uris.length,
      ));
      var res = await _spotifyApi('POST', '/v1/playlists/$createdId/tracks', token, body: {'uris': batch});
      if (res.statusCode == 404 || res.statusCode == 405) {
        res = await _spotifyApi('POST', '/v1/playlists/$createdId/items', token, body: {'uris': batch});
      }
      if (res.statusCode >= 200 && res.statusCode < 300) {
        added += batch.length;
      } else {
        warning = _spotifyError(res, 'Şarkılar Spotify listesine eklenemedi');
      }
    }

    onProgress?.call(PlaylistExportProgress(message: 'Spotify listesi hazır', current: total, total: total));
    return PlaylistExportOutcome(
      platformLabel: 'Spotify',
      playlistName: playlist.name,
      playlistId: createdId,
      total: total,
      added: added,
      unmatched: unmatched,
      warning: warning ?? (added == 0 && uris.isEmpty ? 'Hiçbir şarkı Spotify kataloğunda eşleştirilemedi.' : null),
    );
  }

  // ---------------------------------------------------------------------------
  // YouTube Music
  // ---------------------------------------------------------------------------

  String get _googleRedirectUri => 'http://127.0.0.1:$_googleRedirectPort';

  Future<OAuthToken> connectYouTubeMusic() async {
    if (!youtubeConfigured) {
      throw const PlaylistExportException(
        'YouTube Music dışa aktarma yapılandırılmamış. Uygulamayı --dart-define=GOOGLE_CLIENT_ID=... ile derle.',
      );
    }
    final verifier = generatePkceVerifier();
    final challenge = pkceChallenge(verifier);
    final state = generateOAuthState();
    final authUri = Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
      'client_id': _googleClientId,
      'redirect_uri': _googleRedirectUri,
      'response_type': 'code',
      'scope': 'https://www.googleapis.com/auth/youtube',
      'access_type': 'offline',
      'prompt': 'consent',
      'include_granted_scopes': 'true',
      'code_challenge_method': 'S256',
      'code_challenge': challenge,
      'state': state,
    });
    final code = await runOAuthLoopback(
      authUri: authUri,
      port: _googleRedirectPort,
      callbackPath: '/',
      expectedState: state,
      launcher: _browserLauncher,
      successMessage: 'YouTube Music bağlandı. Bu sekmeyi kapatıp OpenSora\'ya dönebilirsin.',
    );
    final token = await _exchangeGoogleCode(code, verifier);
    await _tokens.save('youtube', token);
    return token;
  }

  Future<OAuthToken> _exchangeGoogleCode(String code, String verifier) async {
    final res = await _http.post(
      Uri.https('oauth2.googleapis.com', '/token'),
      headers: {'content-type': 'application/x-www-form-urlencoded'},
      body: {
        'client_id': _googleClientId,
        if (_googleClientSecret.isNotEmpty) 'client_secret': _googleClientSecret,
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': _googleRedirectUri,
        'code_verifier': verifier,
      },
    );
    return _parseGoogleTokenResponse(res);
  }

  Future<OAuthToken> _refreshGoogleToken(String refreshToken) async {
    final res = await _http.post(
      Uri.https('oauth2.googleapis.com', '/token'),
      headers: {'content-type': 'application/x-www-form-urlencoded'},
      body: {
        'client_id': _googleClientId,
        if (_googleClientSecret.isNotEmpty) 'client_secret': _googleClientSecret,
        'grant_type': 'refresh_token',
        'refresh_token': refreshToken,
      },
    );
    final token = _parseGoogleTokenResponse(res, previousRefreshToken: refreshToken);
    await _tokens.save('youtube', token);
    return token;
  }

  OAuthToken _parseGoogleTokenResponse(http.Response res, {String? previousRefreshToken}) {
    Map<String, dynamic> json = const {};
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map) json = Map<String, dynamic>.from(decoded);
    } catch (_) {}
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final err = json['error'];
      final desc = json['error_description'];
      throw PlaylistExportException(
        desc is String && desc.isNotEmpty
            ? desc
            : err is String && err.isNotEmpty
                ? 'Google giriş hatası: $err'
                : 'Google oturumu açılamadı (HTTP ${res.statusCode}).',
      );
    }
    final access = json['access_token'];
    if (access is! String || access.isEmpty) {
      throw const PlaylistExportException('Google erişim anahtarı alınamadı.');
    }
    final expiresIn = (json['expires_in'] as num?)?.toInt() ?? 3600;
    return OAuthToken(
      accessToken: access,
      refreshToken: json['refresh_token'] as String? ?? previousRefreshToken,
      expiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
    );
  }

  Future<OAuthToken> _ensureYouTubeToken() async {
    final stored = await _tokens.get('youtube');
    if (stored != null && !stored.isExpired) return stored;
    if (stored?.refreshToken != null) {
      try {
        return await _refreshGoogleToken(stored!.refreshToken!);
      } on PlaylistExportException {
        // Fall through to a fresh browser login.
      }
    }
    return connectYouTubeMusic();
  }

  Future<http.Response> _youtubePost(
    String path,
    OAuthToken token,
    Map<String, dynamic> body, {
    Map<String, String>? query,
  }) async {
    final uri = Uri.https('www.googleapis.com', path, query);
    return _http
        .post(
          uri,
          headers: {
            'authorization': 'Bearer ${token.accessToken}',
            'content-type': 'application/json',
            'accept': 'application/json',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 25));
  }

  String? _youtubeQuotaError(http.Response res) {
    if (res.statusCode != 403) return null;
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map) {
        final error = decoded['error'];
        if (error is Map) {
          final errors = error['errors'];
          if (errors is List) {
            for (final raw in errors.whereType<Map>()) {
              final reason = raw['reason'];
              if (reason == 'quotaExceeded' || reason == 'dailyLimitExceeded') {
                return 'YouTube API günlük kotası doldu. Bir sonraki kotayla yeniden deneyebilir veya daha küçük bir liste aktarabilirsin.';
              }
            }
          }
        }
      }
    } catch (_) {}
    return null;
  }

  String _youtubeError(http.Response res, String fallback) {
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map) {
        final err = decoded['error'];
        if (err is Map && err['message'] is String) return err['message'] as String;
      }
    } catch (_) {}
    return '$fallback (HTTP ${res.statusCode})';
  }

  Future<PlaylistExportOutcome> exportToYouTubeMusic(
    LocalPlaylist playlist, {
    ExportProgressCallback? onProgress,
  }) async {
    if (playlist.tracks.isEmpty) throw const PlaylistExportException('Bu çalma listesi boş.');
    onProgress?.call(const PlaylistExportProgress(message: 'YouTube Music\'e bağlanılıyor…'));
    final token = await _ensureYouTubeToken();

    final create = await _youtubePost(
      'youtube/v3/playlists',
      token,
      {
        'snippet': {
          'title': playlist.name,
          'description': 'OpenSora ile aktarıldı',
        },
        'status': {'privacyStatus': 'private'},
      },
      query: {'part': 'snippet,status'},
    );
    if (create.statusCode < 200 || create.statusCode >= 300) {
      final quota = _youtubeQuotaError(create);
      throw PlaylistExportException(quota ?? _youtubeError(create, 'YouTube Music çalma listesi oluşturulamadı'));
    }
    final createdId = ((Map<String, dynamic>.from(jsonDecode(create.body) as Map)['id']) ?? '').toString();
    if (createdId.isEmpty) throw const PlaylistExportException('YouTube Music çalma listesi kimliği alınamadı.');

    final total = playlist.tracks.length;
    var added = 0;
    final skipped = <String>[];
    String? warning;

    for (var i = 0; i < total; i++) {
      final track = playlist.tracks[i];
      onProgress?.call(PlaylistExportProgress(
        message: 'YouTube Music listesine ekleniyor',
        current: i + 1,
        total: total,
      ));
      if (track.videoId.trim().isEmpty) {
        skipped.add(track.title);
        continue;
      }
      final res = await _youtubePost(
        'youtube/v3/playlistItems',
        token,
        {
          'snippet': {
            'playlistId': createdId,
            'resourceId': {'kind': 'youtube#video', 'videoId': track.videoId},
          },
        },
        query: {'part': 'snippet'},
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        added++;
        continue;
      }
      final quota = _youtubeQuotaError(res);
      if (quota != null) {
        warning = quota;
        skipped.addAll(playlist.tracks.sublist(i).map((t) => t.title));
        break;
      }
      skipped.add(track.title);
    }

    onProgress?.call(PlaylistExportProgress(message: 'YouTube Music listesi hazır', current: total, total: total));
    return PlaylistExportOutcome(
      platformLabel: 'YouTube Music',
      playlistName: playlist.name,
      playlistId: createdId,
      total: total,
      added: added,
      unmatched: skipped,
      warning: warning ?? (skipped.isNotEmpty ? '${skipped.length} şarkı eklenemedi.' : null),
    );
  }

  void dispose() {
    if (_ownsHttp) _http.close();
  }
}
