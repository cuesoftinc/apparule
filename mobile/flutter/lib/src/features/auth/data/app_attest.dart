import 'dart:async';
import 'dart:convert';

import 'package:apparule/src/features/auth/data/app_integrity.dart';
import 'package:apparule/src/features/auth/data/proof_api.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// AppDelegate answers this channel with Apple's `DCAppAttestService`:
/// `isSupported`, `generateKey`, `attestKey` and `generateAssertion`.
const MethodChannel appAttestChannel = MethodChannel(
  'io.cuesoft.apparule/app_attest',
);

const Duration appAttestTimeout = Duration(seconds: 20);

/// Where the App Attest key id rests. The id is public; the private key
/// never leaves the Secure Enclave. It lives with the app's own data, not
/// the keychain: Apple drops the key when the app is deleted, and the keychain
/// would keep an id that no longer opens anything.
abstract class AttestKeyStore {
  Future<String?> read();

  Future<void> write(String keyId);

  Future<void> clear();
}

/// [AttestKeyStore] over `shared_preferences`.
class PreferencesAttestKeyStore implements AttestKeyStore {
  const PreferencesAttestKeyStore();

  static const String _key = 'app_attest_key_id';

  @override
  Future<String?> read() async =>
      (await SharedPreferences.getInstance()).getString(_key);

  @override
  Future<void> write(String keyId) async {
    await (await SharedPreferences.getInstance()).setString(_key, keyId);
  }

  @override
  Future<void> clear() async {
    await (await SharedPreferences.getInstance()).remove(_key);
  }
}

/// iPhone: an App Attest key registered with the API once, then an
/// assertion from it bound to each code request.
class AppAttest implements AppIntegrity {
  AppAttest({
    required this.api,
    this.store = const PreferencesAttestKeyStore(),
    this.channel = appAttestChannel,
    this.timeout = appAttestTimeout,
  });

  final ProofApi api;
  final AttestKeyStore store;
  final MethodChannel channel;
  final Duration timeout;

  // One registration at a time: two calls in flight would make two keys.
  Future<String>? _registering;

  @override
  String get platform => 'ios';

  @override
  Future<void> prepare() async {
    try {
      await _key().timeout(timeout);
    } on Object {
      // A failed warm-up surfaces as the error name on the next proof.
    }
  }

  @override
  Future<IntegrityProof> proveCodeRequest(String binding) async {
    try {
      return await _prove(binding).timeout(timeout);
    } on TimeoutException {
      return IntegrityError(integrityTimeout);
    } on PlatformException catch (error) {
      if (error.code == 'invalidKey') await store.clear();
      return IntegrityError(error.code);
    } on MissingPluginException {
      return IntegrityError('CHANNEL_UNAVAILABLE');
    } on _Unsupported {
      return IntegrityError('UNSUPPORTED');
    } on Object {
      return IntegrityError('CLIENT_ERROR');
    }
  }

  @override
  Future<void> forgetKey() => store.clear();

  Future<IntegrityProof> _prove(String binding) async {
    final keyId = await _key();
    final challenge = await api.challenge();
    final assertion = await channel.invokeMethod<Uint8List>(
      'generateAssertion',
      {
        'keyId': keyId,
        'clientDataHash': codeClientDataHash(binding, challenge),
      },
    );
    if (assertion == null || assertion.isEmpty) {
      return IntegrityError('NO_ASSERTION');
    }
    return IntegrityAssertion(
      keyId: keyId,
      challenge: challenge,
      assertion: base64.encode(assertion),
    );
  }

  Future<String> _key() async {
    final known = await store.read();
    if (known != null && known.isNotEmpty) return known;
    return _registering ??= _register().whenComplete(() => _registering = null);
  }

  Future<String> _register() async {
    final supported = await channel.invokeMethod<bool>('isSupported');
    if (supported != true) throw const _Unsupported();
    final keyId = await channel.invokeMethod<String>('generateKey');
    if (keyId == null || keyId.isEmpty) {
      throw PlatformException(code: 'NO_KEY');
    }
    final challenge = await api.challenge();
    final attestation = await channel.invokeMethod<Uint8List>('attestKey', {
      'keyId': keyId,
      'clientDataHash': attestClientDataHash(challenge),
    });
    if (attestation == null || attestation.isEmpty) {
      throw PlatformException(code: 'NO_ATTESTATION');
    }
    await api.registerKey(
      keyId: keyId,
      challenge: challenge,
      attestation: base64.encode(attestation),
    );
    await store.write(keyId);
    return keyId;
  }
}

class _Unsupported implements Exception {
  const _Unsupported();
}
