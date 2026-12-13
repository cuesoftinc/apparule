import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

/// The purpose the API binds into an emailed-code request's proof
/// (api/common/internal/proof `Purpose`).
const String emailCodeProofPurpose = 'apparule-email-code';

/// The purpose an App Attest key is attested under (`AttestPurpose`).
const String attestProofPurpose = 'apparule-app-attest';

/// No Play cloud project number was built in.
const String integrityNotConfigured = 'NOT_CONFIGURED';

/// The platform gave no answer within the app's own timeout.
const String integrityTimeout = 'TIMEOUT';

const int _maxErrorLength = 64;

/// Base64url without padding of SHA-256 over the UTF-8 of [purpose], a
/// newline and [secret]: the hash the API recomputes from the binding it
/// receives, and Play's `requestHash`.
String integrityRequestHash(String purpose, String secret) {
  final digest = sha256.convert(utf8.encode('$purpose\n$secret'));
  return base64Url.encode(digest.bytes).replaceAll('=', '');
}

/// What an iPhone passes to App Attest as `clientDataHash` when it signs a
/// code request: SHA-256 of the purpose, the binding and the API's
/// challenge, newline apart.
Uint8List codeClientDataHash(String binding, String challenge) =>
    Uint8List.fromList(
      sha256
          .convert(utf8.encode('$emailCodeProofPurpose\n$binding\n$challenge'))
          .bytes,
    );

/// What an iPhone passes to App Attest as `clientDataHash` when it attests
/// a new key: SHA-256 of the attest purpose and the API's challenge.
Uint8List attestClientDataHash(String challenge) => Uint8List.fromList(
  sha256.convert(utf8.encode('$attestProofPurpose\n$challenge')).bytes,
);

/// Uppercase letters, digits and underscores, at most 64 characters.
String integrityErrorName(String raw) {
  final name = raw.toUpperCase().replaceAll(RegExp('[^A-Z0-9_]'), '');
  if (name.isEmpty) return 'UNKNOWN_ERROR';
  return name.length > _maxErrorLength
      ? name.substring(0, _maxErrorLength)
      : name;
}

/// What the phone can show the API about itself for one code request.
@immutable
sealed class IntegrityProof {
  const IntegrityProof();

  /// The `proof` object of `POST /api/v1/auth/email/code` for [platform].
  Map<String, Object> toJson(String platform);
}

/// A Play Integrity standard token. A token is secret and is never logged.
final class IntegrityToken extends IntegrityProof {
  const IntegrityToken(this.token);

  final String token;

  @override
  Map<String, Object> toJson(String platform) => {
    'platform': platform,
    'token': token,
  };
}

/// Why the platform has no proof: its error name.
final class IntegrityError extends IntegrityProof {
  IntegrityError(String code) : code = integrityErrorName(code);

  final String code;

  @override
  Map<String, Object> toJson(String platform) => {
    'platform': platform,
    'error': code,
  };
}

/// An App Attest assertion from the key the API already knows.
final class IntegrityAssertion extends IntegrityProof {
  const IntegrityAssertion({
    required this.keyId,
    required this.challenge,
    required this.assertion,
  });

  final String keyId;
  final String challenge;
  final String assertion;

  @override
  Map<String, Object> toJson(String platform) => {
    'platform': platform,
    'key_id': keyId,
    'challenge': challenge,
    'assertion': assertion,
  };
}

/// The device check the API reads on an emailed-code request: Play
/// Integrity on Android, App Attest on iPhone.
abstract class AppIntegrity {
  /// `android` or `ios`; the platform the proof names.
  String get platform;

  /// Starts the platform's check early; never throws.
  Future<void> prepare();

  /// A proof bound to [binding], the secret this app made for the code it
  /// asks for. Never throws and never waits past its own timeout; null
  /// when the platform has no check to send.
  Future<IntegrityProof?> proveCodeRequest(String binding);

  /// The API did not know the key behind the last proof: drop it, so the
  /// next proof registers a new one. A no-op where there is no key.
  Future<void> forgetKey();
}

/// Sends no proof: web-less test setups and platforms without a check.
class NoAppIntegrity implements AppIntegrity {
  const NoAppIntegrity();

  @override
  String get platform => 'none';

  @override
  Future<void> prepare() async {}

  @override
  Future<IntegrityProof?> proveCodeRequest(String binding) async => null;

  @override
  Future<void> forgetKey() async {}
}
