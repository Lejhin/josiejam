import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../models/spotify_models.dart';
import 'spotify_auth_service.dart';

class SpotifyApiService {
  SpotifyApiService({required this.auth, http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final SpotifyAuthService auth;
  final http.Client _http;

  Future<Map<String, dynamic>?> _requestJson(
    String method,
    String path, {
    Object? body,
    bool retryOn401 = true,
  }) async {
    final token = await auth.getValidAccessToken();
    if (token == null) {
      throw const SpotifyApiException(401, 'Bitte zuerst Spotify verbinden.');
    }

    final uri = Uri.parse('${AppConfig.spotifyApiBase}/$path');
    final headers = {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    };

    http.Response response;
    switch (method) {
      case 'GET':
        response = await _http.get(uri, headers: headers);
        break;
      case 'PUT':
        response = await _http.put(
          uri,
          headers: headers,
          body: body == null ? null : jsonEncode(body),
        );
        break;
      default:
        throw SpotifyApiException(500, 'Unbekannte Methode: $method');
    }

    if (response.statusCode == 401 && retryOn401) {
      final refreshed = await auth.forceRefreshAccessToken();
      if (refreshed != null) {
        return _requestJson(method, path, body: body, retryOn401: false);
      }
      throw const SpotifyApiException(
        401,
        'Spotify-Sitzung abgelaufen. Bitte neu verbinden.',
      );
    }

    if (response.statusCode == 429) {
      final retryAfterSeconds =
          int.tryParse(response.headers['retry-after'] ?? '') ?? 0;
      final wait = retryAfterSeconds > 0
          ? ' Bitte in $retryAfterSeconds Sekunden erneut versuchen.'
          : ' Bitte kurz warten und erneut versuchen.';
      throw SpotifyApiException(
        429,
        'Spotify-Anfragelimit erreicht.$wait',
        retryAfter:
            retryAfterSeconds > 0 ? Duration(seconds: retryAfterSeconds) : null,
      );
    }

    if (response.statusCode == 403) {
      throw const SpotifyApiException(
        403,
        'Zugriff verweigert (403). Prüfe, ob dein Spotify-Konto im Developer Dashboard freigeschaltet ist (Development Mode: Nutzer hinzufügen) und ob die nötigen Berechtigungen erteilt wurden.',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final msg = _messageForError(response);
      throw SpotifyApiException(response.statusCode, msg);
    }

    // Bei PUT (play/pause) interessiert nur der Statuscode
    if (method == 'GET' && response.body.isNotEmpty) {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) return decoded;
      return {'value': decoded};
    }
    return null;
  }

  String _messageForError(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final err = decoded['error'];
        if (err is Map<String, dynamic>) {
          final m = err['message'];
          if (m is String && m.isNotEmpty) return 'Spotify: $m';
        }
      }
    } catch (_) {}
    return 'Spotify-Anfrage fehlgeschlagen (${response.statusCode}).';
  }

  Future<void> playTrackOrEpisode(String kind, String id) async {
    try {
      await _requestJson('PUT', 'me/player/play', body: {
        'uris': ['spotify:$kind:$id'],
      });
    } on SpotifyApiException catch (e) {
      if (e.status == 404) {
        throw const SpotifyApiException(
          404,
          'Kein aktives Spotify-Wiedergabegerät gefunden. Öffne Spotify auf einem Gerät und versuche es erneut.',
        );
      }
      if (e.status == 403) {
        // Keep specific 403 message but also hint about Premium (common case for play)
        throw const SpotifyApiException(
          403,
          'Wiedergabe nicht möglich (403). Häufige Ursachen: kein Spotify Premium oder dein Konto ist im Developer Dashboard nicht freigeschaltet.',
        );
      }
      rethrow;
    }
  }

  Future<String> togglePlayback() async {
    final state = await _requestJson('GET', 'me/player');
    if (state == null) {
      throw const SpotifyApiException(404, 'Kein aktives Wiedergabegerät gefunden.');
    }
    final isPlaying = state['is_playing'] == true;
    final action = isPlaying ? 'pause' : 'play';
    try {
      await _requestJson('PUT', 'me/player/$action');
    } on SpotifyApiException catch (e) {
      if (e.status == 404) {
        throw const SpotifyApiException(404, 'Kein aktives Wiedergabegerät gefunden.');
      }
      rethrow;
    }
    return isPlaying ? 'Wiedergabe gestoppt.' : 'Wiedergabe fortgesetzt.';
  }

  Future<void> pause() async {
    try {
      await _requestJson('PUT', 'me/player/pause');
    } on SpotifyApiException catch (e) {
      if (e.status == 404) return; // ok, nothing playing
      rethrow;
    }
  }

  Future<SpotifyDevice?> getActiveDevice() async {
    final data = await _requestJson('GET', 'me/player/devices');
    final devicesJson = (data?['devices'] as List?) ?? const [];
    final devices = devicesJson
        .whereType<Map<String, dynamic>>()
        .map(SpotifyDevice.fromJson)
        .toList();
    final active = devices.where((d) => d.isActive).toList();
    if (active.isNotEmpty) return active.first;
    if (devices.isNotEmpty) {
      throw const SpotifyApiException(
        409,
        'Spotify ist verbunden, aber kein Gerät aktiv. Öffne Spotify auf einem Gerät.',
      );
    }
    throw const SpotifyApiException(
      404,
      'Kein Spotify-Gerät gefunden. Öffne Spotify auf einem Gerät.',
    );
  }

  Future<List<SpotifyTrack>> fetchPlaylistTracks(String playlistId) async {
    final tracks = <SpotifyTrack>[];
    String? nextPath = 'playlists/$playlistId/items?limit=100';
    while (nextPath != null) {
      final page = await _requestJson('GET', nextPath);
      final items = (page?['items'] as List?) ?? const [];
      for (final entry in items.whereType<Map<String, dynamic>>()) {
        final item = (entry['item'] ?? entry['track']);
        if (item is Map<String, dynamic> && item['type'] == 'track') {
          tracks.add(SpotifyTrack.fromJson(item));
        }
      }
      final next = page?['next'];
      if (next is String && next.isNotEmpty) {
        final parsed = Uri.parse(next);
        if (parsed.host != 'api.spotify.com') {
          throw const SpotifyApiException(
            500,
            'Unerwartete Spotify-Pagination-URL.',
          );
        }
        // parsed.path starts with /v1/
        var path = parsed.path;
        const prefix = '/v1/';
        if (path.startsWith(prefix)) path = path.substring(prefix.length);
        nextPath = parsed.hasQuery ? '$path?${parsed.query}' : path;
      } else {
        nextPath = null;
      }
    }
    return tracks;
  }
}
