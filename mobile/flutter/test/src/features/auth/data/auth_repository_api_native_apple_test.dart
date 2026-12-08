import 'dart:convert';

import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/features/auth/data/auth_repository_api.dart';
import 'package:apparule/src/features/auth/data/native_apple_sign_in.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

// Native Sign in with Apple at the repository seam: the system sheet is a
// fake, the API a recording Dio adapter (mobile-implementation.md §8).

class _MockPersistenceService extends Mock implements PersistenceService {}

class _Adapter implements HttpClientAdapter {
  _Adapter(this._reply);

  final ResponseBody Function(RequestOptions options) _reply;
  final List<({String path, String body})> requests = [];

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
    requests.add((path: options.path, body: utf8.decode(bytes)));
    return _reply(options);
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
  _Sheet({this.isAvailable = true});

  final bool isAvailable;
  final List<String> nonces = [];
  Exception? failure;
  NativeAppleCredential credential = const NativeAppleCredential(
    identityToken: 'id.token.jwt',
    authorizationCode: 'code-1',
    givenName: 'Ada',
    familyName: 'Lovelace',
  );

  @override
  Future<bool> available() async => isAvailable;

  @override
  Future<NativeAppleCredential> signIn(String nonce) async {
    nonces.add(nonce);
    final f = failure;
    if (f != null) throw f;
    return credential;
  }
}

const _startPath = '/api/v1/auth/sso/apple/native/start';
const _finishPath = '/api/v1/auth/sso/apple/native';

void main() {
  late _MockPersistenceService persistence;
  late Dio dio;
  late _Adapter adapter;
  late _Sheet sheet;
  late List<String> browserUrls;
  late ResponseBody Function() startReply;
  late ResponseBody Function() finishReply;

  AuthRepositoryApi build() => AuthRepositoryApi(
    dio: dio,
    persistenceService: persistence,
    nativeApple: sheet,
    webAuthenticate: ({required url, required callbackUrlScheme}) async {
      browserUrls.add(url);
      return 'apparule://app/auth/callback?handoff=h-1';
    },
  );

  setUp(() {
    persistence = _MockPersistenceService();
    when(() => persistence.writeSessionToken(any())).thenAnswer((_) async {});
    when(() => persistence.clearSessionToken()).thenAnswer((_) async {});
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
    sheet = _Sheet();
    browserUrls = [];
    startReply = () =>
        _json(200, {'state': 'state-1', 'nonce': 'nonce-1', 'expires_in': 600});
    finishReply = () =>
        _json(200, {'access_token': 'tok-1', 'expires_in': 900});
    adapter = _Adapter(
      (options) => switch (options.path) {
        _startPath => startReply(),
        _finishPath => finishReply(),
        '/api/v1/auth/sso/exchange' => _json(200, {'access_token': 'tok-web'}),
        '/api/v1/me' => _json(200, {'id': 'acct-1', 'email': 'a@example.com'}),
        _ => _json(404, {}),
      },
    );
    dio.httpClientAdapter = adapter;
  });

  Matcher failsWith(AuthErrorCode code) =>
      throwsA(isA<AuthException>().having((e) => e.code, 'code', code));

  test('the sheet signs the start nonce and the API gets its token', () async {
    final session = await build().signInWithApple();

    expect(session.uid, 'acct-1');
    expect(sheet.nonces, ['nonce-1']);
    expect(browserUrls, isEmpty);
    expect(adapter.requests.map((r) => r.path), [
      _startPath,
      _finishPath,
      '/api/v1/me',
    ]);
    final finish = jsonDecode(adapter.requests[1].body) as Map<String, dynamic>;
    expect(finish, {
      'state': 'state-1',
      'identity_token': 'id.token.jwt',
      'authorization_code': 'code-1',
      'given_name': 'Ada',
      'family_name': 'Lovelace',
    });
    verify(() => persistence.writeSessionToken('tok-1')).called(1);
  });

  test('a later authorization sends no name', () async {
    sheet.credential = const NativeAppleCredential(
      identityToken: 'id.token.jwt',
      authorizationCode: 'code-2',
    );
    await build().signInWithApple();
    final finish = jsonDecode(adapter.requests[1].body) as Map<String, dynamic>;
    expect(finish.containsKey('given_name'), isFalse);
    expect(finish.containsKey('family_name'), isFalse);
  });

  // The deployed API without the native routes sends them through its auth
  // middleware (router.go `root.Handle("/api/v1/", auth(api))`), which
  // answers a signed-out call with this body.
  Map<String, Object> unauthenticated() => {
    'error': {
      'code': 'unauthenticated',
      'message': 'Sign in to continue',
      'details': <String, Object>{},
    },
  };
  ResponseBody Function() refusal(int status, String code) =>
      () => _json(status, {
        'error': {'code': code},
      });
  ResponseBody Function() thrown(DioExceptionType type) =>
      () => throw DioException(
        requestOptions: RequestOptions(),
        type: type,
      );

  Future<void> expectBrowserHandoff({required int sheetUses}) async {
    final session = await build().signInWithApple();
    expect(session.uid, 'acct-1');
    expect(sheet.nonces, hasLength(sheetUses));
    expect(Uri.parse(browserUrls.single).path, '/api/v1/auth/sso/apple');
    verify(() => persistence.writeSessionToken('tok-web')).called(1);
    verifyNever(() => persistence.writeSessionToken('tok-1'));
  }

  for (final (name, reply) in [
    (
      'has no native route yet (401 unauthenticated)',
      () => _json(401, unauthenticated()),
    ),
    ('has no route at all (404)', () => _json(404, {})),
    ('has the path for another method (405)', () => _json(405, {})),
    (
      'answers apple_native_unavailable',
      refusal(503, 'apple_native_unavailable'),
    ),
    ('refuses the start (403 csrf_rejected)', refusal(403, 'csrf_rejected')),
    ('cannot store the state (503)', refusal(503, 'sso_unavailable')),
    ('fails (500)', refusal(500, 'internal')),
    ('answers no state', () => _json(200, {'nonce': 'nonce-1'})),
    ('answers no nonce', () => _json(200, {'state': 'state-1'})),
    ('answers slowly', thrown(DioExceptionType.receiveTimeout)),
  ]) {
    test('a start that $name gets the browser, no error', () async {
      startReply = reply;
      await expectBrowserHandoff(sheetUses: 0);
    });
  }

  for (final (name, reply) in [
    (
      'the key cannot redeem (401 sso_failed)',
      refusal(401, 'sso_failed'),
    ),
    ('the token is refused', refusal(401, 'apple_token_invalid')),
    ('the state expired', refusal(401, 'expired_state')),
    (
      'the server lost the native flow',
      refusal(503, 'apple_native_unavailable'),
    ),
    ('no session could be issued', refusal(503, 'sso_unavailable')),
    ('the server failed', refusal(500, 'internal')),
    ('there is no access token', () => _json(200, {'expires_in': 900})),
    ('the answer is slow', thrown(DioExceptionType.receiveTimeout)),
    ('the request is slow', thrown(DioExceptionType.sendTimeout)),
  ]) {
    test('a code exchange where $name gets the browser, no error', () async {
      finishReply = reply;
      await expectBrowserHandoff(sheetUses: 1);
      expect(adapter.requests.map((r) => r.path).take(2), [
        _startPath,
        _finishPath,
      ]);
    });
  }

  for (final (name, failure) in [
    ('fails (no capability)', PlatformException(code: 'unknown')),
    ('fails', PlatformException(code: 'failed')),
    ('returns nothing', PlatformException(code: 'NO_CREDENTIAL')),
    ('has no handler', MissingPluginException()),
  ]) {
    test('a sheet that $name gets the browser, no error', () async {
      sheet.failure = failure;
      await expectBrowserHandoff(sheetUses: 1);
      expect(adapter.requests.map((r) => r.path), isNot(contains(_finishPath)));
    });
  }

  test('a build without the sheet never asks for a native start', () async {
    sheet = _Sheet(isAvailable: false);
    await build().signInWithApple();
    expect(adapter.requests.map((r) => r.path), isNot(contains(_startPath)));
    expect(browserUrls, hasLength(1));
  });

  test('a closed sheet is canceled and nothing is posted', () async {
    sheet.failure = const NativeAppleCanceled();
    await expectLater(
      build().signInWithApple(),
      failsWith(AuthErrorCode.canceled),
    );
    expect(adapter.requests.map((r) => r.path), [_startPath]);
    expect(browserUrls, isEmpty);
    verifyNever(() => persistence.writeSessionToken(any()));
  });

  test('no network is the offline notice, never the browser', () async {
    startReply = thrown(DioExceptionType.connectionError);
    await expectLater(
      build().signInWithApple(),
      failsWith(AuthErrorCode.network),
    );
    expect(browserUrls, isEmpty);
  });

  test('a start that is rate limited says so', () async {
    startReply = refusal(429, 'rate_limited');
    await expectLater(
      build().signInWithApple(),
      failsWith(AuthErrorCode.rateLimited),
    );
    expect(sheet.nonces, isEmpty);
    expect(browserUrls, isEmpty);
  });

  for (final (status, code, expected) in [
    (409, 'account_conflict', AuthErrorCode.accountConflict),
    (403, 'account_disabled', AuthErrorCode.userDisabled),
  ]) {
    test('a $status $code finish is ${expected.name}', () async {
      finishReply = refusal(status, code);
      await expectLater(build().signInWithApple(), failsWith(expected));
      expect(browserUrls, isEmpty);
      verifyNever(() => persistence.writeSessionToken(any()));
    });
  }

  group('ChannelNativeAppleSignIn', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('test/apple_sign_in');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('passes the nonce and reads the credential', () async {
      Object? args;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'isAvailable') return true;
        args = call.arguments;
        return {
          'identityToken': 't',
          'authorizationCode': 'c',
          'givenName': ' Ada ',
          'familyName': '',
        };
      });
      const native = ChannelNativeAppleSignIn(channel: channel);
      expect(await native.available(), isTrue);
      final credential = await native.signIn('n-1');
      expect(args, {'nonce': 'n-1'});
      expect(credential.identityToken, 't');
      expect(credential.authorizationCode, 'c');
      expect(credential.givenName, 'Ada');
      expect(credential.familyName, isNull);
    });

    test('a closed sheet is NativeAppleCanceled', () async {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => throw PlatformException(code: 'CANCELED'),
      );
      await expectLater(
        const ChannelNativeAppleSignIn(channel: channel).signIn('n'),
        throwsA(isA<NativeAppleCanceled>()),
      );
    });

    test('no handler means not available', () async {
      expect(
        await const ChannelNativeAppleSignIn(channel: channel).available(),
        isFalse,
      );
    });

    test('only iOS gets the sheet', () {
      expect(
        platformNativeAppleSignIn(platform: TargetPlatform.iOS),
        isA<ChannelNativeAppleSignIn>(),
      );
      expect(
        platformNativeAppleSignIn(platform: TargetPlatform.android),
        isA<NoNativeAppleSignIn>(),
      );
    });
  });
}
