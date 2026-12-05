import 'dart:convert';
import 'dart:typed_data';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/recording_dio.dart';

Map<String, Object?> _error(String code, [Map<String, Object?>? details]) =>
    <String, Object?>{
      'error': <String, Object?>{
        'code': code,
        'message': 'Refused: $code',
        'details': details ?? <String, Object?>{},
      },
    };

void main() {
  Future<Object> failWith(int status, Object body, {String? retryAfter}) async {
    final rig = RecordingDio(
      (options, _) => ResponseBody.fromString(
        jsonEncode(body),
        status,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          'retry-after': <String>[?retryAfter],
        },
      ),
    );
    try {
      await mapApiErrors(() => rig.dio.get<void>('/api/v1/x'));
    } on Object catch (error) {
      return error;
    }
    fail('no error thrown');
  }

  test('a 404 becomes a not-found the screens already read', () async {
    final error = await failWith(404, _error('not_found'));
    expect(error, isA<NotFoundError>());
    expect(isNotFound(error), isTrue);
  });

  test('a 403 becomes no-access with the reason the API names', () async {
    final error = await failWith(
      403,
      _error('forbidden', <String, Object?>{'reason': 'age_band'}),
    );
    expect(error, isA<NoAccessError>());
    expect((error as NoAccessError).reason, 'age_band');
    expect(isNoAccess(error), isTrue);
  });

  test('a 429 becomes rate-limited with the Retry-After seconds', () async {
    final error = await failWith(429, _error('rate_limited'), retryAfter: '12');
    expect(error, isA<RateLimitedError>());
    expect((error as RateLimitedError).retryAfter, const Duration(seconds: 12));
    expect(isRateLimited(error), isTrue);
  });

  test('any other status keeps its code', () async {
    final error = await failWith(409, _error('messaging_unavailable'));
    expect(error, isA<ApiFailure>());
    expect((error as ApiFailure).status, 409);
    expect(error.code, 'messaging_unavailable');
    expect(apiErrorCode(error), 'messaging_unavailable');
  });

  test('a dropped connection passes through untouched', () async {
    final dio = Dio()..httpClientAdapter = _Offline();
    await expectLater(
      mapApiErrors(() => dio.get<void>('http://localhost:1/x')),
      throwsA(isA<DioException>()),
    );
  });

  test('fetchAll follows next_cursor and stops at the last page', () async {
    final rig = RecordingDio((options, _) {
      final cursor = options.queryParameters['cursor'];
      return jsonReply(200, <String, Object?>{
        'items': <Object?>[
          <String, Object?>{'n': cursor ?? 'first'},
        ],
        'next_cursor': cursor == null ? 'c2' : null,
      });
    });
    final items = await fetchAll(rig.dio, '/api/v1/things');
    expect(items.map((i) => i['n']), <Object?>['first', 'c2']);
    expect(rig.requests, hasLength(2));
    expect(rig.requests.last.options.queryParameters['cursor'], 'c2');
  });

  test('fetchAll stops at maxPages even when cursors continue', () async {
    final rig = RecordingDio(
      (options, _) => jsonReply(200, <String, Object?>{
        'items': <Object?>[<String, Object?>{}],
        'next_cursor': 'again',
      }),
    );
    final items = await fetchAll(rig.dio, '/api/v1/things', maxPages: 3);
    expect(items, hasLength(3));
  });
}

class _Offline implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => throw DioException.connectionError(
    requestOptions: options,
    reason: 'offline',
  );

  @override
  void close({bool force = false}) {}
}
