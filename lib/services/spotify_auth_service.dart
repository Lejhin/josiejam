import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config.dart';
import '../models/spotify_models.dart';
import 'pkce.dart';
import 'token_store.dart';

class SpotifyAuthService {
  SpotifyAuthService({
    required this.store,
    http.Client? httpClient,
    String? clientId,
  })  : _http = httpClient ?? http.Client(),
        _clientId = clientId ?? AppConfig.clientId;

  final TokenStore store;
  final http.Client _http;
  final String _clientId;

  String? _accessToken;
  DateTime? _expiresAt;
  String? _refreshToken;
  Future<String?>? _refreshInFlight;

  bool get hasRefreshToken => _refreshToken != null && _refreshToken!.isNotEmpty;
  bool get hasUsableAccessToken =>
      _accessToken != null &&
      _expiresAt != null &&
      DateTime.now().isBefore(_expiresAt!.subtract(const Duration(seconds: 60)));

  Future<void> loadFromStorage() async {
    _refreshToken = await store.readRefreshToken();
  }

  Future<Uri> buildAuthorizeUrl() async {
    if (_clientId.isEmpty) {
      throw const SpotifyAuthException(
        'missing_client_id',
        'Spotify Client ID fehlt in der Build-Konfiguration.',
      );
    }
    final redirectUri = _resolveRedirectUri();
    final pkce = Pkce.create();
    final state = Pkce.generateState();
    await store.savePendingAuth(
      state: state,
      verifier: pkce.verifier,
      redirectUri: redirectUri,
    );
    return Uri.parse(AppConfig.spotifyAuthUrl).replace(queryParameters: {
      'client_id': _clientId,
      'response_type': 'code',
      'redirect_uri': redirectUri,
      'scope': AppConfig.scopes,
      'state': state,
      'code_challenge_method': 'S256',
      'code_challenge': pkce.challenge,
      'show_dialog': 'true',
    });
  }

  /// Bei lokaler Entwicklung auf localhost/127.0.0.1 den tatsächlichen Port
  /// verwenden, damit `flutter run -d web-server --web-port ...` ohne
  /// `--dart-define` funktioniert. Auf deployten Seiten gilt der Built-Wert.
  String _resolveRedirectUri() {
    const configured = AppConfig.redirectUri;
    if (kIsWeb && configured == 'http://127.0.0.1:8080/') {
      final current = Uri.base;
      if (current.host == '127.0.0.1' || current.host == 'localhost') {
        return '${current.origin}/';
      }
    }
    return configured;
  }

  /// Handles redirect callback params. Returns true if login completed.
  Future<void> handleCallback(Uri uri) async {
    final params = uri.queryParameters;
    final error = params['error'];
    if (error != null && error.isNotEmpty) {
      await store.clearPendingAuth();
      if (error == 'access_denied') {
        throw const SpotifyAuthException(
          'access_denied',
          'Spotify-Verbindung wurde abgebrochen.',
        );
      }
      throw SpotifyAuthException('oauth_error', 'Spotify-Fehler: $error');
    }

    final code = params['code'];
    final returnedState = params['state'];
    if (code == null || code.isEmpty) {
      // Not a callback.
      return;
    }

    final pending = await store.readPendingAuth();
    if (pending.state == null ||
        pending.verifier == null ||
        pending.redirectUri == null) {
      throw const SpotifyAuthException(
        'missing_pending',
        'Anmeldung konnte nicht abgeschlossen werden (Sitzungsdaten fehlen). Bitte erneut verbinden.',
      );
    }
    if (returnedState == null || returnedState != pending.state) {
      await store.clearPendingAuth();
      throw const SpotifyAuthException(
        'invalid_state',
        'Spotify-Verbindung fehlgeschlagen (ungültiger State). Bitte erneut versuchen.',
      );
    }

    if (_clientId.isEmpty) {
      await store.clearPendingAuth();
      throw const SpotifyAuthException(
        'missing_client_id',
        'Spotify Client ID fehlt in der Build-Konfiguration.',
      );
    }

    final response = await _http.post(
      Uri.parse(AppConfig.spotifyTokenUrl),
      headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'client_id': _clientId,
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': pending.redirectUri!,
        'code_verifier': pending.verifier!,
      },
    );

    await store.clearPendingAuth();
    await _handleTokenResponse(response, expectRefreshToken: true);
  }

  Future<void> _handleTokenResponse(
    http.Response response, {
    required bool expectRefreshToken,
  }) async {
    if (response.statusCode != 200) {
      final body = _safeJson(response.body);
      final err = (body['error'] ?? '') as String;
      final desc = (body['error_description'] ?? '') as String;
      if (err == 'invalid_grant') {
        await logout();
        throw const SpotifyAuthException(
          'invalid_grant',
          'Spotify-Sitzung abgelaufen oder widerrufen. Bitte neu verbinden.',
        );
      }
      throw SpotifyAuthException(
        err.isNotEmpty ? err : 'token_error',
        desc.isNotEmpty
            ? 'Spotify-Tokenfehler: $desc'
            : 'Spotify-Tokenfehler (${response.statusCode}).',
      );
    }
    final body = _safeJson(response.body);
    final access = body['access_token'] as String?;
    if (access == null || access.isEmpty) {
      throw const SpotifyAuthException(
        'token_error',
        'Spotify-Antwort ohne Access Token.',
      );
    }
    final expiresIn = (body['expires_in'] as num?)?.toInt() ?? 3600;
    final newRefresh = body['refresh_token'] as String?;

    _accessToken = access;
    _expiresAt = DateTime.now().add(Duration(seconds: expiresIn));
    if (newRefresh != null && newRefresh.isNotEmpty) {
      _refreshToken = newRefresh;
      await store.saveRefreshToken(newRefresh);
    } else if (expectRefreshToken && (_refreshToken == null || _refreshToken!.isEmpty)) {
      throw const SpotifyAuthException(
        'missing_refresh_token',
        'Kein Refresh Token erhalten. Bitte erneut verbinden.',
      );
    }
  }

  Future<String?> getValidAccessToken() async {
    if (hasUsableAccessToken) return _accessToken;
    return _refreshAccessToken();
  }

  Future<String?> forceRefreshAccessToken() async {
    _accessToken = null;
    _expiresAt = null;
    return _refreshAccessToken();
  }

  Future<String?> _refreshAccessToken() async {
    // Deduplicate concurrent refreshes.
    if (_refreshInFlight != null) return _refreshInFlight;
    _refreshInFlight = _doRefresh();
    try {
      return await _refreshInFlight;
    } finally {
      _refreshInFlight = null;
    }
  }

  Future<String?> _doRefresh() async {
    _refreshToken ??= await store.readRefreshToken();
    final refresh = _refreshToken;
    if (refresh == null || refresh.isEmpty) return null;

    if (_clientId.isEmpty) return null;

    final response = await _http.post(
      Uri.parse(AppConfig.spotifyTokenUrl),
      headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'client_id': _clientId,
        'grant_type': 'refresh_token',
        'refresh_token': refresh,
      },
    );

    await _handleTokenResponse(response, expectRefreshToken: false);
    return _accessToken;
  }

  Future<void> logout() async {
    _accessToken = null;
    _expiresAt = null;
    _refreshToken = null;
    await store.clearTokens();
  }

  Map<String, dynamic> _safeJson(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
      return const {};
    } catch (_) {
      return const {};
    }
  }
}
