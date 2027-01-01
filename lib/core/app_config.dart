/// Compile-time configuration for optional online features.
///
/// Override with `--dart-define=...` at build time. No client secrets are
/// required for Spotify PKCE; Google's installed-app client may need its
/// client secret, supplied as `GOOGLE_CLIENT_SECRET`.
class AppConfig {
  AppConfig._();

  static const String appVersion = '0.1.2';

  /// Google Cloud OAuth client id (Desktop app type). Used for Google Drive
  /// sync and YouTube Music export.
  static const String googleClientId = String.fromEnvironment('GOOGLE_CLIENT_ID');

  /// Optional client secret for Google's installed-app token exchange.
  static const String googleClientSecret = String.fromEnvironment('GOOGLE_CLIENT_SECRET');

  /// Loopback redirect port for Google OAuth. Google's Desktop app clients
  /// accept loopback IP redirects with any port, so this does not need to be
  /// registered separately in the Cloud Console.
  static const int googleRedirectPort = int.fromEnvironment('GOOGLE_REDIRECT_PORT', defaultValue: 43822);

  /// Spotify Developer Dashboard application client id (PKCE, no secret).
  static const String spotifyClientId = String.fromEnvironment('SPOTIFY_CLIENT_ID');

  /// Loopback port for Spotify OAuth. Register this exact redirect URI:
  /// `http://127.0.0.1:<port>/callback`.
  static const int spotifyRedirectPort = int.fromEnvironment('SPOTIFY_REDIRECT_PORT', defaultValue: 43821);
}
