import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/upload_failure.dart';
import 'package:apparule/src/features/ads/presentation/ads_create_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// The error the creative slot gets for an answer, mapped as the app maps it.
Future<Object> failure(
  int status,
  String code,
  String message, {
  Map<String, Object?> details = const <String, Object?>{},
}) async {
  final options = RequestOptions(path: '/api/v1/uploads');
  try {
    await mapApiErrors<void>(
      () => throw DioException(
        requestOptions: options,
        response: Response<Object?>(
          requestOptions: options,
          statusCode: status,
          data: <String, Object?>{
            'error': <String, Object?>{
              'code': code,
              'message': message,
              'details': details,
            },
          },
        ),
      ),
    );
  } on Object catch (error) {
    return error;
  }
  throw StateError('no failure');
}

void main() {
  const unusable = 'That photo could not be used. Pick another.';

  test('a photo the gate refused gets the gate sentence', () async {
    final error = await failure(
      422,
      'refused_unsafe',
      'This photo can’t be posted here.',
      details: <String, Object?>{'index': 0},
    );
    expect(creativeUploadError(error), 'This photo can’t be posted here.');
  });

  test('a refusal read back from the batch says the photo is unusable', () {
    expect(
      creativeUploadError(
        UploadFailure(UploadFailureKind.refused, status: 422, code: 'refused'),
      ),
      unusable,
    );
  });

  test('a cold or down safety check never blames the photo', () async {
    final error = await failure(
      503,
      'service_unavailable',
      'Uploads are temporarily unavailable; try again shortly',
      details: <String, Object?>{'reason': 'moderation_unavailable'},
    );
    final copy = creativeUploadError(error);
    expect(copy, isNot(unusable));
    expect(copy, contains('safety check'));
  });

  test(
    'a pause and a limit give the API sentence that names the wait',
    () async {
      const paused =
          'Several of your uploads were turned away, so uploads are paused for '
          'now. Try again in 42 minutes.';
      expect(
        creativeUploadError(await failure(429, 'uploads_paused', paused)),
        paused,
      );
      expect(
        creativeUploadError(
          await failure(
            429,
            'rate_limited',
            'Too many requests; try again shortly',
          ),
        ),
        'Too many requests; try again shortly',
      );
    },
  );

  test('uploads switched off says so', () async {
    final error = await failure(
      503,
      'capability_unavailable',
      'Photo uploads are off',
      details: <String, Object?>{'capability': 'uploads_images'},
    );
    expect(creativeUploadError(error), 'Photo uploads aren’t available yet.');
  });

  test('a lost connection says so, not that the photo is unusable', () {
    final error = DioException(
      requestOptions: RequestOptions(path: '/api/v1/uploads'),
      type: DioExceptionType.connectionError,
    );
    expect(creativeUploadError(error), contains('connection'));
    expect(creativeUploadError(StateError('x')), isNot(unusable));
  });
}
