class SpotifyToken {
  final String accessToken;
  final String? refreshToken;
  final DateTime expiresAt;

  const SpotifyToken({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
  });

  bool get isExpired =>
      DateTime.now().isAfter(expiresAt.subtract(const Duration(seconds: 60)));
}

class SpotifyDevice {
  final String id;
  final String name;
  final bool isActive;

  const SpotifyDevice({
    required this.id,
    required this.name,
    required this.isActive,
  });

  factory SpotifyDevice.fromJson(Map<String, dynamic> json) {
    return SpotifyDevice(
      id: (json['id'] ?? '') as String,
      name: (json['name'] ?? 'Wiedergabegerät') as String,
      isActive: (json['is_active'] ?? false) as bool,
    );
  }
}

class SpotifyTrack {
  final String name;
  final String url;
  final List<String> artists;
  final String releaseYear;

  const SpotifyTrack({
    required this.name,
    required this.url,
    required this.artists,
    required this.releaseYear,
  });

  factory SpotifyTrack.fromJson(Map<String, dynamic> json) {
    final album = (json['album'] as Map<String, dynamic>?) ?? const {};
    final releaseDate = (album['release_date'] ?? '') as String;
    final artistsJson = (json['artists'] as List?) ?? const [];
    final externalUrls =
        (json['external_urls'] as Map<String, dynamic>?) ?? const {};
    return SpotifyTrack(
      name: (json['name'] ?? '') as String,
      url: (externalUrls['spotify'] ?? '') as String,
      artists: artistsJson
          .whereType<Map<String, dynamic>>()
          .map((a) => (a['name'] ?? '') as String)
          .where((n) => n.isNotEmpty)
          .toList(),
      releaseYear: releaseDate.length >= 4 ? releaseDate.substring(0, 4) : '',
    );
  }
}

class SpotifyApiException implements Exception {
  final int status;
  final String message;
  final Duration? retryAfter;

  const SpotifyApiException(this.status, this.message, {this.retryAfter});

  @override
  String toString() => message;
}

class SpotifyAuthException implements Exception {
  final String code;
  final String message;
  const SpotifyAuthException(this.code, this.message);
  @override
  String toString() => message;
}
