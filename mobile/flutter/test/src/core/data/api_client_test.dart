import 'dart:convert';
import 'dart:typed_data';

import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/core/data/parent_consent_refusals.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/data/session_ended.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockPersistenceService extends Mock implements PersistenceService {}

class _CapturingAdapter implements HttpClientAdapter {
  _CapturingAdapter([this.reply]);

  final ResponseBody Function()? reply;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return reply?.call() ?? ResponseBody.fromString('', 204);
  }

  @override
  void close({bool force = false}) {}
}

class _FailsThenAnswers implements HttpClientAdapter {
  _FailsThenAnswers(this.failures);

  int failures;
  final DioExceptionType type = DioExceptionType.connectionError;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    if (failures > 0) {
      failures--;
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      );
    }
    return ResponseBody.fromString('{}', 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _MockPersistenceService persistence;
  late ProviderContainer container;

  setUp(() {
    persistence = _MockPersistenceService();
    when(() => persistence.readLanguage()).thenAnswer((_) async => null);
    container = ProviderContainer(
      overrides: [persistenceServiceProvider.overrideWithValue(persistence)],
    );
    addTearDown(container.dispose);
  });

  test('apiClient provides a single configured Dio', () {
    final dio = container.read(apiClientProvider);
    expect(dio.options.connectTimeout, const Duration(seconds: 10));
    expect(dio.options.receiveTimeout, const Duration(seconds: 20));
    // keepAlive: repeated reads return the same client.
    expect(container.read(apiClientProvider), same(dio));
  });

  test('attaches the stored session token as a Bearer', () async {
    when(() => persistence.readSessionToken()).thenAnswer((_) async => 'tok-1');
    final adapter = _CapturingAdapter();
    final dio = container.read(apiClientProvider)..httpClientAdapter = adapter;

    await dio.get<void>('https://api.example.com/api/v1/me');

    expect(adapter.requests.single.headers['Authorization'], 'Bearer tok-1');
  });

  test('names the language the person picked, else the device\'s', () async {
    when(() => persistence.readSessionToken()).thenAnswer((_) async => null);
    final adapter = _CapturingAdapter();
    final dio = container.read(apiClientProvider)..httpClientAdapter = adapter;

    // No pick: the device's language, which the test device has as English.
    await dio.get<void>('https://api.example.com/api/v1/me');
    expect(adapter.requests.last.headers['Accept-Language'], 'en');

    when(() => persistence.readLanguage()).thenAnswer((_) async => 'ar');
    await dio.get<void>('https://api.example.com/api/v1/me');
    expect(adapter.requests.last.headers['Accept-Language'], 'ar');

    // A stored value the app does not have is never sent.
    when(() => persistence.readLanguage()).thenAnswer((_) async => 'de');
    await dio.get<void>('https://api.example.com/api/v1/me');
    expect(adapter.requests.last.headers['Accept-Language'], 'en');
  });

  test('a read that cannot connect is sent once more', () async {
    when(() => persistence.readSessionToken()).thenAnswer((_) async => 'tok-1');
    final adapter = _FailsThenAnswers(1);
    final dio = container.read(apiClientProvider)..httpClientAdapter = adapter;

    final response = await dio.get<Object>('https://api.example.com/api/v1/me');

    expect(response.statusCode, 200);
    expect(adapter.calls, 2);
  });

  test('a read that cannot connect twice fails after the one retry', () async {
    when(() => persistence.readSessionToken()).thenAnswer((_) async => 'tok-1');
    final adapter = _FailsThenAnswers(5);
    final dio = container.read(apiClientProvider)..httpClientAdapter = adapter;

    await expectLater(
      dio.get<Object>('https://api.example.com/api/v1/me'),
      throwsA(isA<DioException>()),
    );
    expect(adapter.calls, 2);
  });

  test('a write is never sent twice', () async {
    when(() => persistence.readSessionToken()).thenAnswer((_) async => 'tok-1');
    final adapter = _FailsThenAnswers(5);
    final dio = container.read(apiClientProvider)..httpClientAdapter = adapter;

    await expectLater(
      dio.post<Object>('https://api.example.com/api/v1/me/devices'),
      throwsA(isA<DioException>()),
    );
    expect(adapter.calls, 1);
  });

  test('sends no Authorization header without a token', () async {
    when(() => persistence.readSessionToken()).thenAnswer((_) async => null);
    final adapter = _CapturingAdapter();
    final dio = container.read(apiClientProvider)..httpClientAdapter = adapter;

    await dio.get<void>('https://api.example.com/api/v1/me');

    expect(adapter.requests.single.headers, isNot(contains('Authorization')));
  });

  ResponseBody refusal(int status, String reason) => ResponseBody.fromString(
    jsonEncode(<String, Object?>{
      'error': <String, Object?>{
        'code': 'forbidden',
        'message': 'no',
        'details': <String, Object?>{'reason': reason},
      },
    }),
    status,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>[Headers.jsonContentType],
    },
  );

  test('counts a refusal for an account that waits for its parent', () async {
    when(() => persistence.readSessionToken()).thenAnswer((_) async => 'tok-1');
    final dio = container.read(apiClientProvider)
      ..httpClientAdapter = _CapturingAdapter(
        () => refusal(403, 'parent_consent_pending'),
      );

    await expectLater(
      dio.post<void>('https://api.example.com/api/v1/posts'),
      throwsA(isA<DioException>()),
    );

    expect(container.read(parentConsentRefusalsProvider), 1);
  });

  test('other refusals are not counted as the parent wait', () async {
    when(() => persistence.readSessionToken()).thenAnswer((_) async => 'tok-1');
    for (final reply in <ResponseBody Function()>[
      () => refusal(403, 'age_band'),
      () => refusal(422, 'parent_consent_pending'),
      () => ResponseBody.fromString('', 500),
    ]) {
      final dio = container.read(apiClientProvider)
        ..httpClientAdapter = _CapturingAdapter(reply);
      await expectLater(
        dio.post<void>('https://api.example.com/api/v1/posts'),
        throwsA(isA<DioException>()),
      );
    }

    expect(container.read(parentConsentRefusalsProvider), 0);
  });

  group('a session the API ended', () {
    ResponseBody unauthorized(String code) => ResponseBody.fromString(
      jsonEncode(<String, Object?>{
        'error': <String, Object?>{'code': code, 'message': 'no'},
      }),
      401,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );

    setUp(() {
      when(() => persistence.clearSessionToken()).thenAnswer((_) async {});
    });

    for (final code in <String>['token_expired', 'unauthenticated']) {
      test(
        'a 401 $code clears the token and counts the ended session',
        () async {
          when(
            () => persistence.readSessionToken(),
          ).thenAnswer((_) async => 'tok-1');
          final dio = container.read(apiClientProvider)
            ..httpClientAdapter = _CapturingAdapter(() => unauthorized(code));

          await expectLater(
            dio.get<void>('https://api.example.com/api/v1/me'),
            throwsA(isA<DioException>()),
          );

          verify(() => persistence.clearSessionToken()).called(1);
          expect(container.read(sessionEndedProvider), 1);
        },
      );
    }

    test('other 401s and other codes leave the session alone', () async {
      when(
        () => persistence.readSessionToken(),
      ).thenAnswer((_) async => 'tok-1');
      for (final reply in <ResponseBody Function()>[
        () => unauthorized('code_invalid'),
        () => unauthorized('handoff_invalid'),
        () => ResponseBody.fromString('', 401),
        () => refusal(403, 'age_band'),
      ]) {
        final dio = container.read(apiClientProvider)
          ..httpClientAdapter = _CapturingAdapter(reply);
        await expectLater(
          dio.get<void>('https://api.example.com/api/v1/me'),
          throwsA(isA<DioException>()),
        );
      }

      verifyNever(() => persistence.clearSessionToken());
      expect(container.read(sessionEndedProvider), 0);
    });

    test('a request that carried no token ends no session', () async {
      when(() => persistence.readSessionToken()).thenAnswer((_) async => null);
      final dio = container.read(apiClientProvider)
        ..httpClientAdapter = _CapturingAdapter(
          () => unauthorized('unauthenticated'),
        );

      await expectLater(
        dio.get<void>('https://api.example.com/api/v1/me'),
        throwsA(isA<DioException>()),
      );

      verifyNever(() => persistence.clearSessionToken());
      expect(container.read(sessionEndedProvider), 0);
    });

    test('a late 401 for an old token leaves a newer sign-in alone', () async {
      final tokens = <String?>['old', 'new'];
      when(
        () => persistence.readSessionToken(),
      ).thenAnswer((_) async => tokens.removeAt(0));
      final dio = container.read(apiClientProvider)
        ..httpClientAdapter = _CapturingAdapter(
          () => unauthorized('token_expired'),
        );

      await expectLater(
        dio.get<void>('https://api.example.com/api/v1/me'),
        throwsA(isA<DioException>()),
      );

      verifyNever(() => persistence.clearSessionToken());
      expect(container.read(sessionEndedProvider), 0);
    });
  });
}
