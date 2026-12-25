import 'package:shared_preferences/shared_preferences.dart';

class TokenStore {
  static const _refreshTokenKey = 'spotify_refresh_token';

  // PKCE transient state (survives redirect on same browser)
  static const _pendingStateKey = 'spotify_pending_state';
  static const _pendingVerifierKey = 'spotify_pending_verifier';
  static const _pendingRedirectUriKey = 'spotify_pending_redirect_uri';

  Future<String?> readRefreshToken() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_refreshTokenKey);
    if (value == null || value.isEmpty) return null;
    return value;
  }

  Future<void> saveRefreshToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_refreshTokenKey, token);
  }

  Future<void> clearTokens() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_refreshTokenKey);
    // Also clear pending auth state
    await prefs.remove(_pendingStateKey);
    await prefs.remove(_pendingVerifierKey);
    await prefs.remove(_pendingRedirectUriKey);
  }

  Future<void> savePendingAuth({
    required String state,
    required String verifier,
    required String redirectUri,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingStateKey, state);
    await prefs.setString(_pendingVerifierKey, verifier);
    await prefs.setString(_pendingRedirectUriKey, redirectUri);
  }

  Future<({String? state, String? verifier, String? redirectUri})>
      readPendingAuth() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      state: prefs.getString(_pendingStateKey),
      verifier: prefs.getString(_pendingVerifierKey),
      redirectUri: prefs.getString(_pendingRedirectUriKey),
    );
  }

  Future<void> clearPendingAuth() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_pendingStateKey);
    await prefs.remove(_pendingVerifierKey);
    await prefs.remove(_pendingRedirectUriKey);
  }

}
