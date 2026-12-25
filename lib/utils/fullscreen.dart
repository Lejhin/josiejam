import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

@JS('document.documentElement.webkitRequestFullscreen')
external JSPromise<JSAny?> _webkitRequestFullscreen();

@JS('document.webkitExitFullscreen')
external JSPromise<JSAny?> _webkitExitFullscreen();

@JS('document.webkitFullscreenElement')
external JSAny? get _webkitFullscreenElement;

bool get isFullscreen =>
    web.document.fullscreenElement != null || _webkitFullscreenElement != null;

/// Entspricht `document.documentElement.requestFullscreen()` aus dem
/// ursprünglichen main-Branch (plus WebKit-Fallback für Safari).
/// Im Home-Bildschirm-/Vollbildmodus blendet iOS die Now-Playing-Leiste aus.
Future<void> requestFullscreen() async {
  if (!kIsWeb || isFullscreen) return;
  try {
    await web.document.documentElement!.requestFullscreen().toDart;
    return;
  } catch (e) {
    debugPrint('Fullscreen Fehler: $e');
  }
  try {
    await _webkitRequestFullscreen().toDart;
  } catch (_) {
    // Auf manchen iPhones unterstützt Safari kein Element-Fullscreen.
  }
}

Future<void> exitFullscreen() async {
  if (!kIsWeb || !isFullscreen) return;
  try {
    await web.document.exitFullscreen().toDart;
    return;
  } catch (_) {}
  try {
    await _webkitExitFullscreen().toDart;
  } catch (_) {}
}

Future<bool> ensureCameraPermission() async {
  try {
    final stream = await web.window.navigator.mediaDevices
        .getUserMedia(web.MediaStreamConstraints(video: true.toJS))
        .toDart;
    for (final track in stream.getTracks().toDart) {
      track.stop(); // nur die Erlaubnis holen, Kamera wieder freigeben
    }
    return true;
  } catch (e) {
    debugPrint('Kamera-Erlaubnis fehlgeschlagen: $e');
    return false;
  }
}
