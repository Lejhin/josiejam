class AppConfig {
  /// Injected at build time as a secret (e.g. --dart-define=SPOTIFY_CLIENT_ID=...
  /// from GitHub Actions secrets). Not configurable by the user in the app.
  static const String clientId = String.fromEnvironment(
    'SPOTIFY_CLIENT_ID',
    defaultValue: '',
  );

  /// Injected at build time (--dart-define=SPOTIFY_REDIRECT_URI=...).
  /// Must match the URI registered in the Spotify Dashboard.
  /// For local dev: http://127.0.0.1:8080/
  static const String redirectUri = String.fromEnvironment(
    'SPOTIFY_REDIRECT_URI',
    defaultValue: 'http://127.0.0.1:8080/',
  );

  static const String scopes =
      'user-modify-playback-state user-read-playback-state playlist-read-private playlist-read-collaborative';

  static const String spotifyAuthUrl =
      'https://accounts.spotify.com/authorize';
  static const String spotifyTokenUrl =
      'https://accounts.spotify.com/api/token';
  static const String spotifyApiBase = 'https://api.spotify.com/v1';

  static const spotifyTrackEpisodePattern =
      r'^https?://open\.spotify\.com/(track|episode)/([A-Za-z0-9]+)(?:\?[^\s]*)?$';
}
