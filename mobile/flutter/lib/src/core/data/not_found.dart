import 'package:dio/dio.dart';

/// A record the repository cannot find: the fakes' miss, shaped like the
/// API's 404.
class NotFoundError extends StateError {
  NotFoundError(super.message);
}

/// True when [error] says the thing asked for does not exist: an API 404 or
/// a repository miss.
bool isNotFound(Object error) =>
    error is NotFoundError ||
    (error is DioException && error.response?.statusCode == 404);
