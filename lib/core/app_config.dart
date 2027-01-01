/// Compile-time configuration for optional online features.
///
/// Override with `--dart-define=...` at build time. No secrets are embedded:
/// OAuth flows use PKCE and loopback redirects only.
class AppConfig {
  AppConfig._();

  /// Self-hosted OpenSora sync server (see `server/README.md`).
  static const String apiBaseUrl = String.fromEnvironment(
    'OPENSORA_API_URL',
    defaultValue: 'http://127.0.0.1:8787',
  );

  /// Spotify Developer Dashboard application client id (PKCE, no secret).
  static const String spotifyClientId = String.fromEnvironment('SPOTIFY_CLIENT_ID');

  /// Loopback port for Spotify OAuth. Register this exact redirect URI:
  /// `http://127.0.0.1:<port>/callback`.
  static const int spotifyRedirectPort = int.fromEnvironment('SPOTIFY_REDIRECT_PORT', defaultValue: 43821);

  /// Google Cloud OAuth client id (Desktop app / installed application type).
  static const String googleClientId = String.fromEnvironment('GOOGLE_CLIENT_ID');

  /// Optional client secret for Google's installed-app token exchange. This is
  /// not a confidential secret for native apps, but Google may require it.
  static const String googleClientSecret = String.fromEnvironment('GOOGLE_CLIENT_SECRET');

  /// Loopback port for YouTube OAuth. Add this redirect URI to the Google OAuth
  /// client: `http://127.0.0.1:<port>/callback`.
  static const int googleRedirectPort = int.fromEnvironment('GOOGLE_REDIRECT_PORT', defaultValue: 43822);
}
