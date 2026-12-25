import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:josiejam_app/services/pkce.dart';

void main() {
  group('Pkce', () {
    test('generateVerifier has valid length and charset', () {
      final v = Pkce.generateVerifier();
      expect(v.length, greaterThanOrEqualTo(43));
      expect(v.length, lessThanOrEqualTo(128));
      final allowed = RegExp(r'^[A-Za-z0-9\-._~]+$');
      expect(allowed.hasMatch(v), isTrue);
    });

    test('generateVerifier respects custom length within bounds', () {
      expect(Pkce.generateVerifier(length: 43).length, 43);
      expect(Pkce.generateVerifier(length: 128).length, 128);
      // clamped
      expect(Pkce.generateVerifier(length: 10).length, 43);
      expect(Pkce.generateVerifier(length: 200).length, 128);
    });

    test('challengeFor matches RFC 7636 S256 definition', () {
      // RFC 7636 example-like vector (verifier -> S256 challenge)
      const verifier = 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk';
      const expected = 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM';
      expect(Pkce.challengeFor(verifier), expected);
    });

    test('challengeFor is base64url without padding', () {
      final v = Pkce.generateVerifier();
      final challenge = Pkce.challengeFor(v);
      expect(challenge.contains('='), isFalse);
      expect(challenge.contains('+'), isFalse);
      expect(challenge.contains('/'), isFalse);
      // must be sha256 length (32 bytes) base64url -> 43 chars
      expect(challenge.length, 43);
      // Verify manually
      final digest = sha256.convert(utf8.encode(v));
      final manual = base64UrlEncode(digest.bytes).replaceAll('=', '');
      expect(challenge, manual);
    });

    test('create returns matching pair', () {
      final pair = Pkce.create();
      expect(pair.verifier, isNotEmpty);
      expect(Pkce.challengeFor(pair.verifier), pair.challenge);
    });

    test('generateState is url-safe and non-empty', () {
      final s = Pkce.generateState();
      expect(s.length, 32);
      final allowed = RegExp(r'^[A-Za-z0-9\-._~]+$');
      expect(allowed.hasMatch(s), isTrue);
    });

    test('two verifiers/states differ (randomness)', () {
      // Extremely unlikely to collide.
      expect(Pkce.generateVerifier(), isNot(Pkce.generateVerifier()));
      expect(Pkce.generateState(), isNot(Pkce.generateState()));
    });
  });
}
