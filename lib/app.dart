import 'package:flutter/material.dart';

import 'screens/home_screen.dart';
import 'services/spotify_api_service.dart';
import 'services/spotify_auth_service.dart';
import 'services/token_store.dart';
import 'theme/josiejam_theme.dart';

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
    return MaterialApp(
      title: 'JosieJam',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: JColors.forest,
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        fontFamily: 'DMSans',
        scaffoldBackgroundColor: JColors.bg,
        textTheme: const TextTheme(
          bodyMedium: JTextStyles.body,
          titleLarge: JTextStyles.title,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: JColors.bg,
          foregroundColor: JColors.text,
          elevation: 0,
          titleTextStyle: JTextStyles.heading,
        ),
      ),
      home: HomeScreen(auth: _auth, api: _api),
    );
  }
}
