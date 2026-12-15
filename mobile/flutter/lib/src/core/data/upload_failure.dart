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
/// - [paused]: several refusals paused the account's uploads; the sentence
///   says when, no retry now.
/// - [busy]: too many uploads in a short time (`rate_limited`); the sentence
///   says when, no retry now.
/// - [starting]: the safety check, or the upload service in front of it, is
///   still starting (it scales to zero); the apps wait and send again, and
///   this stands only once that wait ran out. Try Again.
/// - [unavailable]: ours, for now (a queue, storage, a timeout); Try Again.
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
  busy,
  starting,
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
      'rate_limited': UploadFailureKind.busy,
      'service_unavailable': UploadFailureKind.unavailable,
      'moderation_unavailable': UploadFailureKind.starting,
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
    UploadFailureKind.starting ||
    UploadFailureKind.unavailable ||
    UploadFailureKind.ticket ||
    UploadFailureKind.offline ||
    UploadFailureKind.unknown => true,
    UploadFailureKind.refused ||
    UploadFailureKind.paused ||
    UploadFailureKind.busy ||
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
    case RateLimitedError(:final message, :final reason, :final code):
      return UploadFailure(
        switch (code) {
          'uploads_paused' => UploadFailureKind.paused,
          null => UploadFailureKind.starting,
          _ => UploadFailureKind.busy,
        },
        message: message.startsWith('HTTP ') ? '' : message,
        status: 429,
        code: code,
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
  final kind = gateStarting(status, code, details)
      ? UploadFailureKind.starting
      : uploadErrorKinds[code] ??
            switch (status) {
              429 => UploadFailureKind.busy,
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

/// Cloud Run's own answers while it cannot start an instance (it scales to
/// zero, or the project's CPU quota is spent): no error envelope.
const Set<int> _platformRefusals = <int>{429, 500, 502, 503, 504};

/// Whether an upload's answer means the safety check, or the upload service
/// in front of it, is still starting: the gateway's 503
/// `moderation_unavailable` (with `details.starting` once its own wait ran
/// out), or the platform's 429 or 5xx with no error envelope. The apps keep
/// "Starting the safety check" on screen and send the same files again.
bool gateStarting(int status, String? code, Map<Object?, Object?>? details) =>
    (status == 503 && details?['reason'] == 'moderation_unavailable') ||
    (code == null && _platformRefusals.contains(status));

/// [gateStarting] for a Dio answer.
bool gateStartingAnswer(DioException error) {
  final response = error.response;
  if (response == null) return false;
  final body = response.data;
  final envelope = body is Map && body['error'] is Map
      ? body['error'] as Map
      : null;
  final details = envelope?['details'];
  return gateStarting(
    response.statusCode ?? 0,
    envelope?['code'] is String ? envelope!['code'] as String : null,
    details is Map ? details : null,
  );
}

/// The cold-start loop of the media and capture uploads: sends again while
/// the safety check starts ([gateStartingAnswer]) every [retry] until [wait]
/// has passed since the first send; then the refusal stands. [send] calls
/// `progressed` on each progress event; once a try has gone [holdLine] with
/// no progress and no answer, the gateway is holding it while the check
/// starts, and [onSafetyCheckStarting] fires before any refusal comes back.
Future<void> throughColdStart(
  Future<void> Function(void Function() progressed) send,
  void Function()? onSafetyCheckStarting, {
  required Duration wait,
  required Duration retry,
  required Duration holdLine,
}) async {
  final deadline = DateTime.now().add(wait);
  for (;;) {
    Timer? hold;
    void progressed() {
      hold?.cancel();
      if (onSafetyCheckStarting != null) {
        hold = Timer(holdLine, onSafetyCheckStarting);
      }
    }

    try {
      progressed();
      await send(progressed);
      return;
    } on DioException catch (error) {
      if (!gateStartingAnswer(error)) rethrow;
      if (DateTime.now().add(retry).isAfter(deadline)) rethrow;
      onSafetyCheckStarting?.call();
      await Future<void>.delayed(retry);
    } finally {
      hold?.cancel();
    }
  }
}
