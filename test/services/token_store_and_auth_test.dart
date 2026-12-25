import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:josiejam_app/services/spotify_auth_service.dart';
import 'package:josiejam_app/services/token_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('TokenStore', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('save/read/clear refresh token', () async {
      final store = TokenStore();
      expect(await store.readRefreshToken(), isNull);
      await store.saveRefreshToken('rt1');
      expect(await store.readRefreshToken(), 'rt1');
      await store.clearTokens();
      expect(await store.readRefreshToken(), isNull);
    });

    test('saves and clears pending auth state', () async {
      final store = TokenStore();
      await store.savePendingAuth(
          state: 's1', verifier: 'v1', redirectUri: 'http://127.0.0.1:8080/');
      final pending = await store.readPendingAuth();
      expect(pending.state, 's1');
      expect(pending.verifier, 'v1');
      expect(pending.redirectUri, 'http://127.0.0.1:8080/');
      await store.clearPendingAuth();
      final cleared = await store.readPendingAuth();
      expect(cleared.state, isNull);
    });

    test('clearTokens also clears pending auth', () async {
      final store = TokenStore();
      await store.savePendingAuth(state: 's', verifier: 'v', redirectUri: 'r');
      await store.saveRefreshToken('rt');
      await store.clearTokens();
      final pending = await store.readPendingAuth();
      expect(pending.state, isNull);
      expect(await store.readRefreshToken(), isNull);
    });
  });

  group('SpotifyAuthService token refresh', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'spotify_refresh_token': 'old-refresh',
        'spotify_client_id': 'cid123',
        'spotify_redirect_uri': 'http://127.0.0.1:8080/',
      });
    });

    test('refreshes access token and stores new refresh token', () async {
      final store = TokenStore();
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        expect(request.url.toString(), 'https://accounts.spotify.com/api/token');
        final body = request.bodyFields;
        expect(body['grant_type'], 'refresh_token');
        expect(body['refresh_token'], 'old-refresh');
        expect(body['client_id'], 'cid123');
        return http.Response(
          jsonEncode({
            'access_token': 'new-access',
            'refresh_token': 'new-refresh',
            'expires_in': 3600,
            'token_type': 'Bearer',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final auth = SpotifyAuthService(store: store, httpClient: client);
      await auth.loadFromStorage();
      final token = await auth.getValidAccessToken();
      expect(token, 'new-access');
      expect(await store.readRefreshToken(), 'new-refresh');
      expect(calls, 1);

      // Second call should use cached access token (no extra HTTP call).
      final token2 = await auth.getValidAccessToken();
      expect(token2, 'new-access');
      expect(calls, 1);
    });

    test('invalid_grant clears tokens and throws', () async {
      final store = TokenStore();
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({'error': 'invalid_grant', 'error_description': 'revoked'}),
          400,
          headers: {'content-type': 'application/json'},
        );
      });

      final auth = SpotifyAuthService(store: store, httpClient: client);
      await auth.loadFromStorage();
      await expectLater(
        () => auth.getValidAccessToken(),
        throwsA(predicate((e) => e.toString().contains('abgelaufen') || e.toString().contains('neu verbinden'))),
      );
      expect(await store.readRefreshToken(), isNull);
      expect(auth.hasRefreshToken, isFalse);
    });

    test('forceRefreshAccessToken refreshes even when token still valid', () async {
      final store = TokenStore();
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        return http.Response(
          jsonEncode({
            'access_token': 'access-$calls',
            'expires_in': 3600,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final auth = SpotifyAuthService(store: store, httpClient: client);
      await auth.loadFromStorage();
      final t1 = await auth.getValidAccessToken();
      expect(t1, 'access-1');
      final t2 = await auth.forceRefreshAccessToken();
      expect(t2, 'access-2');
      expect(calls, 2);
    });
  });
}
