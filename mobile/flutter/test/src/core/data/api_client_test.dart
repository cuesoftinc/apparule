import 'dart:convert';
import 'dart:typed_data';

import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:apparule/src/features/earnings/domain/earnings_exception.dart';
import 'package:apparule/src/features/measurements/domain/measurement_exception.dart';
import 'package:apparule/src/features/orders/domain/order_exception.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockPersistenceService extends Mock implements PersistenceService {}

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this._reply);

  final ResponseBody Function(RequestOptions options) _reply;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _reply(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(int status, Object body) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

void main() {
  late _MockPersistenceService persistence;
  late ProviderContainer container;

  setUp(() {
    persistence = _MockPersistenceService();
    when(() => persistence.readSessionToken()).thenAnswer((_) async => null);
    when(() => persistence.clearSessionToken()).thenAnswer((_) async {});
    container = ProviderContainer(
      overrides: [persistenceServiceProvider.overrideWithValue(persistence)],
    );
    addTearDown(container.dispose);
  });

  group('apiClient base configuration & auth headers', () {
    test('apiClient provides a single configured Dio', () {
      final dio = container.read(apiClientProvider);
      expect(dio.options.connectTimeout, const Duration(seconds: 10));
      expect(dio.options.receiveTimeout, const Duration(seconds: 20));
      // keepAlive: repeated reads return the same client.
      expect(container.read(apiClientProvider), same(dio));
    });

    test('attaches the stored session token as a Bearer', () async {
      when(() => persistence.readSessionToken())
          .thenAnswer((_) async => 'tok-1');
      final adapter = _MockAdapter((_) => ResponseBody.fromString('', 204));
      final dio = container.read(apiClientProvider)
        ..httpClientAdapter = adapter;

      await dio.get<void>('https://api.example.com/api/v1/me');

      expect(adapter.requests.single.headers['Authorization'], 'Bearer tok-1');
    });

    test('sends no Authorization header without a token', () async {
      when(() => persistence.readSessionToken()).thenAnswer((_) async => null);
      final adapter = _MockAdapter((_) => ResponseBody.fromString('', 204));
      final dio = container.read(apiClientProvider)
        ..httpClientAdapter = adapter;

      await dio.get<void>('https://api.example.com/api/v1/me');

      expect(adapter.requests.single.headers, isNot(contains('Authorization')));
    });
  });

  group('401 unauthenticated handling', () {
    test('401 clears the stored token and calls onUnauthorized callback',
        () async {
      var unauthorizedCalled = false;
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
      dio.interceptors.add(
        ApparuleApiInterceptor(
          persistence: persistence,
          onUnauthorized: () => unauthorizedCalled = true,
        ),
      );
      dio.httpClientAdapter = _MockAdapter(
        (_) => _jsonResponse(401, {
          'error': {
            'code': 'unauthenticated',
            'message': 'Token expired',
          },
        }),
      );

      try {
        await dio.get<void>('/api/v1/me');
        fail('Should throw DioException');
      } on DioException catch (e) {
        expect(e.response?.statusCode, 401);
      }

      verify(() => persistence.clearSessionToken()).called(1);
      expect(unauthorizedCalled, isTrue);
    });
  });

  group('error envelope mapping to typed domain exceptions', () {
    late Dio testDio;

    setUp(() {
      testDio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
      testDio.interceptors.add(
        ApparuleApiInterceptor(persistence: persistence),
      );
    });

    void stubResponse(int status, Map<String, dynamic> errorBody) {
      testDio.httpClientAdapter = _MockAdapter(
        (_) => _jsonResponse(status, errorBody),
      );
    }

    test('maps QC fail codes to CaptureQcException (front by default)',
        () async {
      stubResponse(422, {
        'error': {
          'code': 'not_frontal',
          'message': 'Face camera directly',
        },
      });

      try {
        await testDio.get<void>('/test');
        fail('Expected DioException');
      } on DioException catch (e) {
        expect(e.error, isA<CaptureQcException>());
        final qc = e.error! as CaptureQcException;
        expect(qc.code, 'not_frontal');
        expect(qc.pose, CapturePose.front);
        expect(e.typedError, same(qc));
      }
    });

    test('maps not_side_profile to CaptureQcException with side pose',
        () async {
      stubResponse(422, {
        'error': {
          'code': 'not_side_profile',
          'message': 'Turn sideways',
        },
      });

      try {
        await testDio.get<void>('/test');
        fail('Expected DioException');
      } on DioException catch (e) {
        expect(e.error, isA<CaptureQcException>());
        final qc = e.error! as CaptureQcException;
        expect(qc.code, 'not_side_profile');
        expect(qc.pose, CapturePose.side);
      }
    });

    test('extracts pose from details for QC errors', () async {
      stubResponse(422, {
        'error': {
          'code': 'poor_lighting',
          'message': 'Too dark',
          'details': {'pose': 'side'},
        },
      });

      try {
        await testDio.get<void>('/test');
        fail('Expected DioException');
      } on DioException catch (e) {
        final qc = e.error! as CaptureQcException;
        expect(qc.code, 'poor_lighting');
        expect(qc.pose, CapturePose.side);
      }
    });

    test('maps order errors to OrderException', () async {
      stubResponse(409, {
        'error': {
          'code': 'duplicate_request',
          'message': 'Duplicate open request',
        },
      });

      try {
        await testDio.post<void>('/test');
        fail('Expected DioException');
      } on DioException catch (e) {
        expect(e.error, isA<OrderException>());
        final err = e.error! as OrderException;
        expect(err.code, OrderErrorCode.duplicateRequest);
        expect(err.message, 'Duplicate open request');
      }
    });

    test('maps snapshot_invalid to OrderException', () async {
      stubResponse(422, {
        'error': {
          'code': 'snapshot_invalid',
          'message': 'Session expired',
        },
      });

      try {
        await testDio.post<void>('/test');
        fail('Expected DioException');
      } on DioException catch (e) {
        final err = e.error! as OrderException;
        expect(err.code, OrderErrorCode.snapshotInvalid);
      }
    });

    test('maps earnings errors to EarningsException', () async {
      stubResponse(403, {
        'error': {
          'code': 'designer_profile_required',
          'message': 'Become a designer first',
        },
      });

      try {
        await testDio.get<void>('/test');
        fail('Expected DioException');
      } on DioException catch (e) {
        expect(e.error, isA<EarningsException>());
        final err = e.error! as EarningsException;
        expect(err.code, EarningsErrorCode.designerProfileRequired);
      }
    });

    test('maps bank_resolution_failed to EarningsException', () async {
      stubResponse(422, {
        'error': {
          'code': 'bank_resolution_failed',
          'message': 'Could not resolve bank account',
        },
      });

      try {
        await testDio.post<void>('/test');
        fail('Expected DioException');
      } on DioException catch (e) {
        final err = e.error! as EarningsException;
        expect(err.code, EarningsErrorCode.bankResolutionFailed);
      }
    });

    test('maps auth errors to AuthException', () async {
      stubResponse(403, {
        'error': {
          'code': 'account_disabled',
          'message': 'This account has been disabled',
        },
      });

      try {
        await testDio.get<void>('/test');
        fail('Expected DioException');
      } on DioException catch (e) {
        expect(e.error, isA<AuthException>());
        final err = e.error! as AuthException;
        expect(err.code, AuthErrorCode.userDisabled);
      }
    });

    test('maps unknown error codes to fallback ApiException', () async {
      stubResponse(429, {
        'error': {
          'code': 'rate_limited',
          'message': 'Too many requests',
          'details': {'retry_after': 30},
        },
      });

      try {
        await testDio.get<void>('/test');
        fail('Expected DioException');
      } on DioException catch (e) {
        expect(e.error, isA<ApiException>());
        final err = e.error! as ApiException;
        expect(err.code, 'rate_limited');
        expect(err.statusCode, 429);
        expect(err.details?['retry_after'], 30);
      }
    });
  });

  group('cursor pagination helpers', () {
    test('Page.fromJson parses items and next_cursor', () {
      final pageWithMore = Page<String>.fromJson(
        {
          'items': ['outfit-1', 'outfit-2'],
          'next_cursor': 'cur-abc',
        },
        (item) => item as String,
      );
      expect(pageWithMore.items, ['outfit-1', 'outfit-2']);
      expect(pageWithMore.nextCursor, 'cur-abc');
      expect(pageWithMore.hasMore, isTrue);

      final finalPage = Page<String>.fromJson(
        {
          'items': ['outfit-3'],
          'next_cursor': null,
        },
        (item) => item as String,
      );
      expect(finalPage.items, ['outfit-3']);
      expect(finalPage.nextCursor, isNull);
      expect(finalPage.hasMore, isFalse);
    });

    test('fetchAllPages follows next_cursor until null', () async {
      final pages = <String?, Page<int>>{
        null: const Page(items: [1, 2], nextCursor: 'c1'),
        'c1': const Page(items: [3, 4], nextCursor: 'c2'),
        'c2': const Page(items: [5]),
      };

      final items = await fetchAllPages<int>(
        fetchPage: (cursor) async => pages[cursor]!,
      );

      expect(items, [1, 2, 3, 4, 5]);
    });

    test('fetchAllPages respects maxPages limit', () async {
      final pages = <String?, Page<int>>{
        null: const Page(items: [1, 2], nextCursor: 'c1'),
        'c1': const Page(items: [3, 4], nextCursor: 'c2'),
        'c2': const Page(items: [5]),
      };

      final items = await fetchAllPages<int>(
        fetchPage: (cursor) async => pages[cursor]!,
        maxPages: 2,
      );

      expect(items, [1, 2, 3, 4]);
    });

    test('followPages stream yields pages in order', () async {
      final pages = <String?, Page<String>>{
        null: const Page(items: ['a'], nextCursor: 'cur1'),
        'cur1': const Page(items: ['b']),
      };

      final streamResult = await followPages<String>(
        fetchPage: (cursor) async => pages[cursor]!,
      ).toList();

      expect(streamResult, hasLength(2));
      expect(streamResult[0].items, ['a']);
      expect(streamResult[1].items, ['b']);
    });

    test('fetchApiPage sends cursor and limit query parameters to Dio',
        () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
      final adapter = _MockAdapter(
        (_) => _jsonResponse(200, {
          'items': ['post-1', 'post-2'],
          'next_cursor': 'next-1',
        }),
      );
      dio.httpClientAdapter = adapter;

      final page = await fetchApiPage<String>(
        dio,
        '/api/v1/feed',
        cursor: 'prev-cursor',
        limit: 10,
        itemFromJson: (json) => json as String,
      );

      expect(page.items, ['post-1', 'post-2']);
      expect(page.nextCursor, 'next-1');
      expect(adapter.requests.single.queryParameters['cursor'], 'prev-cursor');
      expect(adapter.requests.single.queryParameters['limit'], 10);
    });
  });
}
