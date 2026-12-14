import 'dart:async';
import 'dart:convert';

import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/features/auth/data/auth_repository_api.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:apparule/src/features/auth/domain/auth_session.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

// The §9 SSO handoff tested at the repository seam: a recording Dio
// adapter and an injected web-auth function keep it pure Dart, no
// platform channels (mobile-implementation.md §8).

class _MockPersistenceService extends Mock implements PersistenceService {}

typedef _Reply = ResponseBody Function(RequestOptions options, String body);

class _Adapter implements HttpClientAdapter {
  _Adapter(this._reply);

  final _Reply _reply;
  final List<({RequestOptions options, String body})> requests = [];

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
    final body = utf8.decode(bytes);
    requests.add((options: options, body: body));
    return _reply(options, body);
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

const _account = {
  'id': 'acct-1',
  'email': 'temi.adeyemi@example.com',
  'display_name': 'Temitope Adeyemi',
  'avatar_url': 'https://cdn.example.com/temi.png',
};

const _expectedSession = AuthSession(
  uid: 'acct-1',
  email: 'temi.adeyemi@example.com',
  displayName: 'Temitope Adeyemi',
  photoUrl: 'https://cdn.example.com/temi.png',
);

String _s256(String verifier) => base64Url
    .encode(sha256.convert(ascii.encode(verifier)).bytes)
    .replaceAll('=', '');

void main() {
  late _MockPersistenceService persistence;
  late _Adapter adapter;
  late Dio dio;
  late List<String> authenticatedUrls;
  late Future<String> Function() onAuthenticate;

  AuthRepositoryApi build() => AuthRepositoryApi(
    dio: dio,
    persistenceService: persistence,
    webAuthenticate: ({required url, required callbackUrlScheme}) {
      expect(callbackUrlScheme, 'apparule');
      authenticatedUrls.add(url);
      return onAuthenticate();
    },
  );

  void useReply(_Reply reply) {
    adapter = _Adapter(reply);
    dio.httpClientAdapter = adapter;
  }

  setUp(() {
    persistence = _MockPersistenceService();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
    // As the shared API client does: the stored token rides every call.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await persistence.readSessionToken();
          if (token != null) options.headers['Authorization'] = 'Bearer $token';
          handler.next(options);
        },
      ),
    );
    authenticatedUrls = [];
    onAuthenticate = () async => 'apparule://app/auth/callback?handoff=h-1';
    when(() => persistence.writeSessionToken(any())).thenAnswer((_) async {});
    when(() => persistence.clearSessionToken()).thenAnswer((_) async {});
    when(() => persistence.readSessionToken()).thenAnswer((_) async => null);
    when(() => persistence.readKeptSession()).thenAnswer((_) async => null);
    when(() => persistence.writeKeptSession(any())).thenAnswer((_) async {});
    useReply((options, body) {
      return switch (options.path) {
        '/api/v1/auth/sso/exchange' => _json(200, {
          'access_token': 'tok-1',
          'expires_in': 900,
        }),
        '/api/v1/me' => _json(200, _account),
        _ => _json(404, {}),
      };
    });
  });

  group('signInWithGoogle', () {
    test('runs the handoff and binds the verifier to the challenge', () async {
      final repository = build();
      final changes = <AuthSession?>[];
      final sub = repository.sessionChanges().listen(changes.add);
      addTearDown(sub.cancel);

      final session = await repository.signInWithGoogle();
      await Future<void>.delayed(Duration.zero);

      expect(session, _expectedSession);
      expect(changes, [_expectedSession]);

      final start = Uri.parse(authenticatedUrls.single);
      expect(start.origin, 'https://api.example.com');
      expect(start.path, '/api/v1/auth/sso/google');
      expect(start.queryParameters['return_to'], 'apparule://app');

      final exchange = adapter.requests.firstWhere(
        (r) => r.options.path == '/api/v1/auth/sso/exchange',
      );
      expect(exchange.options.method, 'POST');
      expect(exchange.options.headers['Content-Type'], contains('json'));
      final posted = jsonDecode(exchange.body) as Map<String, dynamic>;
      final verifier = posted['verifier'] as String;
      expect(posted['handoff'], 'h-1');
      expect(verifier, matches(RegExp(r'^[A-Za-z0-9\-._~]{43,128}$')));
      expect(start.queryParameters['cv'], _s256(verifier));

      verify(() => persistence.writeSessionToken('tok-1')).called(1);
      expect(adapter.requests.last.options.path, '/api/v1/me');
    });

    test('a dismissed browser tab is canceled', () async {
      onAuthenticate = () async =>
          throw PlatformException(code: 'CANCELED', message: 'User canceled');

      await expectLater(
        build().signInWithGoogle(),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.canceled,
          ),
        ),
      );
      expect(adapter.requests, isEmpty);
      verifyNever(() => persistence.writeSessionToken(any()));
    });

    test('error=access_denied from the API is canceled', () async {
      onAuthenticate = () async =>
          'apparule://app/signin?error=access_denied&message=Denied';

      await expectLater(
        build().signInWithGoogle(),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.canceled,
          ),
        ),
      );
      expect(adapter.requests, isEmpty);
    });

    test('any other callback error is unknown with its description', () async {
      onAuthenticate = () async =>
          'apparule://app/signin?error=sso_failed&error_description=Try%20again';

      await expectLater(
        build().signInWithGoogle(),
        throwsA(
          isA<AuthException>()
              .having((e) => e.code, 'code', AuthErrorCode.unknown)
              .having((e) => e.message, 'message', 'Try again'),
        ),
      );
    });

    test('a callback with no handoff is unknown', () async {
      onAuthenticate = () async => 'apparule://app/auth/callback';

      await expectLater(
        build().signInWithGoogle(),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.unknown,
          ),
        ),
      );
    });

    test(
      'exchange 401 handoff_invalid is unknown and stores nothing',
      () async {
        useReply((options, body) {
          return _json(401, {
            'error': {'code': 'handoff_invalid', 'message': 'Expired'},
          });
        });

        await expectLater(
          build().signInWithGoogle(),
          throwsA(
            isA<AuthException>()
                .having((e) => e.code, 'code', AuthErrorCode.unknown)
                .having(
                  (e) => e.message,
                  'message',
                  contains('handoff_invalid'),
                ),
          ),
        );
        verifyNever(() => persistence.writeSessionToken(any()));
      },
    );

    test('a connection failure maps to network', () async {
      useReply((options, body) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        );
      });

      await expectLater(
        build().signInWithGoogle(),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.network,
          ),
        ),
      );
    });

    test('a failed session read after exchange clears the token', () async {
      useReply((options, body) {
        return options.path == '/api/v1/auth/sso/exchange'
            ? _json(200, {'access_token': 'tok-1', 'expires_in': 900})
            : _json(401, {});
      });

      await expectLater(
        build().signInWithGoogle(),
        throwsA(isA<AuthException>()),
      );
      verify(() => persistence.clearSessionToken()).called(1);
    });
  });

  group('signInWithApple', () {
    test('runs the same handoff against the Apple start path', () async {
      final session = await build().signInWithApple();

      expect(session, _expectedSession);
      final start = Uri.parse(authenticatedUrls.single);
      expect(start.path, '/api/v1/auth/sso/apple');
      expect(start.queryParameters['return_to'], 'apparule://app');
      expect(start.queryParameters['cv'], isNotEmpty);
      verify(() => persistence.writeSessionToken('tok-1')).called(1);
    });

    test('a cancelled Apple sheet comes back as canceled', () async {
      onAuthenticate = () async => 'apparule://app/signin?error=access_denied';
      await expectLater(
        build().signInWithApple(),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.canceled,
          ),
        ),
      );
    });

    for (final (error, code) in <(String, AuthErrorCode)>[
      ('account_disabled', AuthErrorCode.userDisabled),
      ('account_conflict', AuthErrorCode.accountConflict),
    ]) {
      test('callback error $error maps to ${code.name}', () async {
        onAuthenticate = () async => 'apparule://app/signin?error=$error';
        await expectLater(
          build().signInWithApple(),
          throwsA(isA<AuthException>().having((e) => e.code, 'code', code)),
        );
        expect(adapter.requests, isEmpty);
        verifyNever(() => persistence.writeSessionToken(any()));
      });
    }
  });

  group('emailed code', () {
    Map<String, dynamic> posted(String path) =>
        jsonDecode(
              adapter.requests.firstWhere((r) => r.options.path == path).body,
            )
            as Map<String, dynamic>;

    test('requests a code and reports its timings', () async {
      useReply(
        (options, body) => _json(202, {'expires_in': 600, 'resend_after': 45}),
      );

      final sent = await build().requestEmailCode('grace@example.com');

      expect(sent.expiresIn, const Duration(minutes: 10));
      expect(sent.resendAfter, const Duration(seconds: 45));
      expect(posted('/api/v1/auth/email/code'), {
        'email': 'grace@example.com',
        'binding': matches(RegExp(r'^[A-Za-z0-9_-]{43}$')),
      });
      verifyNever(() => persistence.writeSessionToken(any()));
    });

    test('keeps one binding per address through a resend', () async {
      useReply(
        (options, body) => _json(202, {'expires_in': 600, 'resend_after': 45}),
      );
      final repository = build();

      await repository.requestEmailCode('grace@example.com');
      await repository.requestEmailCode(' Grace@Example.com ');
      await repository.requestEmailCode('ada@example.com');

      final bindings = [
        for (final r in adapter.requests)
          (jsonDecode(r.body) as Map<String, dynamic>)['binding'],
      ];
      expect(bindings[1], bindings[0]);
      expect(bindings[2], isNot(bindings[0]));
    });

    test('verifies a code, keeps the token and emits the session', () async {
      useReply((options, body) {
        return switch (options.path) {
          '/api/v1/auth/email/code' => _json(202, {
            'expires_in': 600,
            'resend_after': 30,
          }),
          '/api/v1/auth/email/verify' => _json(200, {
            'access_token': 'tok-email',
            'expires_in': 900,
          }),
          '/api/v1/me' => _json(200, _account),
          _ => _json(404, {}),
        };
      });
      final repository = build();
      final changes = <AuthSession?>[];
      final sub = repository.sessionChanges().listen(changes.add);
      addTearDown(sub.cancel);

      await repository.requestEmailCode('grace@example.com');
      final binding = posted('/api/v1/auth/email/code')['binding'];
      final session = await repository.verifyEmailCode(
        'grace@example.com',
        '123456',
      );
      await Future<void>.delayed(Duration.zero);

      expect(session, _expectedSession);
      expect(changes, [_expectedSession]);
      expect(posted('/api/v1/auth/email/verify'), {
        'email': 'grace@example.com',
        'code': '123456',
        'binding': binding,
      });
      verify(() => persistence.writeSessionToken('tok-email')).called(1);
    });

    for (final (status, body, code)
        in <(int, Map<String, Object>, AuthErrorCode)>[
          (
            429,
            {
              'error': {'code': 'rate_limited'},
            },
            AuthErrorCode.rateLimited,
          ),
          (
            422,
            {
              'error': {'code': 'validation_failed'},
            },
            AuthErrorCode.invalidEmail,
          ),
          (
            401,
            {
              'error': {'code': 'code_invalid'},
            },
            AuthErrorCode.codeInvalid,
          ),
          (
            403,
            {
              'error': {'code': 'account_disabled'},
            },
            AuthErrorCode.userDisabled,
          ),
          (
            500,
            {
              'error': {'code': 'internal'},
            },
            AuthErrorCode.unknown,
          ),
        ]) {
      test('verify answered $status ${(body['error']! as Map)['code']} is '
          '${code.name} and stores nothing', () async {
        useReply((options, _) => _json(status, body));
        await expectLater(
          build().verifyEmailCode('grace@example.com', '123456'),
          throwsA(isA<AuthException>().having((e) => e.code, 'code', code)),
        );
        verifyNever(() => persistence.writeSessionToken(any()));
      });
    }

    test('a rate-limited request is rateLimited', () async {
      useReply(
        (options, _) => _json(429, {
          'error': {'code': 'rate_limited'},
        }),
      );
      await expectLater(
        build().requestEmailCode('grace@example.com'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.rateLimited,
          ),
        ),
      );
    });

    test('a connection failure maps to network', () async {
      useReply((options, _) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        );
      });
      await expectLater(
        build().requestEmailCode('grace@example.com'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.network,
          ),
        ),
      );
    });

    test('a verify answer with no token is unknown', () async {
      useReply((options, _) => _json(200, {}));
      await expectLater(
        build().verifyEmailCode('grace@example.com', '123456'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.unknown,
          ),
        ),
      );
      verifyNever(() => persistence.writeSessionToken(any()));
    });
  });

  group('restoreSession', () {
    test('a valid token restores the session', () async {
      when(
        () => persistence.readSessionToken(),
      ).thenAnswer((_) async => 'tok-1');

      expect(await build().restoreSession(), _expectedSession);
      expect(adapter.requests.single.options.path, '/api/v1/me');
      verifyNever(() => persistence.clearSessionToken());
    });

    test('no stored token is signed out without a request', () async {
      expect(await build().restoreSession(), isNull);
      expect(adapter.requests, isEmpty);
    });

    test('401 clears the token and returns null', () async {
      when(
        () => persistence.readSessionToken(),
      ).thenAnswer((_) async => 'stale');
      useReply((options, body) => _json(401, {}));

      expect(await build().restoreSession(), isNull);
      verify(() => persistence.clearSessionToken()).called(1);
    });

    test('a read session is kept for the next launch', () async {
      when(
        () => persistence.readSessionToken(),
      ).thenAnswer((_) async => 'tok-1');

      await build().restoreSession();
      final kept =
          verify(
                () => persistence.writeKeptSession(captureAny()),
              ).captured.single
              as String;
      expect(jsonDecode(kept), {
        'token': _digest('tok-1'),
        'uid': 'acct-1',
        'email': 'temi.adeyemi@example.com',
        'display_name': 'Temitope Adeyemi',
        'photo_url': 'https://cdn.example.com/temi.png',
      });
    });

    // N248: a relaunch never waits on /me behind the splash.
    group('with a kept session', () {
      const kept = AuthSession(uid: 'acct-1', displayName: 'Old name');
      late Completer<void> answer;
      late ResponseBody Function(RequestOptions options) me;

      setUp(() {
        when(
          () => persistence.readSessionToken(),
        ).thenAnswer((_) async => 'tok-1');
        when(() => persistence.readKeptSession()).thenAnswer(
          (_) async => jsonEncode({
            'token': _digest('tok-1'),
            'uid': 'acct-1',
            'display_name': 'Old name',
          }),
        );
        answer = Completer<void>();
        me = (options) => _json(200, _account);
        dio.httpClientAdapter = _AsyncAdapter(answer.future, (o) => me(o));
      });

      test('opens on it at once and takes the fresh account after', () async {
        final repository = build();
        final changes = <AuthSession?>[];
        final sub = repository.sessionChanges().listen(changes.add);
        addTearDown(sub.cancel);

        expect(await repository.restoreSession(), kept);
        expect(changes, isEmpty);

        answer.complete();
        await pumpEventQueue();
        expect(changes, [_expectedSession]);
      });

      test('a refused token signs out and drops it', () async {
        final repository = build();
        final changes = <AuthSession?>[];
        final sub = repository.sessionChanges().listen(changes.add);
        addTearDown(sub.cancel);

        expect(await repository.restoreSession(), kept);
        me = (options) => _json(401, {});
        answer.complete();
        await pumpEventQueue();
        expect(changes, [null]);
        verify(() => persistence.clearSessionToken()).called(1);
      });

      test('an unreachable API keeps it', () async {
        final repository = build();
        final changes = <AuthSession?>[];
        final sub = repository.sessionChanges().listen(changes.add);
        addTearDown(sub.cancel);

        expect(await repository.restoreSession(), kept);
        me = (options) => throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        );
        answer.complete();
        await pumpEventQueue();
        expect(changes, isEmpty);
        verifyNever(() => persistence.clearSessionToken());
      });

      test('a late answer after a sign-out keeps nothing', () async {
        final repository = build();
        final changes = <AuthSession?>[];
        final sub = repository.sessionChanges().listen(changes.add);
        addTearDown(sub.cancel);

        expect(await repository.restoreSession(), kept);
        when(
          () => persistence.readSessionToken(),
        ).thenAnswer((_) async => null);
        answer.complete();
        await pumpEventQueue();
        expect(changes, isEmpty);
        verifyNever(() => persistence.writeKeptSession(any()));
      });

      test('one kept for another token is not opened on', () async {
        when(
          () => persistence.readSessionToken(),
        ).thenAnswer((_) async => 'tok-2');
        final restoring = build().restoreSession();
        await pumpEventQueue();
        answer.complete();
        expect(await restoring, _expectedSession);
      });

      test('an expired token reads /me first', () async {
        String jwt(DateTime exp) {
          final claims = jsonEncode({
            'exp': exp.millisecondsSinceEpoch ~/ 1000,
          });
          final payload = base64Url.encode(utf8.encode(claims));
          return 'h.${payload.replaceAll('=', '')}.s';
        }

        final expired = jwt(DateTime.now().subtract(const Duration(hours: 1)));
        when(
          () => persistence.readSessionToken(),
        ).thenAnswer((_) async => expired);
        when(() => persistence.readKeptSession()).thenAnswer(
          (_) async => jsonEncode({'token': _digest(expired), 'uid': 'acct-1'}),
        );
        me = (options) => _json(401, {});
        final restoring = build().restoreSession();
        await pumpEventQueue();
        answer.complete();
        expect(await restoring, isNull);

        final live = jwt(DateTime.now().add(const Duration(hours: 1)));
        when(
          () => persistence.readSessionToken(),
        ).thenAnswer((_) async => live);
        when(() => persistence.readKeptSession()).thenAnswer(
          (_) async => jsonEncode({'token': _digest(live), 'uid': 'acct-1'}),
        );
        expect(
          await build().restoreSession(),
          const AuthSession(uid: 'acct-1'),
        );
      });

      test('a sign-out meanwhile wins over the late answer', () async {
        final repository = build();
        final changes = <AuthSession?>[];
        final sub = repository.sessionChanges().listen(changes.add);
        addTearDown(sub.cancel);

        expect(await repository.restoreSession(), kept);
        when(
          () => persistence.readSessionToken(),
        ).thenAnswer((_) async => null);
        me = (options) => _json(401, {});
        answer.complete();
        await pumpEventQueue();
        expect(changes, isEmpty);
        verifyNever(() => persistence.clearSessionToken());
      });
    });

    test('an unreachable API returns null and keeps the token', () async {
      when(
        () => persistence.readSessionToken(),
      ).thenAnswer((_) async => 'tok-1');
      useReply((options, body) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        );
      });

      expect(await build().restoreSession(), isNull);
      verifyNever(() => persistence.clearSessionToken());
    });
  });

  group('signOut', () {
    test('posts logout, clears the token and emits signed out', () async {
      useReply((options, body) => ResponseBody.fromString('', 204));
      final repository = build();
      final changes = <AuthSession?>[];
      final sub = repository.sessionChanges().listen(changes.add);
      addTearDown(sub.cancel);

      await repository.signOut();
      await Future<void>.delayed(Duration.zero);

      expect(adapter.requests.single.options.path, '/api/v1/auth/logout');
      expect(adapter.requests.single.options.method, 'POST');
      verify(() => persistence.clearSessionToken()).called(1);
      expect(changes, [null]);
    });

    test(
      'runs the hook while the session still speaks for the account',
      () async {
        final order = <String>[];
        useReply((options, body) {
          order.add(options.path);
          return ResponseBody.fromString('', 204);
        });
        final repository = AuthRepositoryApi(
          dio: dio,
          persistenceService: persistence,
          beforeSignOut: () async {
            order.add('hook');
            verifyNever(() => persistence.clearSessionToken());
          },
        );

        await repository.signOut();

        expect(order, ['hook', '/api/v1/auth/logout']);
        verify(() => persistence.clearSessionToken()).called(1);
      },
    );

    test('clears the token even when logout fails', () async {
      useReply((options, body) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        );
      });

      await build().signOut();

      verify(() => persistence.clearSessionToken()).called(1);
    });
  });
}

/// Answers `/api/v1/me` when the test says so.
class _AsyncAdapter implements HttpClientAdapter {
  _AsyncAdapter(this._answer, this._reply);

  final Future<void> _answer;
  final ResponseBody Function(RequestOptions options) _reply;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    await _answer;
    return _reply(options);
  }

  @override
  void close({bool force = false}) {}
}

String _digest(String token) => sha256.convert(utf8.encode(token)).toString();
