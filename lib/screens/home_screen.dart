import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:web/web.dart' as web;

import '../config.dart';
import '../models/spotify_models.dart';
import '../services/spotify_api_service.dart';
import '../services/spotify_auth_service.dart';
import '../services/token_store.dart';
import 'create_stack_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.auth,
    required this.api,
    required this.store,
  });

  final SpotifyAuthService auth;
  final SpotifyApiService api;
  final TokenStore store;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  bool _loading = true;
  bool _connected = false;
  String? _status;
  String? _error;

  // Player state
  bool _showPlayer = false;
  bool _playing = false;
  String? _currentLink;

  // Scanner state
  bool _scanning = false;
  bool _handlingScan = false;
  String? _lastScanned;
  DateTime? _lastScanAt;
  MobileScannerController? _scannerController;

  late final AnimationController _vinylController;

  @override
  void initState() {
    super.initState();
    _vinylController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );
    _init();
  }

  @override
  void dispose() {
    _vinylController.dispose();
    _scannerController?.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await widget.auth.loadFromStorage();
      await _handleIncomingCallback();
      // Try to make sure we have a usable token if we have refresh token.
      final connected = widget.auth.hasRefreshToken;
      if (connected) {
        await widget.auth.getValidAccessToken();
      }
      setState(() {
        _connected = widget.auth.hasRefreshToken;
      });
    } on SpotifyAuthException catch (e) {
      setState(() {
        _error = e.message;
        _connected = widget.auth.hasRefreshToken;
      });
    } catch (e) {
      setState(() {
        _error = 'Initialisierung fehlgeschlagen: $e';
        _connected = widget.auth.hasRefreshToken;
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _handleIncomingCallback() async {
    final uri = Uri.base;
    final params = uri.queryParameters;
    if (!params.containsKey('code') && !params.containsKey('error')) {
      return;
    }
    // Only handle if it looks like our callback.
    if (params.containsKey('state') || params.containsKey('code') || params.containsKey('error')) {
      await widget.auth.handleCallback(uri);
      // Clean URL (remove query params) so refresh doesn't re-handle.
      _cleanUrl();
      _showSnack('Spotify wurde verbunden.', error: false);
    }
  }

  void _cleanUrl() {
    if (!kIsWeb) return;
    final uri = Uri.base;
    final clean = uri.replace(queryParameters: const {});
    web.window.history.replaceState(null, '', clean.toString());
  }

  void _showSnack(String message, {bool error = false}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red.shade700 : Colors.green.shade700,
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: error ? 6 : 3),
      ),
    );
  }

  Future<void> _connect() async {
    setState(() => _error = null);
    try {
      final url = await widget.auth.buildAuthorizeUrl();
      // Navigate current tab to Spotify.
      web.window.location.href = url.toString();
    } on SpotifyAuthException catch (e) {
      _showSnack(e.message, error: true);
      if (e.code == 'missing_client_id') {
        _openSettings();
      }
    } catch (e) {
      _showSnack('Verbindung konnte nicht gestartet werden: $e', error: true);
    }
  }

  Future<void> _logout() async {
    await widget.auth.logout();
    setState(() {
      _connected = false;
      _showPlayer = false;
      _playing = false;
      _currentLink = null;
      _status = null;
    });
    _showSnack('Abgemeldet. Gespeicherte Tokens wurden gelöscht.');
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          auth: widget.auth,
          store: widget.store,
          connected: _connected,
          onChanged: () async {
            await widget.auth.loadFromStorage();
            setState(() => _connected = widget.auth.hasRefreshToken);
          },
          onLogout: _logout,
          onConnect: _connect,
        ),
      ),
    );
  }

  void _openCreateStack() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CreateStackScreen(api: widget.api, connected: _connected),
      ),
    );
  }

  Future<void> _startScan() async {
    if (!_connected) {
      _showSnack('Bitte zuerst Spotify verbinden.', error: true);
      return;
    }
    setState(() {
      _handlingScan = false;
      _lastScanned = null;
      _lastScanAt = null;
    });
    _scannerController = MobileScannerController(
      facing: CameraFacing.back,
      detectionSpeed: DetectionSpeed.noDuplicates,
      formats: const [BarcodeFormat.qrCode],
    );
    setState(() => _scanning = true);
  }

  Future<void> _stopScan({bool resumePlayback = false}) async {
    final controller = _scannerController;
    _scannerController = null;
    setState(() {
      _scanning = false;
      _handlingScan = false;
    });
    await controller?.stop();
    await controller?.dispose();
    if (resumePlayback && _showPlayer && !_playing && _currentLink != null) {
      await _togglePlayPause();
    }
  }

  bool _isDuplicate(String value) {
    final now = DateTime.now();
    if (_lastScanned == value &&
        _lastScanAt != null &&
        now.difference(_lastScanAt!) < const Duration(seconds: 3)) {
      return true;
    }
    _lastScanned = value;
    _lastScanAt = now;
    return false;
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handlingScan) return;
    final raw = capture.barcodes
        .map((b) => b.rawValue)
        .whereType<String>()
        .firstWhere((v) => v.isNotEmpty, orElse: () => '');
    if (raw.isEmpty) return;
    if (_isDuplicate(raw)) return;
    setState(() => _handlingScan = true);
    await _handleScannedLink(raw);
  }

  Future<void> _handleScannedLink(String link) async {
    final match = RegExp(AppConfig.spotifyTrackEpisodePattern).firstMatch(link.trim());
    if (match == null) {
      setState(() => _handlingScan = false);
      _showSnack('Das ist kein gültiger Spotify-Musiklink.', error: true);
      return;
    }
    final kind = match.group(1)!;
    final id = match.group(2)!;

    // Close scanner
    final controller = _scannerController;
    _scannerController = null;
    setState(() {
      _scanning = false;
    });
    await controller?.stop();
    await controller?.dispose();

    setState(() {
      _status = 'Starte Wiedergabe…';
      _showPlayer = true;
      _playing = false;
    });
    try {
      await widget.api.playTrackOrEpisode(kind, id);
      setState(() {
        _currentLink = link.trim();
        _playing = true;
        _status = 'Wiedergabe gestartet.';
        _handlingScan = false;
      });
      _vinylController.repeat();
      _showSnack('Wiedergabe gestartet.');
    } on SpotifyApiException catch (e) {
      setState(() {
        _playing = false;
        _status = e.message;
        _handlingScan = false;
      });
      _vinylController.stop();
      _showSnack(e.message, error: true);
      if (e.status == 401) {
        setState(() => _connected = widget.auth.hasRefreshToken);
      }
    } catch (e) {
      setState(() {
        _playing = false;
        _handlingScan = false;
        _status = 'Wiedergabe fehlgeschlagen.';
      });
      _vinylController.stop();
      _showSnack('Wiedergabe fehlgeschlagen: $e', error: true);
    }
  }

  Future<void> _togglePlayPause() async {
    try {
      final msg = await widget.api.togglePlayback();
      final nowPlaying = msg.contains('fortgesetzt');
      setState(() {
        _playing = nowPlaying;
        _status = msg;
      });
      if (nowPlaying) {
        _vinylController.repeat();
      } else {
        _vinylController.stop();
      }
    } on SpotifyApiException catch (e) {
      _showSnack(e.message, error: true);
      if (e.status == 401) setState(() => _connected = false);
    }
  }

  Future<void> _stopPlayback() async {
    try {
      await widget.api.pause();
    } catch (_) {}
    setState(() {
      _playing = false;
      _showPlayer = false;
      _status = 'Player beendet.';
    });
    _vinylController.stop();
  }

  Future<void> _scanNext() async {
    // Pause current playback, then scan.
    if (_playing) {
      try {
        await widget.api.pause();
      } catch (_) {}
      setState(() => _playing = false);
      _vinylController.stop();
    }
    await _startScan();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('JosieJam', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(width: 8),
            Image.asset('assets/images/brand-mark.png', height: 28),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Create Stack',
            onPressed: _openCreateStack,
            icon: const Icon(Icons.library_music_outlined),
          ),
          IconButton(
            tooltip: 'Einstellungen',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: _scanning ? _buildScanner() : _buildMain(),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildMain() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null)
          Card(
            color: Colors.red.shade50,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_error!, style: TextStyle(color: Colors.red.shade800)),
            ),
          ),
        if (!_connected) _buildConnectCard(),
        if (_connected && !_showPlayer) _buildReadyCard(),
        if (_showPlayer) _buildPlayerCard(),
        const Spacer(),
        if (_status != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _status!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.black54),
            ),
          ),
      ],
    );
  }

  Widget _buildConnectCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Mit Spotify verbinden',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'Verbinde dein Spotify-Konto, damit JosieJam die Wiedergabe starten und steuern kann. '
              'Die Anmeldung läuft sicher per PKCE (ohne Client Secret) direkt bei Spotify.',
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _connect,
              icon: const Icon(Icons.link),
              label: const Text('Mit Spotify verbinden'),
            ),
            const SizedBox(height: 8),
            const Text(
              'Hinweis: Spotify Premium ist für die Wiedergabe per API erforderlich. '
              'Im Development Mode muss dein Konto im Spotify Dashboard freigeschaltet sein.',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReadyCard() {
    return Expanded(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Image.asset('assets/images/turntable-full.png', height: 260, fit: BoxFit.contain),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _startScan,
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Scannen & abspielen'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
              textStyle: const TextStyle(fontSize: 18),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Scanne einen Spotify-QR-Code (Track oder Episode).',
            style: TextStyle(color: Colors.black54),
          ),
        ],
      ),
    );
  }

  Widget _buildPlayerCard() {
    return Expanded(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              Image.asset('assets/images/turntable-full.png', height: 260, fit: BoxFit.contain),
              RotationTransition(
                turns: _vinylController,
                child: Image.asset('assets/images/record.png', height: 170, fit: BoxFit.contain),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FilledButton.tonalIcon(
                onPressed: _togglePlayPause,
                icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                label: Text(_playing ? 'Pause' : 'Weiter'),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _scanNext,
                icon: const Icon(Icons.skip_next),
                label: const Text('Nächstes'),
              ),
              const SizedBox(width: 12),
              IconButton(
                tooltip: 'Stoppen',
                onPressed: _stopPlayback,
                icon: const Icon(Icons.stop_circle_outlined),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _playing ? 'Läuft…' : 'Pausiert',
            style: const TextStyle(color: Colors.black54),
          ),
        ],
      ),
    );
  }

  Widget _buildScanner() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'QR-Code scannen',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
            ),
            TextButton(
              onPressed: () => _stopScan(resumePlayback: _showPlayer),
              child: const Text('Abbrechen'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text('Richte die Kamera auf einen Spotify-QR-Code.'),
        const SizedBox(height: 12),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(
              fit: StackFit.expand,
              children: [
                MobileScanner(
                  controller: _scannerController,
                  onDetect: _onDetect,
                  errorBuilder: (context, error) {
                    return _buildCameraError(error);
                  },
                ),
                _buildScanOverlay(),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Tipp: Kamera-Zugriff im Browser erlauben. Die Rückkamera wird verwendet.',
          style: TextStyle(fontSize: 12, color: Colors.black54),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildCameraError(MobileScannerException error) {
    String message;
    switch (error.errorCode) {
      case MobileScannerErrorCode.permissionDenied:
        message =
            'Kamera-Zugriff wurde verweigert. Bitte erlaube den Kamerazugriff in den Browser-Einstellungen und lade die Seite neu.';
        break;
      case MobileScannerErrorCode.controllerUninitialized:
        message = 'Kamera wird initialisiert…';
        break;
      case MobileScannerErrorCode.unsupported:
        message =
            'Kamera wird von diesem Browser/Gerät nicht unterstützt. Bitte Safari/Chrome aktuell nutzen und über HTTPS öffnen.';
        break;
      default:
        message =
            'Kamera konnte nicht gestartet werden (${error.errorCode.name}). Prüfe Berechtigungen und HTTPS.';
    }
    return Container(
      color: Colors.black87,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.videocam_off, color: Colors.white70, size: 48),
          const SizedBox(height: 12),
          Text(
            message,
            style: const TextStyle(color: Colors.white),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => _stopScan(),
            child: const Text('Zurück'),
          ),
        ],
      ),
    );
  }

  Widget _buildScanOverlay() {
    return IgnorePointer(
      child: Center(
        child: Container(
          width: 240,
          height: 240,
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white, width: 3),
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }
}
