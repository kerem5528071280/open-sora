import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../core/app_config.dart';
import 'library_controller.dart';

class AccountException implements Exception {
  const AccountException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class AccountUser {
  const AccountUser({required this.id, required this.email});

  final int id;
  final String email;

  factory AccountUser.fromJson(Map<String, dynamic> json) => AccountUser(
        id: (json['id'] as num?)?.toInt() ?? 0,
        email: json['email'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {'id': id, 'email': email};
}

class AccountDevice {
  const AccountDevice({
    required this.id,
    required this.deviceName,
    required this.platform,
    required this.createdAt,
    required this.lastSeenAt,
    required this.current,
  });

  final int id;
  final String deviceName;
  final String platform;
  final DateTime createdAt;
  final DateTime lastSeenAt;
  final bool current;

  factory AccountDevice.fromJson(Map<String, dynamic> json) => AccountDevice(
        id: (json['id'] as num?)?.toInt() ?? 0,
        deviceName: json['deviceName'] as String? ?? '',
        platform: json['platform'] as String? ?? '',
        createdAt: DateTime.fromMillisecondsSinceEpoch((json['createdAt'] as num?)?.toInt() ?? 0),
        lastSeenAt: DateTime.fromMillisecondsSinceEpoch((json['lastSeenAt'] as num?)?.toInt() ?? 0),
        current: json['current'] == true,
      );
}

class PairingSession {
  const PairingSession({
    required this.code,
    required this.secret,
    required this.expiresAt,
    required this.deepLink,
  });

  final String code;
  final String secret;
  final DateTime expiresAt;
  final String deepLink;
}

/// Account, device pairing and cloud sync controller.
///
/// The sync server stores only library metadata. Audio downloads never leave
/// the device. Tokens are stored in an app-private file (chmod 600 on Linux).
class AccountController extends ChangeNotifier {
  AccountController({
    required LibraryController library,
    http.Client? httpClient,
    Directory? storageDir,
    String? baseUrl,
    bool autoSync = true,
  })  : _library = library,
        _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null,
        _storageDir = storageDir,
        _baseUrl = _normalizeBaseUrl(baseUrl ?? AppConfig.apiBaseUrl),
        _autoSync = autoSync;

  final LibraryController _library;
  final http.Client _http;
  final bool _ownsHttp;
  final Directory? _storageDir;
  final bool _autoSync;

  String _baseUrl;
  String? _token;
  AccountUser? _user;
  File? _sessionFile;
  bool _initialized = false;
  bool _busy = false;
  bool _syncing = false;
  bool _applyingRemote = false;
  String? _error;
  String? _syncError;
  DateTime? _lastSync;
  Timer? _syncDebounce;
  bool _disposed = false;

  bool get initialized => _initialized;
  bool get isLoggedIn => _token != null && _user != null;
  AccountUser? get user => _user;
  String get baseUrl => _baseUrl;
  bool get busy => _busy;
  bool get syncing => _syncing;
  String? get error => _error;
  String? get syncError => _syncError;
  DateTime? get lastSync => _lastSync;

  static String _normalizeBaseUrl(String value) {
    var url = value.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url.isEmpty ? AppConfig.apiBaseUrl : url;
  }

  String get platformName {
    if (Platform.isAndroid) return 'android';
    if (Platform.isWindows) return 'windows';
    if (Platform.isLinux) return 'linux';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isIOS) return 'ios';
    return Platform.operatingSystem;
  }

  String get deviceLabel {
    if (Platform.isAndroid) return 'Android telefon';
    if (Platform.isWindows) return 'Windows bilgisayar';
    if (Platform.isLinux) return 'Linux bilgisayar';
    if (Platform.isMacOS) return 'Mac bilgisayar';
    if (Platform.isIOS) return 'iPhone';
    return Platform.operatingSystem;
  }

  Future<void> init() async {
    if (_initialized) return;
    Directory dir;
    if (_storageDir != null) {
      dir = _storageDir;
    } else {
      final support = await getApplicationSupportDirectory();
      dir = Directory('${support.path}${Platform.pathSeparator}opensora');
    }
    await dir.create(recursive: true);
    _sessionFile = File('${dir.path}${Platform.pathSeparator}session.json');
    if (await _sessionFile!.exists()) {
      try {
        final decoded = jsonDecode(await _sessionFile!.readAsString());
        if (decoded is Map) {
          final json = Map<String, dynamic>.from(decoded);
          final savedUrl = json['serverUrl'];
          if (savedUrl is String && savedUrl.trim().isNotEmpty) {
            _baseUrl = _normalizeBaseUrl(savedUrl);
          }
          final token = json['token'];
          final rawUser = json['user'];
          if (token is String && token.isNotEmpty && rawUser is Map) {
            _token = token;
            _user = AccountUser.fromJson(Map<String, dynamic>.from(rawUser));
          }
          final last = json['lastSync'];
          if (last is num && last > 0) {
            _lastSync = DateTime.fromMillisecondsSinceEpoch(last.toInt());
          }
        }
      } catch (_) {
        // Corrupt session file: ignore and require a fresh login.
      }
    }
    _library.addListener(_onLibraryChanged);
    _initialized = true;
    if (_token != null) {
      unawaited(syncNow());
    }
    _notify();
  }

  Future<void> _persist() async {
    final file = _sessionFile;
    if (file == null) return;
    final data = <String, dynamic>{
      'serverUrl': _baseUrl,
      if (_token != null) 'token': _token,
      if (_user != null) 'user': _user!.toJson(),
      if (_lastSync != null) 'lastSync': _lastSync!.millisecondsSinceEpoch,
    };
    try {
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(data), flush: true);
      await tmp.rename(file.path);
      if (Platform.isLinux) {
        // Best effort: restrict the session file to the current user.
        unawaited(Process.run('chmod', ['600', file.path]).then((_) {}, onError: (_) {}));
      }
    } catch (_) {
      // Storage failures should not break the currently active session.
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> setBaseUrl(String value) async {
    final next = _normalizeBaseUrl(value);
    if (next == _baseUrl) return;
    _baseUrl = next;
    await _persist();
    _notify();
  }

  Map<String, String> _headers({String? token}) => {
        'content-type': 'application/json',
        'accept': 'application/json',
        if (token != null) 'authorization': 'Bearer $token',
      };

  Uri _uri(String path) => Uri.parse('$_baseUrl$path');

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? token,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    try {
      late http.Response response;
      final uri = _uri(path);
      if (method == 'GET') {
        response = await _http.get(uri, headers: _headers(token: token)).timeout(timeout);
      } else if (method == 'DELETE') {
        response = await _http.delete(uri, headers: _headers(token: token)).timeout(timeout);
      } else {
        response = await _http
            .post(uri, headers: _headers(token: token), body: jsonEncode(body ?? const {}))
            .timeout(timeout);
      }
      Map<String, dynamic> json = const {};
      if (response.body.isNotEmpty) {
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map) json = Map<String, dynamic>.from(decoded);
        } catch (_) {
          throw AccountException(
            response.statusCode >= 500 ? 'Sunucu şu anda yanıt vermiyor.' : 'Sunucudan geçersiz yanıt geldi.',
            statusCode: response.statusCode,
          );
        }
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final message = json['error'] is String ? json['error'] as String : 'İstek başarısız (HTTP ${response.statusCode}).';
        throw AccountException(message, statusCode: response.statusCode);
      }
      return json;
    } on AccountException {
      rethrow;
    } on TimeoutException {
      throw const AccountException('Sunucuya ulaşılamadı (zaman aşımı). Sunucu adresini kontrol et.');
    } catch (_) {
      throw AccountException('Sunucuya bağlanılamadı: $_baseUrl');
    }
  }

  void _applyAuth(Map<String, dynamic> json) {
    final token = json['token'];
    final rawUser = json['user'];
    if (token is! String || token.isEmpty || rawUser is! Map) {
      throw const AccountException('Sunucu oturum bilgisi döndürmedi.');
    }
    _token = token;
    _user = AccountUser.fromJson(Map<String, dynamic>.from(rawUser));
    _error = null;
    _syncError = null;
  }

  Future<void> _runAccountAction(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    _error = null;
    _notify();
    try {
      await action();
    } on AccountException catch (e) {
      _error = e.message;
      rethrow;
    } catch (_) {
      _error = 'İşlem tamamlanamadı.';
      throw const AccountException('İşlem tamamlanamadı.');
    } finally {
      _busy = false;
      _notify();
    }
  }

  Future<void> register(String email, String password) {
    return _runAccountAction(() async {
      final json = await _request('POST', '/api/auth/register', body: {
        'email': email.trim(),
        'password': password,
        'deviceName': deviceLabel,
        'platform': platformName,
      });
      _applyAuth(json);
      await _persist();
      unawaited(syncNow());
    });
  }

  Future<void> login(String email, String password) {
    return _runAccountAction(() async {
      final json = await _request('POST', '/api/auth/login', body: {
        'email': email.trim(),
        'password': password,
        'deviceName': deviceLabel,
        'platform': platformName,
      });
      _applyAuth(json);
      await _persist();
      unawaited(syncNow());
    });
  }

  Future<void> logout() async {
    final token = _token;
    if (token != null) {
      try {
        await _request('POST', '/api/auth/logout', token: token, timeout: const Duration(seconds: 8));
      } catch (_) {
        // Local logout should still work when offline.
      }
    }
    _token = null;
    _user = null;
    _lastSync = null;
    _error = null;
    _syncError = null;
    _syncDebounce?.cancel();
    await _persist();
    _notify();
  }

  void _onLibraryChanged() {
    if (!_autoSync || _token == null || _applyingRemote) return;
    _syncDebounce?.cancel();
    _syncDebounce = Timer(const Duration(milliseconds: 2500), () {
      unawaited(syncNow());
    });
  }

  /// Pushes the local snapshot and merges the merged server snapshot back.
  Future<void> syncNow() async {
    final token = _token;
    if (token == null || _syncing) return;
    _syncing = true;
    _syncError = null;
    _notify();
    try {
      final state = _library.exportSyncState();
      final json = await _request('POST', '/api/sync', token: token, body: {'state': state});
      final rawState = json['state'];
      if (rawState is Map) {
        _applyingRemote = true;
        try {
          _library.applySyncState(Map<String, dynamic>.from(rawState));
        } finally {
          _applyingRemote = false;
        }
      }
      _lastSync = DateTime.now();
      _syncError = null;
      await _persist();
    } on AccountException catch (e) {
      _syncError = e.message;
    } catch (_) {
      _syncError = 'Senkronize edilemedi. Yerel veriler korunuyor.';
    } finally {
      _syncing = false;
      _notify();
    }
  }

  Future<List<AccountDevice>> fetchDevices() async {
    final token = _token;
    if (token == null) return const [];
    final json = await _request('GET', '/api/account/devices', token: token);
    final list = json['devices'];
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((e) => AccountDevice.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> removeDevice(int id) async {
    final token = _token;
    if (token == null) return;
    await _request('DELETE', '/api/account/devices/$id', token: token);
    _notify();
  }

  Future<PairingSession> startPairing() async {
    final json = await _request('POST', '/api/pair/start', body: {
      'deviceName': deviceLabel,
      'platform': platformName,
    });
    final code = json['code'] as String? ?? '';
    final secret = json['secret'] as String? ?? '';
    final expires = (json['expiresAt'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch + 600000;
    if (code.isEmpty || secret.isEmpty) throw const AccountException('Eşleştirme kodu alınamadı.');
    return PairingSession(
      code: code,
      secret: secret,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(expires),
      deepLink: 'opensora://pair?code=$code',
    );
  }

  /// Returns true when the PC has been approved by a logged-in phone.
  Future<bool> pollPairing(String secret) async {
    final json = await _request('POST', '/api/pair/poll', body: {'secret': secret});
    if (json['status'] == 'approved') {
      _applyAuth(json);
      await _persist();
      _notify();
      unawaited(syncNow());
      return true;
    }
    return false;
  }

  /// Called on a logged-in phone to approve the pairing code shown on the PC.
  Future<void> approvePairing(String code) async {
    final token = _token;
    if (token == null) throw const AccountException('Önce telefonunda OpenSora hesabına giriş yap.');
    await _request('POST', '/api/pair/approve', token: token, body: {
      'code': code.trim(),
      'deviceName': deviceLabel,
      'platform': platformName,
    });
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _syncDebounce?.cancel();
    _library.removeListener(_onLibraryChanged);
    if (_ownsHttp) _http.close();
    super.dispose();
  }
}
