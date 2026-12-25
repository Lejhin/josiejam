import 'package:flutter/material.dart';

import 'screens/home_screen.dart';
import 'services/spotify_api_service.dart';
import 'services/spotify_auth_service.dart';
import 'services/token_store.dart';

class JosieJamApp extends StatefulWidget {
  const JosieJamApp({super.key});

  @override
  State<JosieJamApp> createState() => _JosieJamAppState();
}

class _JosieJamAppState extends State<JosieJamApp> {
  late final TokenStore _store;
  late final SpotifyAuthService _auth;
  late final SpotifyApiService _api;

  @override
  void initState() {
    super.initState();
    _store = TokenStore();
    _auth = SpotifyAuthService(store: _store);
    _api = SpotifyApiService(auth: _auth);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF1DB954),
      brightness: Brightness.light,
    );
    return MaterialApp(
      title: 'JosieJam',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: colorScheme,
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFE4E6DF),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFE4E6DF),
          foregroundColor: Color(0xFF1A1A1A),
          elevation: 0,
        ),
      ),
      home: HomeScreen(auth: _auth, api: _api, store: _store),
    );
  }
}
