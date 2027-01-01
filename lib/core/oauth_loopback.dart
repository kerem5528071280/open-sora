import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:url_launcher/url_launcher.dart';

class OAuthException implements Exception {
  const OAuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Generates a high-entropy PKCE code verifier (RFC 7636).
String generatePkceVerifier([Random? random]) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
  final rng = random ?? Random.secure();
  return List.generate(64, (_) => alphabet[rng.nextInt(alphabet.length)]).join();
}

/// S256 PKCE challenge for [verifier].
String pkceChallenge(String verifier) {
  final digest = sha256.convert(utf8.encode(verifier)).bytes;
  return base64Url.encode(digest).replaceAll('=', '');
}

/// Generates an unpredictable OAuth state string.
String generateOAuthState([Random? random]) {
  final rng = random ?? Random.secure();
  final bytes = List.generate(16, (_) => rng.nextInt(256));
  return base64Url.encode(bytes).replaceAll('=', '');
}

/// Runs the loopback redirect part of a native OAuth flow (RFC 8252).
///
/// Opens [authUri] in the system browser and waits for the provider to redirect
/// to `http://127.0.0.1:<port><callbackPath>`. Returns the authorization code.
/// Works on Android, Linux and Windows without an embedded WebView.
Future<String> runOAuthLoopback({
  required Uri authUri,
  required int port,
  String callbackPath = '/callback',
  required String expectedState,
  Future<bool> Function(Uri uri)? launcher,
  Duration timeout = const Duration(minutes: 5),
  String successMessage = 'Giriş tamamlandı. Bu sekmeyi kapatıp OpenSora\'ya dönebilirsin.',
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  final completer = Completer<String>();
  late StreamSubscription<HttpRequest> sub;

  Future<void> respond(HttpRequest request, int status, String title, String message) async {
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.html
      ..write('''<!doctype html>
<html lang="tr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>OpenSora</title>
<style>
body{font-family:system-ui,-apple-system,sans-serif;background:#0d0c13;color:#edebf5;display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0}
main{max-width:440px;padding:32px;text-align:center}
h1{font-size:22px;margin:0 0 10px}p{color:#b9b4c8;line-height:1.5;margin:0}
</style></head><body><main><h1>$title</h1><p>$message</p></main></body></html>''');
    await request.response.close();
  }

  sub = server.listen((request) async {
    if (request.uri.path != callbackPath) {
      request.response.statusCode = 404;
      await request.response.close();
      return;
    }
    final query = request.uri.queryParameters;
    final error = query['error'];
    if (error != null && error.isNotEmpty) {
      await respond(request, 400, 'Giriş iptal edildi', 'Hata: $error. Bu sekmeyi kapatabilirsin.');
      if (!completer.isCompleted) {
        final description = query['error_description'];
        completer.completeError(OAuthException(description == null || description.isEmpty ? 'Giriş iptal edildi ($error).' : description));
      }
      return;
    }
    final state = query['state'];
    final code = query['code'];
    if (state != expectedState) {
      await respond(request, 400, 'Geçersiz istek', 'Güvenlik doğrulaması başarısız. Lütfen tekrar dene.');
      if (!completer.isCompleted) completer.completeError(const OAuthException('OAuth state doğrulaması başarısız.'));
      return;
    }
    if (code == null || code.isEmpty) {
      await respond(request, 400, 'Kod alınamadı', 'Sağlayıcı yetkilendirme kodu döndürmedi.');
      if (!completer.isCompleted) completer.completeError(const OAuthException('Yetkilendirme kodu alınamadı.'));
      return;
    }
    await respond(request, 200, 'OpenSora bağlandı', successMessage);
    if (!completer.isCompleted) completer.complete(code);
  });

  try {
    final launch = launcher ?? (uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
    final opened = await launch(authUri);
    if (!opened) {
      throw const OAuthException('Tarayıcı açılamadı. Sistem tarayıcını kontrol et.');
    }
    return await completer.future.timeout(
      timeout,
      onTimeout: () => throw const OAuthException('Giriş zaman aşımına uğradı. Tarayıcıda girişi tamamlayıp tekrar dene.'),
    );
  } finally {
    await sub.cancel();
    await server.close(force: true);
  }
}
