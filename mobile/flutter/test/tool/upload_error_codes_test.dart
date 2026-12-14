import 'dart:io';

import 'package:apparule/src/core/data/upload_failure.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// The upload service's own sources, read from the monorepo.
final Directory _uploads = Directory('../../api/uploads/src');

final RegExp _quoted = RegExp('"([a-z_]+)"');

/// Every error code api/uploads can answer: each `new ApiError(status,
/// "code", ...)`, the gate's verdict outcomes (thrown as `verdict.outcome`),
/// the file refusals passed through from the gate (`error.code`) and the
/// error filter's fallbacks.
Set<String> _uploadCodes() {
  final codes = <String>{};
  final sources = _uploads
      .listSync(recursive: true)
      .whereType<File>()
      .where(
        (f) =>
            f.path.endsWith('.ts') &&
            !f.path.endsWith('.spec.ts') &&
            !f.path.endsWith('.test.ts'),
      );
  final construction = RegExp(r'new ApiError\(\s*([^,]+?)\s*,\s*([^,]+?)\s*,');
  for (final file in sources) {
    for (final match in construction.allMatches(file.readAsStringSync())) {
      final code = match.group(2)!;
      final literal = _quoted.firstMatch(code);
      if (literal != null) {
        codes.add(literal.group(1)!);
      } else if (code != 'verdict.outcome' && code != 'error.code') {
        fail(
          '${file.path}: new ApiError with a code this test cannot read '
          '($code); name where its codes come from here.',
        );
      }
    }
  }
  String read(String path) => File('${_uploads.path}/$path').readAsStringSync();
  final outcomes = RegExp(
    r'GateOutcome\s*=\s*([^;]+);',
  ).firstMatch(read('moderation/verdict.ts'))!.group(1)!;
  codes.addAll(
    _quoted
        .allMatches(outcomes)
        .map((m) => m.group(1)!)
        .where((c) => c != 'allowed'),
  );
  final refusals = RegExp(
    r'FILE_REFUSALS[^=]*=\s*\{([^}]*)\}',
  ).firstMatch(read('moderation/moderation.client.ts'))!.group(1)!;
  codes.addAll(_quoted.allMatches(refusals).map((m) => m.group(1)!));
  for (final line in read('errors/error.filter.ts').split('\n')) {
    if (line.contains('code:')) {
      codes.addAll(_quoted.allMatches(line).map((m) => m.group(1)!));
    }
  }
  return codes;
}

UploadFailure _answer(int status, [Map<String, Object?>? error]) {
  final options = RequestOptions(path: '/api/v1/uploads');
  return uploadFailureOf(
    DioException(
      requestOptions: options,
      response: Response<Object?>(
        requestOptions: options,
        statusCode: status,
        data: error == null ? '<html>' : <String, Object?>{'error': error},
      ),
    ),
  );
}

void main() {
  test('every api/uploads error code has an upload failure kind', () {
    final codes = _uploadCodes();
    // A regex that stopped matching must not pass on an empty set.
    expect(
      codes,
      containsAll(<String>[
        'refused_not_fashion',
        'refused_unsafe',
        'uploads_paused',
        'invalid_ticket',
        'video_too_large',
        'service_unavailable',
        'internal',
        'not_found',
      ]),
    );
    final unmapped = codes.where((c) => !uploadErrorKinds.containsKey(c));
    expect(
      unmapped,
      isEmpty,
      reason:
          'api/uploads answers codes the app does not map; add them to '
          'uploadErrorKinds (lib/src/core/data/upload_failure.dart)',
    );
  });

  test('each answer reads as its kind, offline only with no answer', () {
    final cases = <UploadFailure, (UploadFailureKind, bool)>{
      _answer(422, <String, Object?>{
        'code': 'refused_not_fashion',
        'message': 'This upload does not show fashion.',
      }): (
        UploadFailureKind.refused,
        false,
      ),
      _answer(429, <String, Object?>{'code': 'uploads_paused'}): (
        UploadFailureKind.paused,
        false,
      ),
      _answer(503, <String, Object?>{
        'code': 'service_unavailable',
        'details': <String, Object?>{'reason': 'queue_unavailable'},
      }): (
        UploadFailureKind.unavailable,
        true,
      ),
      _answer(503, <String, Object?>{'code': 'capability_unavailable'}): (
        UploadFailureKind.capability,
        false,
      ),
      // Cloud Run's own refusal, no envelope: the gate is still starting.
      _answer(502): (UploadFailureKind.starting, true),
      _answer(429): (UploadFailureKind.starting, true),
      _answer(429, <String, Object?>{'code': 'rate_limited'}): (
        UploadFailureKind.busy,
        false,
      ),
      _answer(401, <String, Object?>{'code': 'ticket_expired'}): (
        UploadFailureKind.ticket,
        true,
      ),
      _answer(413, <String, Object?>{'code': 'file_too_large'}): (
        UploadFailureKind.file,
        false,
      ),
      _answer(409, <String, Object?>{'code': 'conflict'}): (
        UploadFailureKind.unknown,
        true,
      ),
      uploadFailureOf(
        DioException(
          requestOptions: RequestOptions(),
          type: DioExceptionType.connectionError,
        ),
      ): (
        UploadFailureKind.offline,
        true,
      ),
      uploadFailureOf(
        DioException(
          requestOptions: RequestOptions(),
          type: DioExceptionType.receiveTimeout,
        ),
      ): (
        UploadFailureKind.unavailable,
        true,
      ),
    };
    for (final MapEntry(key: failure, value: (kind, retry)) in cases.entries) {
      expect(
        (failure.kind, failure.canRetry),
        (kind, retry),
        reason: '$failure',
      );
    }
    expect(
      cases.keys.first.serverMessage,
      'This upload does not show fashion.',
    );
  });
}
