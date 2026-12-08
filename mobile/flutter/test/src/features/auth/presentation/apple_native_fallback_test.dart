import 'dart:convert';
import 'dart:typed_data';

import 'package:apparule/src/features/auth/data/auth_repository_api.dart';
import 'package:apparule/src/features/auth/data/native_apple_sign_in.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/in_memory_persistence.dart';

// The whole app on an iPhone whose native Apple sign-in cannot finish: the
// person taps Continue with Apple, the browser handoff runs, and the signed-in
// app opens with no error on the Welcome screen (flows/auth.md, Sign in with
// Apple).

class _Adapter implements HttpClientAdapter {
  _Adapter(this.reply);

  final ResponseBody Function(String path) reply;
  final List<String> paths = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (requestStream != null) await requestStream.drain<void>();
    paths.add(options.path);
    return reply(options.path);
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

class _Sheet implements NativeAppleSignIn {
  _Sheet(this.failure);

  final Exception? failure;
  int uses = 0;

  @override
  Future<bool> available() async => true;

  @override
  Future<NativeAppleCredential> signIn(String nonce) async {
    uses++;
    final f = failure;
    if (f != null) throw f;
    return const NativeAppleCredential(
      identityToken: 'id.token.jwt',
      authorizationCode: 'code-1',
    );
  }
}

const _startPath = '/api/v1/auth/sso/apple/native/start';
const _finishPath = '/api/v1/auth/sso/apple/native';

void main() {
  final unauthenticated = _json(401, {
    'error': {
      'code': 'unauthenticated',
      'message': 'Sign in to continue',
      'details': <String, Object>{},
    },
  });
  ResponseBody started() =>
      _json(200, {'state': 'state-1', 'nonce': 'nonce-1', 'expires_in': 600});

  for (final (name, start, finish, failure) in [
    ('the API has no native route yet', () => unauthenticated, started, null),
    (
      'the key cannot redeem the code',
      started,
      () => _json(401, {
        'error': {'code': 'sso_failed'},
      }),
      null,
    ),
    (
      'the build has no capability',
      started,
      started,
      PlatformException(code: 'unknown'),
    ),
  ]) {
    testWidgets('when $name, Apple signs in through the browser', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final adapter = _Adapter(
          (path) => switch (path) {
            _startPath => start(),
            _finishPath => finish(),
            '/api/v1/auth/sso/exchange' => _json(200, {
              'access_token': 'tok-web',
            }),
            '/api/v1/me' => _json(200, {
              'id': 'acct-1',
              'email': 'ada@example.com',
              'display_name': 'Ada',
            }),
            _ => _json(404, {}),
          },
        );
        final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'))
          ..httpClientAdapter = adapter;
        final persistence = InMemoryPersistenceService();
        final sheet = _Sheet(failure);
        final browser = <String>[];
        await pumpBootedApp(
          tester,
          reducedMotion: true,
          persistenceService: persistence,
          authRepository: AuthRepositoryApi(
            dio: dio,
            persistenceService: persistence,
            nativeApple: sheet,
            webAuthenticate:
                ({required url, required callbackUrlScheme}) async {
                  browser.add(url);
                  return 'apparule://app/auth/callback?handoff=h-1';
                },
          ),
        );
        expect(find.byType(SignInScreen), findsOneWidget);

        await tester.tap(find.text('Continue with Apple'));
        await tester.pumpAndSettle();

        expect(adapter.paths.first, _startPath);
        expect(Uri.parse(browser.single).path, '/api/v1/auth/sso/apple');
        expect(persistence.sessionToken, 'tok-web');
        expect(find.byType(SignInScreen), findsNothing);
        expect(
          find.text('Something went wrong signing you in. Try again.'),
          findsNothing,
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
