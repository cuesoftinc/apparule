import 'dart:async';
import 'dart:convert';

import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/features/auth/data/app_integrity.dart';
import 'package:apparule/src/features/auth/data/app_integrity_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_api.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

// The emailed-code request with its device check: the proof travels in the
// body, bound to the address's binding; a 403 that says the key or challenge
// is gone is answered once with a new proof; any other refusal is shown.

class _MockPersistenceService extends Mock implements PersistenceService {}

class _Adapter implements HttpClientAdapter {
  _Adapter(this._reply);

  final ResponseBody Function(int attempt, Map<String, dynamic> body) _reply;
  final List<Map<String, dynamic>> codeBodies = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bytes = <int>[
      if (requestStream != null)
        for (final chunk in await requestStream.toList()) ...chunk,
    ];
    final body = bytes.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    if (options.path == '/api/v1/auth/email/code') {
      codeBodies.add(body);
      return _reply(codeBodies.length, body);
    }
    return _json(404, {});
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

ResponseBody _sent() => _json(200, {'expires_in': 600, 'resend_after': 30});

ResponseBody _refused(
  int status,
  String code, [
  Map<String, Object>? details,
]) => _json(status, {
  'error': {'code': code, 'message': 'x', 'details': details ?? {}},
});

void main() {
  late _MockPersistenceService persistence;
  late Dio dio;
  late _Adapter adapter;
  late FakeAppIntegrity integrity;

  AuthRepositoryApi build() => AuthRepositoryApi(
    dio: dio,
    persistenceService: persistence,
    integrity: integrity,
  );

  void reply(ResponseBody Function(int attempt, Map<String, dynamic> body) f) {
    adapter = _Adapter(f);
    dio.httpClientAdapter = adapter;
  }

  setUp(() {
    persistence = _MockPersistenceService();
    when(() => persistence.readSessionToken()).thenAnswer((_) async => null);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
    integrity = FakeAppIntegrity();
    reply((_, _) => _sent());
  });

  group('the proof in the code request', () {
    test('travels in the body, naming its platform', () async {
      await build().requestEmailCode('kiki@example.com');

      expect(adapter.codeBodies.single['proof'], {
        'platform': 'android',
        'token': 'fake-integrity-token',
      });
      expect(adapter.codeBodies.single['email'], 'kiki@example.com');
    });

    test('is made for the same binding the request carries', () async {
      await build().requestEmailCode('kiki@example.com');

      expect(integrity.bindings, [adapter.codeBodies.single['binding']]);
    });

    test('keeps the binding through a resend and proves it again', () async {
      final repository = build();
      await repository.requestEmailCode('kiki@example.com');
      await repository.requestEmailCode(' Kiki@Example.com ');

      expect(integrity.bindings, hasLength(2));
      expect(integrity.bindings.toSet(), hasLength(1));
    });

    test('an iPhone assertion carries its key and challenge', () async {
      integrity = FakeAppIntegrity(
        platform: 'ios',
        proof: const IntegrityAssertion(
          keyId: 'key-1',
          challenge: 'challenge-1',
          assertion: 'assertion-1',
        ),
      );
      await build().requestEmailCode('kiki@example.com');

      expect(adapter.codeBodies.single['proof'], {
        'platform': 'ios',
        'key_id': 'key-1',
        'challenge': 'challenge-1',
        'assertion': 'assertion-1',
      });
    });

    test('a platform error is sent as its name', () async {
      integrity.failNext = 'NETWORK_ERROR';
      await build().requestEmailCode('kiki@example.com');

      expect(adapter.codeBodies.single['proof'], {
        'platform': 'android',
        'error': 'NETWORK_ERROR',
      });
    });

    test('a platform with no check sends no proof', () async {
      integrity.proof = null;
      await build().requestEmailCode('kiki@example.com');

      expect(adapter.codeBodies.single.containsKey('proof'), isFalse);
    });

    test('a repository built with no integrity sends no proof', () async {
      await AuthRepositoryApi(
        dio: dio,
        persistenceService: persistence,
      ).requestEmailCode('kiki@example.com');

      expect(adapter.codeBodies.single.containsKey('proof'), isFalse);
    });
  });

  group('a key or challenge the API no longer knows', () {
    test('key_unknown forgets the key and asks once more', () async {
      reply(
        (attempt, _) => attempt == 1
            ? _refused(403, 'human_proof_required', {'reason': 'key_unknown'})
            : _sent(),
      );
      final sent = await build().requestEmailCode('kiki@example.com');

      expect(sent.resendAfter, const Duration(seconds: 30));
      expect(adapter.codeBodies, hasLength(2));
      expect(integrity.forgets, 1);
      expect(integrity.bindings.toSet(), hasLength(1));
    });

    test('challenge_expired asks once more and keeps the key', () async {
      reply(
        (attempt, _) => attempt == 1
            ? _refused(403, 'human_proof_required', {
                'reason': 'challenge_expired',
              })
            : _sent(),
      );
      await build().requestEmailCode('kiki@example.com');

      expect(adapter.codeBodies, hasLength(2));
      expect(integrity.forgets, 0);
    });

    test('a second refusal is shown and not retried again', () async {
      reply(
        (_, _) =>
            _refused(403, 'human_proof_required', {'reason': 'key_unknown'}),
      );

      await expectLater(
        build().requestEmailCode('kiki@example.com'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.proofRequired,
          ),
        ),
      );
      expect(adapter.codeBodies, hasLength(2));
    });

    test('a refusal with no reason is not retried', () async {
      reply((_, _) => _refused(403, 'human_proof_required'));

      await expectLater(
        build().requestEmailCode('kiki@example.com'),
        throwsA(isA<AuthException>()),
      );
      expect(adapter.codeBodies, hasLength(1));
      expect(integrity.forgets, 0);
    });

    test('a refusal that is not about the proof is not retried', () async {
      reply(
        (_, _) => _refused(403, 'account_disabled', {'reason': 'key_unknown'}),
      );

      await expectLater(
        build().requestEmailCode('kiki@example.com'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.userDisabled,
          ),
        ),
      );
      expect(adapter.codeBodies, hasLength(1));
    });
  });

  group('refusals map to what the person can do', () {
    Future<AuthErrorCode> codeFor(ResponseBody body) async {
      reply((_, _) => body);
      try {
        await build().requestEmailCode('kiki@example.com');
      } on AuthException catch (error) {
        return error.code;
      }
      fail('the request was not refused');
    }

    test('403 human_proof_required asks for an app update', () async {
      expect(
        await codeFor(_refused(403, 'human_proof_required')),
        AuthErrorCode.proofRequired,
      );
    });

    test('503 human_proof_unavailable asks to try later', () async {
      expect(
        await codeFor(_refused(503, 'human_proof_unavailable')),
        AuthErrorCode.proofUnavailable,
      );
    });

    test('429 is still rateLimited', () async {
      expect(
        await codeFor(_refused(429, 'rate_limited')),
        AuthErrorCode.rateLimited,
      );
    });
  });

  group('warm-up', () {
    test('a signed-out restore warms the device check up', () async {
      final session = await build().restoreSession();
      await Future<void>.delayed(Duration.zero);

      expect(session, isNull);
      expect(integrity.prepares, 1);
    });

    test('a restore with a token does not', () async {
      when(
        () => persistence.readSessionToken(),
      ).thenAnswer((_) async => 'tok');
      reply((_, _) => _json(404, {}));
      await build().restoreSession();

      expect(integrity.prepares, 0);
    });
  });
}
