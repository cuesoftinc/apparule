import 'dart:convert';

import 'package:apparule/src/features/auth/data/app_integrity.dart';
import 'package:apparule/src/features/auth/data/app_integrity_fake.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

// The device check's pure parts: the hashes the API recomputes, the error
// names it logs, the `proof` object it reads, and the fakes.

String _b64url(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

void main() {
  group('hashes the API recomputes', () {
    test('the Play request hash is SHA-256 of purpose, newline, binding', () {
      final want = _b64url(
        sha256.convert(utf8.encode('apparule-email-code\nbinding-1')).bytes,
      );
      expect(integrityRequestHash(emailCodeProofPurpose, 'binding-1'), want);
      expect(want, isNot(contains('=')));
    });

    test('the request hash changes with the binding and with the purpose', () {
      final a = integrityRequestHash(emailCodeProofPurpose, 'one');
      expect(integrityRequestHash(emailCodeProofPurpose, 'two'), isNot(a));
      expect(integrityRequestHash('other', 'one'), isNot(a));
    });

    test('an assertion signs purpose, binding and challenge', () {
      final want = sha256
          .convert(utf8.encode('apparule-email-code\nb-1\nc-1'))
          .bytes;
      expect(codeClientDataHash('b-1', 'c-1'), want);
      expect(codeClientDataHash('b-2', 'c-1'), isNot(want));
      expect(codeClientDataHash('b-1', 'c-2'), isNot(want));
    });

    test('an attestation signs the attest purpose and the challenge only', () {
      final want = sha256
          .convert(utf8.encode('apparule-app-attest\nc-1'))
          .bytes;
      expect(attestClientDataHash('c-1'), want);
      expect(attestClientDataHash('c-2'), isNot(want));
    });

    test('the code hash and the attest hash never coincide', () {
      expect(codeClientDataHash('', 'c-1'), isNot(attestClientDataHash('c-1')));
    });
  });

  group('integrityErrorName', () {
    test('keeps uppercase letters, digits and underscores', () {
      expect(integrityErrorName('api_not_available'), 'API_NOT_AVAILABLE');
      expect(integrityErrorName('bad name!-7'), 'BADNAME7');
    });

    test('an empty name is UNKNOWN_ERROR', () {
      expect(integrityErrorName(''), 'UNKNOWN_ERROR');
      expect(integrityErrorName('--'), 'UNKNOWN_ERROR');
    });

    test('a long name is cut at 64 characters', () {
      expect(integrityErrorName('A' * 80), hasLength(64));
    });
  });

  group('the proof object', () {
    test('a token names its platform', () {
      expect(const IntegrityToken('tok').toJson('android'), {
        'platform': 'android',
        'token': 'tok',
      });
    });

    test('an error carries only its name', () {
      expect(IntegrityError('timeout').toJson('android'), {
        'platform': 'android',
        'error': 'TIMEOUT',
      });
    });

    test('an assertion carries the key, the challenge and the assertion', () {
      expect(
        const IntegrityAssertion(
          keyId: 'k',
          challenge: 'c',
          assertion: 'a',
        ).toJson('ios'),
        {'platform': 'ios', 'key_id': 'k', 'challenge': 'c', 'assertion': 'a'},
      );
    });
  });

  group('NoAppIntegrity', () {
    test('sends no proof and never fails', () async {
      const integrity = NoAppIntegrity();
      await integrity.prepare();
      await integrity.forgetKey();
      expect(await integrity.proveCodeRequest('b'), isNull);
    });
  });

  group('FakeAppIntegrity', () {
    test('answers its proof and records each binding', () async {
      final fake = FakeAppIntegrity();
      expect(await fake.proveCodeRequest('b-1'), isA<IntegrityToken>());
      expect(fake.bindings, ['b-1']);
    });

    test('failNext answers one error and then recovers', () async {
      final fake = FakeAppIntegrity()..failNext = 'TIMEOUT';
      final first = await fake.proveCodeRequest('b');
      expect(first, isA<IntegrityError>());
      expect((first! as IntegrityError).code, 'TIMEOUT');
      expect(await fake.proveCodeRequest('b'), isA<IntegrityToken>());
    });

    test('counts warm-ups and forgotten keys', () async {
      final fake = FakeAppIntegrity();
      await fake.prepare();
      await fake.forgetKey();
      expect((fake.prepares, fake.forgets), (1, 1));
    });
  });
}
