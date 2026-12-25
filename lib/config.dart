class AppConfig {
  /// Öffentliche Spotify-OAuth-Client-ID (kein Secret; PKCE nutzt kein
  /// Client Secret). Kann beim Build mit `--dart-define=SPOTIFY_CLIENT_ID=...`
  /// überschrieben werden, damit lokale Builds ohne zusätzliche Flags
  /// direkt „Mit Spotify verbinden“ nutzen können.
  static const String clientId = String.fromEnvironment(
    'SPOTIFY_CLIENT_ID',
    defaultValue: '5b326138b0d64461a7c3965de07ef2cd',
  );

  /// Injected at build time (--dart-define=SPOTIFY_REDIRECT_URI=...).
  /// Must match the URI registered in the Spotify Dashboard.
  /// For local dev: http://127.0.0.1:8080/ (bei localhost/127.0.0.1 wird
  /// der Port automatisch aus der aktuellen Adresse übernommen).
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
