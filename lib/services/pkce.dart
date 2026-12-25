import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

class PkcePair {
  final String verifier;
  final String challenge;
  const PkcePair({required this.verifier, required this.challenge});
}

class Pkce {
  static final Random _random = Random.secure();

  /// Generates a RFC 7636 compliant code_verifier (43-128 chars, unreserved set).
  static String generateVerifier({int length = 64}) {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    // length between 43 and 128
    final len = length.clamp(43, 128);
    return List.generate(len, (_) => chars[_random.nextInt(chars.length)])
        .join();
  }

  /// S256 code_challenge = BASE64URL-ENCODE(SHA256(verifier)) without padding.
  static String challengeFor(String verifier) {
    final digest = sha256.convert(utf8.encode(verifier));
    return base64UrlEncode(digest.bytes).replaceAll('=', '');
  }

  static PkcePair create() {
    final verifier = generateVerifier();
    return PkcePair(verifier: verifier, challenge: challengeFor(verifier));
  }

  static String generateState({int length = 32}) {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    return List.generate(length, (_) => chars[_random.nextInt(chars.length)])
        .join();
  }
}
