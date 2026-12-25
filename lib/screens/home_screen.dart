import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:web/web.dart' as web;

import '../config.dart';
import '../models/spotify_models.dart';
import '../services/spotify_api_service.dart';
import '../services/spotify_auth_service.dart';
import '../theme/josiejam_theme.dart';
import '../utils/fullscreen.dart';
import '../widgets/app_toast.dart';
import '../widgets/turntable_deck.dart';
import 'create_stack_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.auth,
    required this.api,
  });

  final SpotifyAuthService auth;
  final SpotifyApiService api;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  bool _loading = true;
  bool _connected = false;

  // Bühne / Wiedergabe
  bool _showPlayer = false;
  bool _playing = false;
  bool _needleDown = false;
  bool _discEnter = false;

  // Scanner
  bool _scanning = false;
  bool _scanStartPending = false;
  bool _handlingScan = false;
  String? _lastScanned;
  DateTime? _lastScanAt;
  int _scanGeneration = 0;
  bool _scanningFromPlayer = false;
  bool _resumePlaybackAfterScan = false;
  bool _startFading = false;
  MobileScannerController? _scannerController;

  // Overlays
  late final AnimationController _loadingSpin;
  final List<ToastMessage> _toasts = [];
  final Map<int, Timer> _toastTimers = {};
  int _toastId = 0;
  bool _spotifyDialogShown = false;

  @override
  void initState() {
    super.initState();
    _loadingSpin = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
    _init();
  }

  @override
  void dispose() {
    for (final timer in _toastTimers.values) {
      timer.cancel();
    }
    _loadingSpin.dispose();
    _scannerController?.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      await widget.auth.loadFromStorage();
      await _handleIncomingCallback();
      if (widget.auth.hasRefreshToken) {
        await widget.auth.getValidAccessToken();
      }
      setState(() => _connected = widget.auth.hasRefreshToken);
    } on SpotifyAuthException catch (e) {
      _showToast(e.message, error: true);
      setState(() => _connected = widget.auth.hasRefreshToken);
    } catch (e) {
      _showToast('Initialisierung fehlgeschlagen.', error: true);
      setState(() => _connected = widget.auth.hasRefreshToken);
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        if (!_connected && !_spotifyDialogShown) {
          _spotifyDialogShown = true;
          _showConnectDialog();
        }
      }
    }
  }

  Future<void> _handleIncomingCallback() async {
    final uri = Uri.base;
    final params = uri.queryParameters;
    if (!params.containsKey('code') && !params.containsKey('error')) return;
    await widget.auth.handleCallback(uri);
    _cleanUrl();
    _showToast('Spotify wurde verbunden.');
  }

  void _cleanUrl() {
    if (!kIsWeb) return;
    final clean = Uri.base.replace(queryParameters: const {});
    web.window.history.replaceState(null, '', clean.toString());
  }

  void _showToast(String text, {bool error = false}) {
    if (!mounted || text.isEmpty) return;
    final id = ++_toastId;
    setState(() => _toasts.add(ToastMessage(id, text, error: error)));
    _toastTimers[id] = Timer(
      Duration(seconds: error ? 6 : 4),
      () => _dismissToast(id),
    );
  }

  void _dismissToast(int id) {
    _toastTimers.remove(id)?.cancel();
    if (!mounted) return;
    setState(() => _toasts.removeWhere((t) => t.id == id));
  }

  void _showConnectDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: JColors.line, width: 1.5),
        ),
        backgroundColor: JColors.cardTop,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Mit Spotify verbinden', style: JTextStyles.heading),
                const SizedBox(height: 10),
                Text(
                  'Verbinde dein Spotify-Konto, damit JosieJam die Wiedergabe starten und steuern kann.',
                  style: JTextStyles.muted.copyWith(height: 1.55),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _connect();
                  },
                  style: primaryButtonStyle().copyWith(
                    minimumSize: const WidgetStatePropertyAll(Size.fromHeight(44)),
                  ),
                  child: const Text('Mit Spotify verbinden'),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Später'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _connect() async {
    try {
      final url = await widget.auth.buildAuthorizeUrl();
      web.window.location.href = url.toString();
    } on SpotifyAuthException catch (e) {
      _showToast(e.message, error: true);
    } catch (_) {
      _showToast('Verbindung konnte nicht gestartet werden.', error: true);
    }
  }

  Future<void> _logout() async {
    await widget.auth.logout();
    setState(() {
      _connected = false;
      _showPlayer = false;
      _playing = false;
      _needleDown = false;
      _startFading = false;
      _discEnter = false;
    });
    await exitFullscreen();
    _showToast('Abgemeldet. Gespeicherte Tokens wurden gelöscht.');
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          connected: _connected,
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

  void _setVisualPlaying(bool playing) {
    _playing = playing;
    _needleDown = playing;
    if (playing) {
      // Record spins; needle drops via TurntableDeck.needleDown.
    }
  }

  Future<void> _setPlayback(bool targetPlaying) async {
    if (_playing == targetPlaying && _needleDown == targetPlaying) {
      setState(() => _setVisualPlaying(targetPlaying));
      return;
    }
    final previousPlaying = _playing;
    final previousNeedle = _needleDown;
    setState(() => _setVisualPlaying(targetPlaying));
    try {
      final msg = await widget.api.togglePlayback();
      if (!mounted) return;
      final nowPlaying = msg.contains('fortgesetzt');
      setState(() => _setVisualPlaying(nowPlaying));
      _showToast(nowPlaying ? 'Wiedergabe fortgesetzt.' : 'Wiedergabe gestoppt.');
    } on SpotifyApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _playing = previousPlaying;
        _needleDown = previousNeedle;
      });
      _showToast(e.message, error: true);
      if (e.status == 401) setState(() => _connected = false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _playing = previousPlaying;
        _needleDown = previousNeedle;
      });
      _showToast('Wiedergabe konnte nicht geändert werden.', error: true);
    }
  }

  // --- Scanner ------------------------------------------------------------

  Future<void> _startScan() async {
    if (_scanning || _scanStartPending) return;
    if (!_connected) {
      _showConnectDialog();
      return;
    }

    final generation = ++_scanGeneration;
    _scanStartPending = true;
    _handlingScan = false;
    _lastScanned = null;
    _lastScanAt = null;
    _scanningFromPlayer = _showPlayer;
    _resumePlaybackAfterScan = _scanningFromPlayer && _playing;

    if (_scanningFromPlayer) {
      if (_resumePlaybackAfterScan) {
        unawaited(_setPlayback(false));
      } else {
        setState(() => _needleDown = false);
      }
    } else {
      _startFading = true;
      _discEnter = true;
      setState(() {
        _showPlayer = true;
        _needleDown = false;
      });
    }

    // Vollbild SOFORT bei der Nutzer-Geste anfordern (danach kann die
    // Kameraberechtigung die Gesture unterbrechen), und nach Camera-Start
    // nochmals nachholen – genau wie im main-Branch.
    unawaited(requestFullscreen());

    _scannerController = MobileScannerController(
      facing: CameraFacing.back,
      detectionSpeed: DetectionSpeed.noDuplicates,
      formats: const [BarcodeFormat.qrCode],
    );
    setState(() => _scanning = true);

    // Kurze Animationsphase (Nadel/Platte) wie im Original, danach Scan aktiv.
    unawaited(_finishScanStart(generation));
  }

  Future<void> _finishScanStart(int generation) async {
    await Future<void>.delayed(const Duration(milliseconds: 750));
    if (!mounted || generation != _scanGeneration) return;
    await requestFullscreen();
    if (!mounted || generation != _scanGeneration) return;
    setState(() => _scanStartPending = false);
    _showToast('Kamera aktiv – QR-Code scannen.');
  }

  Future<void> _disposeScanner() async {
    final controller = _scannerController;
    _scannerController = null;
    await controller?.stop();
    await controller?.dispose();
  }

  Future<void> _closeScan() async {
    if (!_scanning && !_scanStartPending) return;
    _scanGeneration += 1;
    await _disposeScanner();
    if (!mounted) return;
    final returnToPlayer = _scanningFromPlayer;
    final resumePlayback = _resumePlaybackAfterScan;
    setState(() {
      _scanning = false;
      _scanStartPending = false;
      _handlingScan = false;
      _scanningFromPlayer = false;
      _resumePlaybackAfterScan = false;
      _startFading = false;
      _showPlayer = returnToPlayer;
    });
    if (returnToPlayer) {
      if (resumePlayback) await _setPlayback(true);
      _showToast('Scan abgebrochen. Wiedergabe läuft weiter.');
    } else {
      await exitFullscreen();
      _showToast('Scan abgebrochen.');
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
    if (_handlingScan || _scanStartPending || !_scanning) return;
    final raw = capture.barcodes
        .map((b) => b.rawValue)
        .whereType<String>()
        .firstWhere((v) => v.isNotEmpty, orElse: () => '');
    if (raw.isEmpty) return;
    if (!RegExp(AppConfig.spotifyTrackEpisodePattern).hasMatch(raw.trim())) {
      return; // wie im Original: nur gültige Spotify-Musiklinks verarbeiten
    }
    if (_isDuplicate(raw.trim())) return;
    setState(() => _handlingScan = true);
    await _handleScannedLink(raw.trim());
  }

  Future<void> _handleScannedLink(String link) async {
    final match = RegExp(AppConfig.spotifyTrackEpisodePattern).firstMatch(link);
    if (match == null) return;
    final kind = match.group(1)!;
    final id = match.group(2)!;

    _scanGeneration += 1;
    await _disposeScanner();
    if (!mounted) return;

    // Nadel senkt sich sofort (dropNeedle), bevor der API-Call antwortet.
    setState(() {
      _scanning = false;
      _scanStartPending = false;
      _scanningFromPlayer = false;
      _resumePlaybackAfterScan = false;
      _startFading = false;
      _showPlayer = true;
      _playing = false;
      _needleDown = true;
    });
    // Vollbild bleibt während der Wiedergabe aktiv.
    await requestFullscreen();

    try {
      await widget.api.playTrackOrEpisode(kind, id);
      if (!mounted) return;
      setState(() {
        _playing = true;
        _needleDown = true;
        _discEnter = false;
        _handlingScan = false;
      });
      _showToast('Wiedergabe gestartet.');
    } on SpotifyApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _playing = false;
        _needleDown = false;
        _showPlayer = false;
        _discEnter = false;
        _handlingScan = false;
      });
      await exitFullscreen();
      _showToast(e.message, error: true);
      if (e.status == 401) setState(() => _connected = false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _playing = false;
        _needleDown = false;
        _showPlayer = false;
        _discEnter = false;
        _handlingScan = false;
      });
      await exitFullscreen();
      _showToast('Wiedergabe nicht möglich. Prüfe deine Spotify-Verbindung.',
          error: true);
    }
  }

  void _onNextSong() {
    unawaited(requestFullscreen());
    _startScan();
  }

  // --- UI -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: JColors.bg,
      body: DecoratedBox(
        decoration: pageBackgroundDecoration(),
        child: Stack(
          children: [
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth <= 600;
                  final horizontalPadding = compact ? 16.0 : 30.0;
                  final verticalPadding = compact ? 18.0 : 30.0;
                  return Center(
                    child: SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: 520,
                          minHeight: compact ? constraints.maxHeight - 20 : 0,
                        ),
                        child: Container(
                          margin: compact ? const EdgeInsets.all(10) : null,
                          padding: EdgeInsets.symmetric(
                            horizontal: horizontalPadding,
                            vertical: verticalPadding,
                          ),
                          decoration: cardDecoration(),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildHeader(compact),
                              Flexible(
                                fit: FlexFit.loose,
                                child: _buildStage(),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (_loading) _buildLoadingOverlay(),
            ToastOverlay(
              toasts: _toasts,
              onDismiss: _dismissToast,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(bool compact) {
    return Row(
      children: [
        Semantics(
          button: true,
          label: 'Menü öffnen',
          child: InkWell(
            onTap: _openMenu,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: compact ? 48 : 42,
              height: compact ? 48 : 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [JColors.menuTop, JColors.menuBottom],
                ),
                border: Border.all(color: const Color(0xFFCBD5CB)),
                borderRadius: BorderRadius.circular(12),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0xFFB8C5B9),
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: const Icon(Icons.menu, color: Color(0xFF315344), size: 24),
            ),
          ),
        ),
        Expanded(
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Josiejam', style: JTextStyles.brand),
                const SizedBox(width: 5),
                Image.asset(
                  'assets/images/brand-mark.png',
                  width: 31,
                  height: 31,
                  fit: BoxFit.contain,
                ),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: 'Create Stack',
          onPressed: _openCreateStack,
          icon: const Icon(Icons.library_music_outlined,
              color: Color(0xFF315344)),
        ),
        IconButton(
          tooltip: 'Einstellungen',
          onPressed: _openSettings,
          icon: const Icon(Icons.settings_outlined,
              color: Color(0xFF315344)),
        ),
      ],
    );
  }

  Widget _buildStage() {
    if (_scanning) return _buildCameraStage();
    if (_showPlayer) return _buildPlayerStage();
    return _buildScanHomeStage();
  }

  Widget _buildScanHomeStage() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 26),
          TurntableDeck(
            playerMode: false,
            playing: false,
            needleDown: false,
            onPlaybackRequest: (_) async {},
          ),
          const SizedBox(height: 12),
          AnimatedOpacity(
            opacity: _startFading ? 0 : 1,
            duration: const Duration(milliseconds: 180),
            child: FilledButton(
              onPressed: _startFading ? null : _startScan,
              style: primaryButtonStyle(),
              child: const Text('Start'),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildPlayerStage() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 12),
          TurntableDeck(
            playerMode: true,
            playing: _playing,
            needleDown: _needleDown,
            discEnter: _discEnter,
            onPlaybackRequest: _setPlayback,
          ),
          const SizedBox(height: 5),
          OutlinedButton(
            onPressed: _scanStartPending ? null : _onNextSong,
            style: secondaryButtonStyle(),
            child: const Text('Nächstes'),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildCameraStage() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 12),
        Row(
          children: [
            const Expanded(
              child: Text('QR-Code scannen', style: JTextStyles.heading),
            ),
            TextButton(
              onPressed: _closeScan,
              child: const Text('Abbrechen', style: TextStyle(color: Color(0xFF55765F))),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Richte die Kamera auf einen Spotify-QR-Code.',
          style: JTextStyles.muted,
        ),
        const SizedBox(height: 12),
        Builder(
          builder: (context) {
            final height =
                (MediaQuery.sizeOf(context).height * 0.58).clamp(240.0, 520.0);
            return SizedBox(
              width: double.infinity,
              height: height,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    MobileScanner(
                      controller: _scannerController,
                      onDetect: _onDetect,
                      errorBuilder: (context, error) =>
                          _buildCameraError(error),
                    ),
                    _buildQrGuide(),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _buildQrGuide() {
    return IgnorePointer(
      child: Center(
        child: SizedBox(
          width: 240,
          height: 240,
          child: CustomPaint(painter: _QrCornerPainter()),
        ),
      ),
    );
  }

  Widget _buildCameraError(MobileScannerException error) {
    String message;
    switch (error.errorCode) {
      case MobileScannerErrorCode.permissionDenied:
        message =
            'Kamera-Zugriff wurde verweigert. Bitte erlaube den Kamerazugriff in Safari '
            '(Einstellungen → Website-Einstellungen → Kamera) und versuche es erneut.';
        break;
      case MobileScannerErrorCode.unsupported:
        message =
            'Kamera wird von diesem Browser nicht unterstützt. Öffne JosieJam in Safari '
            'über HTTPS oder http://127.0.0.1.';
        break;
      case MobileScannerErrorCode.controllerUninitialized:
      case MobileScannerErrorCode.controllerInitializing:
        message = 'Kamera wird gestartet…';
        break;
      default:
        message =
            'Kamera oder QR-Scanner konnte nicht gestartet werden. Erlaube den '
            'Kamerazugriff und prüfe die Verbindung.';
    }
    return Container(
      color: const Color(0xFF17251F),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.videocam_off, color: Colors.white70, size: 44),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 14),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: _closeScan,
            child: const Text('Zurück'),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingOverlay() {
    return Positioned.fill(
      child: Container(
        color: const Color(0xEEE8E8DF),
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RotationTransition(
              turns: _loadingSpin,
              child: Container(
                width: 82,
                height: 82,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF262421),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x5557422C),
                      blurRadius: 14,
                      offset: Offset(0, 5),
                    ),
                  ],
                ),
                child: Center(
                  child: Container(
                    width: 31,
                    height: 31,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: JColors.brass, width: 3),
                      color: JColors.forest,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Einen Moment…',
              style: TextStyle(
                fontFamily: 'DMSans',
                fontWeight: FontWeight.w600,
                color: Color(0xFF70533D),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openMenu() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFFF7F3E8),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(26, 16, 26, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close, size: 26),
                  color: JColors.text,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Josiejam', style: JTextStyles.brand),
                  const SizedBox(width: 5),
                  Image.asset(
                    'assets/images/brand-mark.png',
                    width: 31,
                    height: 31,
                  ),
                ],
              ),
              const SizedBox(height: 24),
              ListTile(
                title: const Text('Einstellungen',
                    style: TextStyle(fontFamily: 'DMSans', fontSize: 15)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _openSettings();
                },
              ),
              const SizedBox(height: 8),
              ListTile(
                title: const Text('Create Stack',
                    style: TextStyle(fontFamily: 'DMSans', fontSize: 15)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _openCreateStack();
                },
              ),
              const SizedBox(height: 24),
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFF2E5DF),
                  border: Border.all(color: const Color(0xFFE4CFC5)),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: ListTile(
                  title: const Text('Abmelden',
                      style: TextStyle(
                          fontFamily: 'DMSans',
                          fontSize: 14,
                          color: Color(0xFF874F3E))),
                  onTap: () {
                    Navigator.pop(ctx);
                    _logout();
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QrCornerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    const len = 34.0;
    final r = 12.0;
    // Ecken wie `.qr-guide i` aus style.css
    canvas.drawPath(
      Path()
        ..moveTo(0, len)
        ..lineTo(0, r)
        ..quadraticBezierTo(0, 0, r, 0)
        ..lineTo(len, 0),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(size.width - len, 0)
        ..lineTo(size.width - r, 0)
        ..quadraticBezierTo(size.width, 0, size.width, r)
        ..lineTo(size.width, len),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, size.height - len)
        ..lineTo(0, size.height - r)
        ..quadraticBezierTo(0, size.height, r, size.height)
        ..lineTo(len, size.height),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(size.width - len, size.height)
        ..lineTo(size.width - r, size.height)
        ..quadraticBezierTo(size.width, size.height, size.width, size.height - r)
        ..lineTo(size.width, size.height - len),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
