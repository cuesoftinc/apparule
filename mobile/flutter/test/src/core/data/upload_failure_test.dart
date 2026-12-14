import 'package:apparule/src/core/data/upload_failure.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

DioException _answer(int status, [Object? body]) {
  final options = RequestOptions(path: '/uploads');
  return DioException(
    requestOptions: options,
    response: Response<Object?>(
      requestOptions: options,
      statusCode: status,
      data: body,
    ),
  );
}

Map<String, Object?> _envelope(String code, [Map<String, Object?>? details]) =>
    <String, Object?>{
      'error': <String, Object?>{
        'code': code,
        'message': 'm',
        'details': ?details,
      },
    };

void main() {
  test('each refusal reads as its own kind, and a starting gate waits', () {
    UploadFailureKind kind(DioException e) => uploadFailureOf(e).kind;

    // Cloud Run refusing to start an instance (quota, cold start): no
    // envelope, so the gate is still starting, never "paused".
    expect(
      kind(_answer(429, '<html>Rate exceeded</html>')),
      UploadFailureKind.starting,
    );
    expect(kind(_answer(503)), UploadFailureKind.starting);
    expect(
      kind(
        _answer(
          503,
          _envelope('service_unavailable', <String, Object?>{
            'reason': 'moderation_unavailable',
          }),
        ),
      ),
      UploadFailureKind.starting,
    );
    expect(
      kind(_answer(429, _envelope('rate_limited'))),
      UploadFailureKind.busy,
    );
    expect(
      kind(_answer(429, _envelope('uploads_paused'))),
      UploadFailureKind.paused,
    );

    expect(gateStartingAnswer(_answer(429)), isTrue);
    expect(
      gateStartingAnswer(_answer(429, _envelope('rate_limited'))),
      isFalse,
    );
  });

  test('a try the gateway holds says the check is starting', () async {
    var starting = 0;
    await throughColdStart(
      (progressed) async {
        for (var i = 0; i < 3; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          progressed();
        }
        await Future<void>.delayed(const Duration(milliseconds: 150));
      },
      () => starting++,
      wait: const Duration(seconds: 5),
      retry: Duration.zero,
      holdLine: const Duration(milliseconds: 80),
    );
    expect(starting, 1);
  });
}
