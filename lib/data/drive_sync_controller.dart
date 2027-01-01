import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_config.dart';
import '../core/library_excel.dart';
import '../core/oauth_loopback.dart';
import '../core/sync_merge.dart';
import 'library_controller.dart';
import 'playlist_exporter.dart' show OAuthToken, OAuthTokenStore, PlaylistExportException;

class DriveSyncException implements Exception {
  const DriveSyncException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Google Drive sync using the non-sensitive `drive.file` scope only.
///
/// Everything is stored in files the app itself creates inside a visible
/// `OpenSora` folder in the user's Drive:
///   - `.opensora-sync.json`        versioned library snapshot (source of truth)
///   - `OpenSora Çalma Listelerim.xlsx` human-readable Excel copy
///
/// No OpenSora server, account database or QR pairing is required. Both the
/// phone and the computer simply connect with the same Google account.
class DriveSyncController extends ChangeNotifier {
  DriveSyncController({
    required LibraryController library,
    http.Client? httpClient,
    OAuthTokenStore? tokenStore,
    Future<bool> Function(Uri uri)? browserLauncher,
    String? googleClientId,
    String? googleClientSecret,
    int? googleRedirectPort,
    SharedPreferences? prefs,
    bool autoSync = true,
  })  : _library = library,
        _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null,
        _tokens = tokenStore ?? OAuthTokenStore(),
        _browserLauncher = browserLauncher,
        _googleClientId = googleClientId ?? AppConfig.googleClientId,
        _googleClientSecret = googleClientSecret ?? AppConfig.googleClientSecret,
        _redirectPort = googleRedirectPort ?? AppConfig.googleRedirectPort,
        _prefs = prefs,
        _autoSync = autoSync;

  static const String folderName = 'OpenSora';
  static const String syncFileName = '.opensora-sync.json';
  static const String excelFileName = 'OpenSora Çalma Listelerim.xlsx';
  static const String driveScope = 'https://www.googleapis.com/auth/drive.file';
  static const String _xlsxMime = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  static const String _lastSyncPref = 'driveLastSyncMs';

  final LibraryController _library;
  final http.Client _http;
  final bool _ownsHttp;
  final OAuthTokenStore _tokens;
  final Future<bool> Function(Uri uri)? _browserLauncher;
  final String _googleClientId;
  final String _googleClientSecret;
  final int _redirectPort;
  final SharedPreferences? _prefs;
  final bool _autoSync;

  bool _initialized = false;
  bool _connected = false;
  bool _busy = false;
  bool _syncing = false;
  bool _applyingRemote = false;
  String? _error;
  String? _syncError;
  DateTime? _lastSync;
  Timer? _syncDebounce;
  bool _disposed = false;

  bool get initialized => _initialized;
  bool get isConnected => _connected;
  bool get configured => _googleClientId.trim().isNotEmpty;
  bool get busy => _busy;
  bool get syncing => _syncing;
  String? get error => _error;
  String? get syncError => _syncError;
  DateTime? get lastSync => _lastSync;

  String get redirectUri => 'http://127.0.0.1:$_redirectPort';

  Future<void> init() async {
    if (_initialized) return;
    await _tokens.init();
    _connected = (await _tokens.get('google_drive')) != null;
    final saved = _prefs?.getInt(_lastSyncPref);
    if (saved != null && saved > 0) _lastSync = DateTime.fromMillisecondsSinceEpoch(saved);
    if (_autoSync) _library.addListener(_onLibraryChanged);
    _initialized = true;
    if (_connected && _autoSync) unawaited(syncNow());
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> connect() async {
    if (_busy) return;
    if (!configured) {
      _error = 'GOOGLE_CLIENT_ID tanımlı değil. Uygulamayı Google Cloud client id ile derle.';
      _notify();
      throw DriveSyncException(_error!);
    }
    _busy = true;
    _error = null;
    _notify();
    try {
      final verifier = generatePkceVerifier();
      final challenge = pkceChallenge(verifier);
      final state = generateOAuthState();
      final authUri = Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
        'client_id': _googleClientId,
        'redirect_uri': redirectUri,
        'response_type': 'code',
        'scope': driveScope,
        'access_type': 'offline',
        'prompt': 'consent',
        'include_granted_scopes': 'true',
        'code_challenge_method': 'S256',
        'code_challenge': challenge,
        'state': state,
      });
      final code = await runOAuthLoopback(
        authUri: authUri,
        port: _redirectPort,
        callbackPath: '/',
        expectedState: state,
        launcher: _browserLauncher,
        successMessage: 'Google Drive bağlandı. Bu sekmeyi kapatıp OpenSora\'ya dönebilirsin.',
      );
      final token = await _exchangeCode(code, verifier);
      await _tokens.save('google_drive', token);
      _connected = true;
      _error = null;
      _notify();
      await syncNow();
    } on DriveSyncException catch (e) {
      _error = e.message;
      rethrow;
    } on OAuthException catch (e) {
      _error = e.message;
      throw DriveSyncException(e.message);
    } on PlaylistExportException catch (e) {
      _error = e.message;
      throw DriveSyncException(e.message);
    } catch (_) {
      _error = 'Google Drive bağlantısı kurulamadı.';
      throw DriveSyncException(_error!);
    } finally {
      _busy = false;
      _notify();
    }
  }

  Future<OAuthToken> _exchangeCode(String code, String verifier) async {
    final res = await _http.post(
      Uri.https('oauth2.googleapis.com', '/token'),
      headers: {'content-type': 'application/x-www-form-urlencoded'},
      body: {
        'client_id': _googleClientId,
        if (_googleClientSecret.isNotEmpty) 'client_secret': _googleClientSecret,
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': redirectUri,
        'code_verifier': verifier,
      },
    );
    return _parseToken(res);
  }

  Future<OAuthToken> _refreshToken(String refreshToken) async {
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
    final token = _parseToken(res, previousRefreshToken: refreshToken);
    await _tokens.save('google_drive', token);
    return token;
  }

  OAuthToken _parseToken(http.Response res, {String? previousRefreshToken}) {
    Map<String, dynamic> json = const {};
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map) json = Map<String, dynamic>.from(decoded);
    } catch (_) {}
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final err = json['error'];
      final desc = json['error_description'];
      throw DriveSyncException(
        desc is String && desc.isNotEmpty
            ? desc
            : err is String && err.isNotEmpty
                ? 'Google giriş hatası: $err'
                : 'Google oturumu açılamadı (HTTP ${res.statusCode}).',
      );
    }
    final access = json['access_token'];
    if (access is! String || access.isEmpty) {
      throw const DriveSyncException('Google erişim anahtarı alınamadı.');
    }
    final expiresIn = (json['expires_in'] as num?)?.toInt() ?? 3600;
    return OAuthToken(
      accessToken: access,
      refreshToken: json['refresh_token'] as String? ?? previousRefreshToken,
      expiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
    );
  }

  Future<OAuthToken> _validToken() async {
    final stored = await _tokens.get('google_drive');
    if (stored == null) {
      _connected = false;
      throw const DriveSyncException('Google Drive bağlı değil. Önce Google hesabınla bağlan.');
    }
    if (!stored.isExpired) return stored;
    if (stored.refreshToken == null) {
      _connected = false;
      throw const DriveSyncException('Google Drive oturumu sona erdi. Yeniden bağlan.');
    }
    try {
      return await _refreshToken(stored.refreshToken!);
    } on DriveSyncException {
      _connected = false;
      rethrow;
    }
  }

  Future<void> disconnect() async {
    final stored = await _tokens.get('google_drive');
    if (stored != null) {
      // Best effort token revocation; files in the user's Drive are kept.
      try {
        await _http
            .post(
              Uri.https('oauth2.googleapis.com', '/revoke', {'token': stored.accessToken}),
            )
            .timeout(const Duration(seconds: 6));
      } catch (_) {}
    }
    await _tokens.remove('google_drive');
    _connected = false;
    _lastSync = null;
    _syncError = null;
    _error = null;
    _syncDebounce?.cancel();
    await _prefs?.remove(_lastSyncPref);
    _notify();
  }

  Future<void> _persistLastSync(DateTime value) async {
    _lastSync = value;
    await _prefs?.setInt(_lastSyncPref, value.millisecondsSinceEpoch);
  }

  void _onLibraryChanged() {
    if (!_autoSync || !_connected || _applyingRemote) return;
    _syncDebounce?.cancel();
    _syncDebounce = Timer(const Duration(milliseconds: 3000), () {
      unawaited(syncNow());
    });
  }

  /// Downloads the Drive snapshot, merges it with local data, uploads both the
  /// JSON snapshot and the Excel workbook, and updates the library.
  Future<void> syncNow() async {
    if (!_connected || _syncing) return;
    _syncing = true;
    _syncError = null;
    _notify();
    try {
      final token = await _validToken();
      final folderId = await _ensureFolder(token);
      final syncFile = await _findFile(token, syncFileName, folderId: folderId);
      Map<String, dynamic> remoteState = const {
        'liked': [],
        'playlists': [],
        'recent': [],
        'recentClearedAt': 0,
      };
      if (syncFile != null) {
        remoteState = await _downloadState(token, syncFile) ?? remoteState;
      }
      final localState = _library.exportSyncState();
      final merged = mergeSyncStates(remoteState, localState);
      _applyingRemote = true;
      try {
        _library.applySyncState(merged);
      } finally {
        _applyingRemote = false;
      }

      await _uploadMultipart(
        token,
        fileId: syncFile,
        name: syncFileName,
        mimeType: 'application/json',
        bytes: utf8.encode(jsonEncode(merged)),
        folderId: folderId,
      );

      final excelFile = await _findFile(token, excelFileName, folderId: folderId);
      await _uploadMultipart(
        token,
        fileId: excelFile,
        name: excelFileName,
        mimeType: _xlsxMime,
        bytes: buildLibraryWorkbook(_library),
        folderId: folderId,
      );

      _syncError = null;
      await _persistLastSync(DateTime.now());
    } on DriveSyncException catch (e) {
      _syncError = e.message;
    } catch (_) {
      _syncError = 'Google Drive ile senkronize edilemedi. İnternet bağlantını kontrol et.';
    } finally {
      _syncing = false;
      _notify();
    }
  }

  Map<String, String> _authHeaders(OAuthToken token) => {
        'authorization': 'Bearer ${token.accessToken}',
        'accept': 'application/json',
      };

  Future<Map<String, dynamic>> _driveJson(
    String method,
    String path,
    OAuthToken token, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    final uri = Uri.https('www.googleapis.com', path, query);
    final headers = {
      ..._authHeaders(token),
      if (body != null) 'content-type': 'application/json',
    };
    late http.Response res;
    if (method == 'GET') {
      res = await _http.get(uri, headers: headers).timeout(const Duration(seconds: 30));
    } else if (method == 'PATCH') {
      res = await _http.patch(uri, headers: headers, body: body == null ? null : jsonEncode(body)).timeout(const Duration(seconds: 30));
    } else {
      res = await _http.post(uri, headers: headers, body: body == null ? null : jsonEncode(body)).timeout(const Duration(seconds: 30));
    }
    if (res.statusCode == 401) {
      _connected = false;
      throw const DriveSyncException('Google Drive oturumu sona erdi. Yeniden bağlan.');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw DriveSyncException(_driveError(res, 'Google Drive isteği başarısız'));
    }
    if (res.body.isEmpty) return const {};
    try {
      final decoded = jsonDecode(res.body);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : const {};
    } catch (_) {
      return const {};
    }
  }

  String _driveError(http.Response res, String fallback) {
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map && decoded['error'] is Map) {
        final err = decoded['error'] as Map;
        if (err['message'] is String) return err['message'] as String;
      }
    } catch (_) {}
    if (res.statusCode == 403) {
      return 'Google Drive izni reddedildi. Bağlantıyı kaldırıp yeniden bağlanmayı dene.';
    }
    return '$fallback (HTTP ${res.statusCode})';
  }

  String _escapeQuery(String value) => value.replaceAll('\\', '\\\\').replaceAll("'", "\\'");

  Future<String?> _findFile(OAuthToken token, String name, {String? folderId}) async {
    final q = StringBuffer("name = '${_escapeQuery(name)}' and trashed = false");
    if (folderId != null) q.write(" and '${_escapeQuery(folderId)}' in parents");
    final json = await _driveJson('GET', 'drive/v3/files', token, query: {
      'q': q.toString(),
      'spaces': 'drive',
      'fields': 'files(id,name,modifiedTime)',
      'pageSize': '10',
    });
    final files = json['files'];
    if (files is List && files.isNotEmpty) {
      for (final file in files.whereType<Map>()) {
        if (file['id'] is String) return file['id'] as String;
      }
    }
    return null;
  }

  Future<String> _ensureFolder(OAuthToken token) async {
    final json = await _driveJson('GET', 'drive/v3/files', token, query: {
      'q': "name = '${_escapeQuery(folderName)}' and mimeType = 'application/vnd.google-apps.folder' and trashed = false",
      'spaces': 'drive',
      'fields': 'files(id,name)',
      'pageSize': '10',
    });
    final files = json['files'];
    if (files is List && files.isNotEmpty) {
      for (final file in files.whereType<Map>()) {
        if (file['id'] is String) return file['id'] as String;
      }
    }
    final created = await _driveJson('POST', 'drive/v3/files', token, query: {'fields': 'id'}, body: {
      'name': folderName,
      'mimeType': 'application/vnd.google-apps.folder',
    });
    final id = created['id'];
    if (id is! String || id.isEmpty) throw const DriveSyncException('Drive klasörü oluşturulamadı.');
    return id;
  }

  Future<Map<String, dynamic>?> _downloadState(OAuthToken token, String fileId) async {
    final uri = Uri.https('www.googleapis.com', 'drive/v3/files/$fileId', {'alt': 'media'});
    final res = await _http.get(uri, headers: _authHeaders(token)).timeout(const Duration(seconds: 30));
    if (res.statusCode == 404) return null;
    if (res.statusCode == 401) {
      _connected = false;
      throw const DriveSyncException('Google Drive oturumu sona erdi. Yeniden bağlan.');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw DriveSyncException(_driveError(res, 'Drive senkron dosyası indirilemedi'));
    }
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      // Corrupt remote snapshot: treat as empty instead of overwriting local data.
    }
    return null;
  }

  Future<String> _uploadMultipart(
    OAuthToken token, {
    String? fileId,
    required String name,
    required String mimeType,
    required List<int> bytes,
    required String folderId,
  }) async {
    final boundary = 'opensora_${DateTime.now().microsecondsSinceEpoch}';
    final metadata = <String, dynamic>{
      'name': name,
      if (fileId == null) 'parents': [folderId],
    };
    final builder = BytesBuilder(copy: false)
      ..add(utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n'))
      ..add(utf8.encode(jsonEncode(metadata)))
      ..add(utf8.encode('\r\n--$boundary\r\nContent-Type: $mimeType\r\n\r\n'))
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--'));
    final uri = Uri.https(
      'www.googleapis.com',
      fileId == null ? 'upload/drive/v3/files' : 'upload/drive/v3/files/$fileId',
      {'uploadType': 'multipart', 'fields': 'id'},
    );
    final headers = {
      ..._authHeaders(token),
      'content-type': 'multipart/related; boundary=$boundary',
    };
    final res = await (fileId == null
            ? _http.post(uri, headers: headers, body: builder.toBytes())
            : _http.patch(uri, headers: headers, body: builder.toBytes()))
        .timeout(const Duration(seconds: 45));
    if (res.statusCode == 401) {
      _connected = false;
      throw const DriveSyncException('Google Drive oturumu sona erdi. Yeniden bağlan.');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw DriveSyncException(_driveError(res, 'Google Drive\'a yüklenemedi'));
    }
    try {
      final json = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
      return json['id'] as String? ?? '';
    } catch (_) {
      return '';
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _syncDebounce?.cancel();
    if (_autoSync) _library.removeListener(_onLibraryChanged);
    if (_ownsHttp) _http.close();
    super.dispose();
  }
}
