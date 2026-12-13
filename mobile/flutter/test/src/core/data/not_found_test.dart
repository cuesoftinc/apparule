import 'package:apparule/src/core/data/not_found.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

DioException _status(int code) {
  final options = RequestOptions(path: '/api/v1/missing');
  return DioException(
    requestOptions: options,
    response: Response<void>(requestOptions: options, statusCode: code),
    type: DioExceptionType.badResponse,
  );
}

void main() {
  test('an API 404 and a repository miss are not-found', () {
    expect(isNotFound(_status(404)), isTrue);
    expect(isNotFound(NotFoundError('Profile not found: x')), isTrue);
  });

  test('every other failure is not not-found', () {
    expect(isNotFound(_status(500)), isFalse);
    expect(isNotFound(_status(403)), isFalse);
    expect(isNotFound(DioException(requestOptions: RequestOptions())), isFalse);
    expect(isNotFound(StateError('offline')), isFalse);
  });
}
