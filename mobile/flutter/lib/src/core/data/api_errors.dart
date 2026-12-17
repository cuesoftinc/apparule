import 'package:apparule/src/core/data/not_found.dart';
import 'package:dio/dio.dart';

/// The API refused the caller: a 403, with the API's `details.reason` when it
/// names one (`age_band`, `designer_required`).
class NoAccessError extends StateError {
  NoAccessError(super.message, {this.reason});

  final String? reason;
}

/// The API asked the caller to slow down: a 429, with the `Retry-After`
/// seconds when it sends them and the API's `details.reason` when it names
/// one (`parent_consent_daily_limit`).
class RateLimitedError extends StateError {
  RateLimitedError(
    super.message, {
    this.retryAfter,
    this.reason,
    this.code,
    this.details,
  });

  final Duration? retryAfter;
  final String? reason;

  /// The API's `error.details`, when it sends them (`limit` and `reset_at`
  /// on a refused Try On picture).
  final Map<String, Object?>? details;

  /// The API's `error.code` (`rate_limited`, `uploads_paused`); null when
  /// the 429 came from the platform with no error envelope.
  final String? code;
}

/// Any other API refusal: the status and the stable `error.code`.
class ApiFailure extends StateError {
  ApiFailure(super.message, {required this.status, this.code, this.details});

  final int status;
  final String? code;

  /// The API's `error.details`, when it sends them (`next` on a `no_person`).
  final Map<String, Object?>? details;
}

/// True when [error] is a 403 from the API.
bool isNoAccess(Object error) =>
    error is NoAccessError ||
    (error is DioException && error.response?.statusCode == 403);

/// True when [error] is a 429 from the API.
bool isRateLimited(Object error) =>
    error is RateLimitedError ||
    (error is DioException && error.response?.statusCode == 429);

/// The API's `error.code` of [error], when it carries one.
String? apiErrorCode(Object error) => switch (error) {
  ApiFailure(:final code) => code,
  DioException(:final response) => _codeOf(response?.data),
  _ => null,
};

String? _codeOf(Object? body) {
  if (body is Map && body['error'] is Map) {
    final code = (body['error'] as Map)['code'];
    return code is String ? code : null;
  }
  return null;
}

/// Runs [call] and turns an API refusal into the typed error screens read:
/// 404 into [NotFoundError], 403 into [NoAccessError], 429 into
/// [RateLimitedError], any other status into [ApiFailure]. Errors with no
/// response (offline, timeout) pass through unchanged.
Future<T> mapApiErrors<T>(Future<T> Function() call) async {
  try {
    return await call();
  } on DioException catch (error) {
    final response = error.response;
    if (response == null) rethrow;
    final status = response.statusCode ?? 0;
    final body = response.data;
    final code = _codeOf(body);
    final message = body is Map && body['error'] is Map
        ? ((body['error'] as Map)['message'] as String? ?? 'HTTP $status')
        : 'HTTP $status';
    final details = body is Map && body['error'] is Map
        ? (body['error'] as Map)['details']
        : null;
    throw switch (status) {
      404 => NotFoundError(message),
      403 => NoAccessError(
        message,
        reason: details is Map ? details['reason'] as String? : null,
      ),
      429 => RateLimitedError(
        message,
        retryAfter: switch (int.tryParse(
          response.headers.value('retry-after') ?? '',
        )) {
          final seconds? => Duration(seconds: seconds),
          _ => null,
        },
        reason: details is Map ? details['reason'] as String? : null,
        code: code,
        details: details is Map ? details.cast<String, Object?>() : null,
      ),
      _ => ApiFailure(
        message,
        status: status,
        code: code,
        details: details is Map ? details.cast<String, Object?>() : null,
      ),
    };
  }
}
