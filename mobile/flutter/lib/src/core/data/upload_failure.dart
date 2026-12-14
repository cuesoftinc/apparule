import 'dart:async';
import 'dart:io';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:dio/dio.dart';

/// What an upload's failure is (api/uploads, and the ticket call in
/// api/common), mirrored from web `UploadFailureKind`:
///
/// - [refused]: the gate turned the file away; its sentence is shown, no
///   retry.
/// - [paused]: too many refusals or tries; the sentence says when, no retry
///   now.
/// - [unavailable]: ours, for now (the safety check starting, a queue,
///   storage, a timeout); Try Again.
/// - [capability]: this deployment does not take this kind of upload; no
///   retry.
/// - [ticket]: the ticket lapsed; a retry asks for a new one.
/// - [file]: this file can never go (type, size, length, unreadable, bad
///   trim); pick another one.
/// - [offline]: the request never reached us.
/// - [unknown]: anything else; Try Again.
enum UploadFailureKind {
  refused,
  paused,
  unavailable,
  capability,
  ticket,
  file,
  offline,
  unknown,
}

/// Every error code an upload can answer, by kind. The upload_error_codes
/// test reads api/uploads/src and fails the build when the service learns a
/// code this map does not name.
const Map<String, UploadFailureKind> uploadErrorKinds =
    <String, UploadFailureKind>{
      // The gate's verdicts (moderation/verdict.ts) and the batch poll's own
      // `refused` status.
      'refused_not_fashion': UploadFailureKind.refused,
      'refused_unsure': UploadFailureKind.refused,
      'refused_unsafe': UploadFailureKind.refused,
      'refused': UploadFailureKind.refused,
      'uploads_paused': UploadFailureKind.paused,
      'rate_limited': UploadFailureKind.paused,
      'service_unavailable': UploadFailureKind.unavailable,
      'moderation_unavailable': UploadFailureKind.unavailable,
      'backend_unavailable': UploadFailureKind.unavailable,
      'internal': UploadFailureKind.unavailable,
      'timeout': UploadFailureKind.unavailable,
      'capability_unavailable': UploadFailureKind.capability,
      'invalid_ticket': UploadFailureKind.ticket,
      'ticket_expired': UploadFailureKind.ticket,
      'unsupported_type': UploadFailureKind.file,
      'file_too_large': UploadFailureKind.file,
      'video_too_long': UploadFailureKind.file,
      'video_too_large': UploadFailureKind.file,
      'undecodable_image': UploadFailureKind.file,
      'undecodable_video': UploadFailureKind.file,
      'invalid_clip_edit': UploadFailureKind.file,
      'validation_failed': UploadFailureKind.file,
      // The error filter's fallbacks: nothing the person can act on.
      'not_found': UploadFailureKind.unknown,
      'bad_request': UploadFailureKind.unknown,
      'unknown_error': UploadFailureKind.unknown,
    };

/// An upload that failed, read as one of [UploadFailureKind]. It is an
/// [ApiFailure] so code that reads the status or `error.code` keeps working;
/// [status] is 0 when no answer came.
class UploadFailure extends ApiFailure {
  UploadFailure(
    this.kind, {
    String message = '',
    super.status = 0,
    super.code,
    super.details,
  }) : super(message);

  final UploadFailureKind kind;

  /// The server's own sentence, when it sent one.
  String? get serverMessage => message.isEmpty ? null : message;

  /// Whether sending the same file again can work.
  bool get canRetry => switch (kind) {
    UploadFailureKind.unavailable ||
    UploadFailureKind.ticket ||
    UploadFailureKind.offline ||
    UploadFailureKind.unknown => true,
    UploadFailureKind.refused ||
    UploadFailureKind.paused ||
    UploadFailureKind.capability ||
    UploadFailureKind.file => false,
  };

  /// `details.reason` of a 503 (`moderation_unavailable`, ...), when named.
  String? get reason => details?['reason'] as String?;

  @override
  String toString() => 'UploadFailure(${kind.name} $status $code)';
}

/// Reads any error an upload throws as an [UploadFailure]: the error
/// envelope's code first, then the status, and offline only when no answer
/// came because the connection failed.
UploadFailure uploadFailureOf(Object error) {
  switch (error) {
    case UploadFailure():
      return error;
    case DioException(:final response?):
      final body = response.data;
      final envelope = body is Map && body['error'] is Map
          ? body['error'] as Map
          : null;
      final details = envelope?['details'];
      return _classify(
        status: response.statusCode ?? 0,
        code: envelope?['code'] is String ? envelope!['code'] as String : null,
        message: envelope?['message'] is String
            ? envelope!['message'] as String
            : '',
        details: details is Map ? details.cast<String, Object?>() : null,
      );
    case DioException(:final type, :final error):
      return switch (type) {
        DioExceptionType.connectionError => UploadFailure(
          UploadFailureKind.offline,
        ),
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout => UploadFailure(
          UploadFailureKind.unavailable,
          code: 'timeout',
        ),
        DioExceptionType.unknown when error is SocketException => UploadFailure(
          UploadFailureKind.offline,
        ),
        _ => UploadFailure(UploadFailureKind.unknown),
      };
    case RateLimitedError(:final message, :final reason):
      return UploadFailure(
        UploadFailureKind.paused,
        message: message,
        status: 429,
        details: reason == null ? null : <String, Object?>{'reason': reason},
      );
    case NoAccessError(:final message):
      return UploadFailure(
        UploadFailureKind.unknown,
        message: message,
        status: 403,
      );
    case NotFoundError():
      return UploadFailure(
        UploadFailureKind.unknown,
        status: 404,
        code: 'not_found',
      );
    case ApiFailure(:final status, :final code, :final message, :final details):
      return _classify(
        status: status,
        code: code,
        message: message.startsWith('HTTP ') ? '' : message,
        details: details,
      );
    case SocketException():
      return UploadFailure(UploadFailureKind.offline);
    case TimeoutException():
      return UploadFailure(UploadFailureKind.unavailable, code: 'timeout');
    default:
      return UploadFailure(UploadFailureKind.unknown);
  }
}

UploadFailure _classify({
  required int status,
  required String? code,
  required String message,
  required Map<String, Object?>? details,
}) {
  final kind =
      uploadErrorKinds[code] ??
      switch (status) {
        429 => UploadFailureKind.paused,
        401 => UploadFailureKind.ticket,
        413 || 415 || 422 => UploadFailureKind.file,
        >= 500 => UploadFailureKind.unavailable,
        _ => UploadFailureKind.unknown,
      };
  return UploadFailure(
    kind,
    message: message,
    status: status,
    code: code,
    details: details,
  );
}
