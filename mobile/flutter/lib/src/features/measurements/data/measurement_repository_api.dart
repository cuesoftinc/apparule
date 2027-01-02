import 'dart:async';
import 'dart:typed_data';

import 'package:apparule/src/core/data/api_json.dart' show fetchPage;
import 'package:apparule/src/core/data/upload_failure.dart'
    show gateStartingAnswer, throughColdStart;
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/ui/qc_hint_chip.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/measurements/data/capture_draft_store.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:apparule/src/features/measurements/domain/measurement_exception.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:dio/dio.dart';

/// The real measurement repository over the API's vault routes
/// (docs/api.md §2.2):
///
///   `GET /me/sessions` · `POST /me/sessions` (manual values, or a capture
///   that answers an upload ticket) · `POST` the two photos to the ticket's
///   url · `GET /sessions/{id}` until it leaves `processing` ·
///   `POST /sessions/{id}/save` · `PATCH /sessions/{id}/measurements` ·
///   `DELETE /sessions/{id}` · `POST /sessions/{id}/exports`
///
/// A `failed_qc` session throws [CaptureQcException] with the server's code
/// and pose; the failed session is deleted and the retake creates a fresh
/// one that carries both photos (the accepted pose is kept on the phone).
class MeasurementRepositoryApi implements MeasurementRepository {
  MeasurementRepositoryApi({
    required this._dio,
    this.captureTarget,
    Dio? uploadDio,
    this.pollInterval = const Duration(seconds: 1),
    this.processingTimeout = const Duration(seconds: 200),
    this.safetyWait = const Duration(seconds: 240),
    this.safetyRetry = const Duration(seconds: 15),
    this.safetyHoldLine = const Duration(seconds: 15),
    this.networkRetries = const <Duration>[
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
    ],
  }) : _uploadDio =
           uploadDio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 15),
               // The gateway holds a capture while the safety check starts
               // (up to about 170 seconds), so the line must outlast it.
               sendTimeout: const Duration(seconds: 200),
               receiveTimeout: const Duration(seconds: 200),
             ),
           );

  static const String _sessionsPath = '/api/v1/me/sessions';
  static const String _sessionPath = '/api/v1/sessions';
  static const String _consentPath = '/api/v1/consent';
  static const String _mePath = '/api/v1/me';
  static const String _consentVersion = '1';

  final Dio _dio;
  final Dio _uploadDio;

  /// The client a designer is capturing for (R21), read when a capture
  /// starts: its session is created in that client's book.
  final String? Function()? captureTarget;

  /// How often a processing session is read; common re-sends a stuck one
  /// after 60 s and calls it `pipeline_busy` after 180 s, so
  /// [processingTimeout] sits above. A wait that runs out keeps the session:
  /// a result that lands later is read by [resumeCapture].
  final Duration pollInterval;
  final Duration processingTimeout;

  /// The safety check scales to zero (ruling C50) and its first answer after
  /// a quiet spell waits for it to start (up to about 100 s on staging). The
  /// gateway holds the capture through most of that; when it still answers
  /// that the check is starting (503 `moderation_unavailable`, or a bare
  /// platform 429/5xx), the same photos go again with the same ticket every
  /// [safetyRetry] until [safetyWait] has passed since the first send, inside
  /// the ticket's five minutes; after that the refusal stands.
  final Duration safetyWait;
  final Duration safetyRetry;

  /// A capture that has sent nothing new for this long is held by the
  /// gateway while the safety check starts, so the starting line shows.
  final Duration safetyHoldLine;

  /// A lost connection sends the capture again with the same key after each
  /// of these waits (flows/vault.md §1: three tries with backoff); then the
  /// network state stands and the draft keeps the photos.
  final List<Duration> networkRetries;

  String _key() => newIdempotencyKey();

  static String? _errorCode(Object error) {
    if (error is! DioException) return null;
    final data = error.response?.data;
    if (data is Map<String, dynamic>) {
      final envelope = data['error'];
      if (envelope is Map<String, dynamic>) return envelope['code'] as String?;
    }
    return null;
  }

  static Map<String, dynamic>? _details(Object error) {
    if (error is! DioException) return null;
    final data = error.response?.data;
    if (data is Map<String, dynamic>) {
      final envelope = data['error'];
      if (envelope is Map<String, dynamic>) {
        return envelope['details'] as Map<String, dynamic>?;
      }
    }
    return null;
  }

  /// POSTs a vault create, answering the two first-use gates the API checks
  /// before it stores anything: the consent the Welcome screen's line
  /// ("By continuing, you agree to our Terms and Privacy policy") covers,
  /// and the account's tape template.
  Future<Map<String, dynamic>> _create(
    Map<String, Object?> body, {
    MeasurementTemplate? template,
    String? idempotencyKey,
  }) async {
    final key = idempotencyKey ?? _key();
    final client = body.containsKey('input_height_cm')
        ? captureTarget?.call()
        : null;
    Future<Map<String, dynamic>> post() async {
      final response = await _dio.post<Map<String, dynamic>>(
        client == null
            ? _sessionsPath
            : '/api/v1/designer/clients/${Uri.encodeComponent(client)}'
                  '/sessions',
        data: body,
        options: Options(headers: <String, Object?>{'Idempotency-Key': key}),
      );
      return response.data!;
    }

    for (var attempt = 0; ; attempt++) {
      try {
        return await post();
      } on DioException catch (error) {
        if (attempt >= 2) rethrow;
        switch (_errorCode(error)) {
          case 'consent_required':
            for (final document in const <String>['tos', 'privacy']) {
              await _dio.post<void>(
                _consentPath,
                data: <String, Object?>{
                  'document': document,
                  'version': _consentVersion,
                },
              );
            }
          // A client's set is the client's own; the designer's profile stays.
          case 'template_required' when template != null && client == null:
            await _dio.patch<void>(
              _mePath,
              data: <String, Object?>{'measurement_template': template.name},
            );
          default:
            rethrow;
        }
      }
    }
  }

  static bool? _weightMissing(Map<String, dynamic> json) {
    final meta = json['pipeline_meta'] ?? json['meta'];
    return meta is Map<String, dynamic> && meta['weight_missing'] is bool
        ? meta['weight_missing'] as bool
        : null;
  }

  /// `pipeline_meta.qc.height_suspect` (capture-qc.md §3); a plain
  /// `height_suspect` beside the other meta flags reads the same.
  static bool? _heightSuspect(Map<String, dynamic> json) {
    final meta = json['pipeline_meta'] ?? json['meta'];
    if (meta is! Map<String, dynamic>) return null;
    final qc = meta['qc'];
    final flag = qc is Map<String, dynamic>
        ? qc['height_suspect']
        : meta['height_suspect'];
    return flag is bool ? flag : null;
  }

  MeasurementSession _session(Map<String, dynamic> json) {
    final rows = <String, Measurement>{};
    for (final raw in json['measurements'] as List<dynamic>? ?? <dynamic>[]) {
      final row = raw as Map<String, dynamic>;
      final name = row['name'] as String;
      final source = measurementSource(json['method'] as String, row['source']);
      // A correction row replaces the read it corrects; later rows win.
      final existing = rows[name];
      if (existing != null &&
          existing.source == 'manual_correction' &&
          source != 'manual_correction') {
        continue;
      }
      rows[name] = Measurement(
        id: row['id'] as String,
        name: name,
        valueCm: (row['value_cm'] as num).toDouble(),
        confidence: source == 'manual_correction'
            ? null
            : (row['confidence'] as num?)?.toDouble(),
        source: source,
        lessCertain: row['less_certain'] == true,
        toFloor: row['to_floor'] == true,
      );
    }
    return MeasurementSession(
      id: json['id'] as String,
      method: json['method'] as String,
      status: SessionStatus.fromWireName(json['status'] as String),
      inputHeightCm: (json['input_height_cm'] as num?)?.toDouble(),
      inputWeightKg: (json['input_weight_kg'] as num?)?.toDouble(),
      weightMissingFlag: _weightMissing(json),
      heightSuspectFlag: _heightSuspect(json),
      createdAt: DateTime.parse(json['created_at'] as String),
      measurements: rows.values.toList(),
    );
  }

  @override
  Future<List<MeasurementSession>> vaultSessions() async {
    final sessions = <MeasurementSession>[];
    String? cursor;
    do {
      final response = await _dio.get<Map<String, dynamic>>(
        _sessionsPath,
        queryParameters: <String, Object?>{'limit': 100, 'cursor': ?cursor},
      );
      final data = response.data!;
      for (final json in data['items'] as List<dynamic>? ?? <dynamic>[]) {
        final session = _session(json as Map<String, dynamic>);
        if (session.status == SessionStatus.complete) sessions.add(session);
      }
      cursor = data['next_cursor'] as String?;
    } while (cursor != null);
    return sessions..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<PagedPage<MeasurementSession>> vaultSessionsPage({
    String? cursor,
  }) async {
    final page = await fetchPage(
      _dio,
      _sessionsPath,
      cursor: cursor,
      limit: 20,
    );
    return PagedPage<MeasurementSession>(<MeasurementSession>[
      for (final json in page.items)
        if (_session(json) case final session
            when session.status == SessionStatus.complete)
          session,
    ], page.nextCursor);
  }

  @override
  Future<double?> lastInputHeightCm() async {
    for (final session in await vaultSessions()) {
      if (session.inputHeightCm case final height?) return height;
    }
    return null;
  }

  static String _mimeOf(Uint8List bytes) {
    if (bytes.length > 3 && bytes[0] == 0x89 && bytes[1] == 0x50) {
      return 'image/png';
    }
    if (bytes.length > 12 && bytes[8] == 0x57 && bytes[9] == 0x45) {
      return 'image/webp';
    }
    return 'image/jpeg';
  }

  static String _extensionOf(String mime) => switch (mime) {
    'image/png' => 'png',
    'image/webp' => 'webp',
    _ => 'jpg',
  };

  MultipartFile _part(CapturePhoto photo, String field) {
    final mime = _mimeOf(photo.bytes);
    final split = mime.split('/');
    return MultipartFile.fromBytes(
      photo.bytes,
      filename: '$field.${_extensionOf(mime)}',
      contentType: DioMediaType(split[0], split[1]),
    );
  }

  Uri _uploadUri(String url) => Uri.parse(_dio.options.baseUrl).resolve(url);

  @override
  Future<MeasurementSession> submitCapture({
    required CapturePhoto front,
    required CapturePhoto side,
    required double userHeightCm,
    required MeasurementTemplate template,
    double? userWeightKg,
    void Function()? onSafetyCheckStarting,
    String? idempotencyKey,
  }) async {
    final key = idempotencyKey ?? _key();
    for (var attempt = 0; ; attempt++) {
      try {
        final started = await _create(
          <String, Object?>{
            'input_height_cm': userHeightCm,
            'input_weight_kg': ?userWeightKg,
          },
          template: template,
          idempotencyKey: key,
        );
        final id = started['id'] as String;
        // A retried create of a session already past its upload carries no
        // ticket: its photos are in, so only the result is read.
        if (started['upload'] case final Map<String, dynamic> upload) {
          await _uploadThroughColdStart(
            upload,
            front,
            side,
            onSafetyCheckStarting,
          );
        }
        return await _awaitResult(id);
      } on DioException catch (error) {
        if (!_lostConnection(error) || attempt >= networkRetries.length) {
          throw _uploadFailure(error);
        }
        await Future<void>.delayed(networkRetries[attempt]);
      }
    }
  }

  /// The request never got an answer: the phone is offline or the line
  /// dropped, so the same capture can go again.
  static bool _lostConnection(DioException error) =>
      error.response == null &&
      switch (error.type) {
        DioExceptionType.connectionError ||
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.unknown => true,
        _ => false,
      };

  Future<void> _uploadThroughColdStart(
    Map<String, dynamic> upload,
    CapturePhoto front,
    CapturePhoto side,
    void Function()? onSafetyCheckStarting,
  ) => throughColdStart(
    (progressed) => _uploadDio.postUri<void>(
      _uploadUri(upload['url'] as String),
      data: FormData.fromMap(<String, Object?>{
        'image_front': _part(front, 'image_front'),
        'image_side': _part(side, 'image_side'),
      }),
      options: Options(
        headers: <String, Object?>{'Upload-Ticket': upload['ticket']},
      ),
      onSendProgress: (_, _) => progressed(),
    ),
    onSafetyCheckStarting,
    wait: safetyWait,
    retry: safetyRetry,
    holdLine: safetyHoldLine,
  );

  static String? _errorMessage(DioException error) {
    final data = error.response?.data;
    if (data is Map<String, dynamic>) {
      final envelope = data['error'];
      if (envelope is Map<String, dynamic>) {
        return envelope['message'] as String?;
      }
    }
    return null;
  }

  /// An upload the gateway refused names the pose; the answers a capture can
  /// get before QC each map to their own state; anything else is a network
  /// or service failure the capture retries. A photo the safety check
  /// refused is never stored and is retaken like any QC failure, with the
  /// gateway's sentence.
  Exception _uploadFailure(DioException error) {
    final code = _errorCode(error);
    final pose = _details(error)?['pose'] as String?;
    final failing = pose == null
        ? CapturePose.front
        : CapturePose.fromWireName(pose);
    if (code == 'undecodable_image' || code == 'unsupported_type') {
      return CaptureQcException(
        QcFailCode.undecodableImage.wireName,
        pose: failing,
      );
    }
    if (code == QcFailCode.refusedUnsafe.wireName) {
      return CaptureQcException(
        code!,
        pose: failing,
        message: _errorMessage(error),
      );
    }
    if (code == 'uploads_paused') {
      return CaptureUnavailableException(
        code,
        CaptureProblem.uploadsPaused,
        _errorMessage(error),
      );
    }
    if (code == 'rate_limited') {
      return CaptureUnavailableException(
        code,
        CaptureProblem.limited,
        _errorMessage(error),
      );
    }
    if (code == 'capability_unavailable') {
      return CaptureUnavailableException(code, CaptureProblem.uploadsOff);
    }
    if (gateStartingAnswer(error)) {
      return const CaptureUnavailableException(
        'moderation_unavailable',
        CaptureProblem.safetyUnavailable,
      );
    }
    // The API answered, so the connection is not what failed.
    if (error.response != null) {
      return CaptureUnavailableException(
        code ?? 'http_${error.response!.statusCode}',
        CaptureProblem.server,
      );
    }
    return CaptureUnavailableException(code ?? error.type.name);
  }

  /// Polls the session until its result lands. A first wait reports
  /// `pipeline_busy` at once; a resumed one ([resumed]) keeps polling it,
  /// since common still stores a result that lands after it.
  Future<MeasurementSession> _awaitResult(
    String id, {
    bool resumed = false,
  }) async {
    final deadline = DateTime.now().add(processingTimeout);
    var failures = 0;
    while (DateTime.now().isBefore(deadline)) {
      final Map<String, dynamic> json;
      try {
        final response = await _dio.get<Map<String, dynamic>>(
          '$_sessionPath/$id',
        );
        json = response.data!;
        failures = 0;
      } on DioException catch (error) {
        // The photos are in: a read that keeps failing loses the result,
        // not the upload, and the session is kept to read again.
        if (++failures >= 5) {
          throw CaptureUnavailableException.kept(
            error.type.name,
            id,
            CaptureProblem.resultsUnreachable,
          );
        }
        await Future<void>.delayed(pollInterval);
        continue;
      }
      switch (json['status'] as String) {
        case 'pending_save' || 'complete':
          return _session(json);
        case 'failed_qc':
          final qc = json['qc'] as Map<String, dynamic>?;
          unawaited(_discardQuietly(id));
          final code = qc?['code'] as String?;
          throw CaptureQcException(
            code != null && QcFailCode.fromWireName(code) != null
                ? code
                : QcFailCode.notMeasurable.wireName,
            pose: CapturePose.fromWireName(qc?['pose'] as String? ?? 'front'),
          );
        case 'failed' when json['error_code'] == 'pipeline_busy':
          // Late, not failed: common still stores a result that lands now.
          if (!resumed) {
            throw CaptureUnavailableException.kept('pipeline_busy', id);
          }
        case 'failed':
          unawaited(_discardQuietly(id));
          throw CaptureUnavailableException(
            json['error_code'] as String?,
            CaptureProblem.measuring,
          );
      }
      await Future<void>.delayed(pollInterval);
    }
    throw CaptureUnavailableException.kept('timeout', id);
  }

  @override
  Future<MeasurementSession> resumeCapture(String sessionId) async {
    final Map<String, dynamic> json;
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '$_sessionPath/$sessionId',
      );
      json = response.data!;
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) {
        throw const CaptureUnavailableException(
          'gone',
          CaptureProblem.measuring,
        );
      }
      throw CaptureUnavailableException.kept(
        error.type.name,
        sessionId,
        CaptureProblem.resultsUnreachable,
      );
    }
    final errorCode = json['error_code'] as String?;
    if (json['status'] == 'failed' && errorCode != 'pipeline_busy') {
      unawaited(_discardQuietly(sessionId));
      throw CaptureUnavailableException(errorCode, CaptureProblem.measuring);
    }
    return _awaitResult(sessionId, resumed: true);
  }

  Future<void> _discardQuietly(String id) async {
    try {
      await deleteSession(id);
    } on DioException {
      // The 24 h sweep removes what a failed delete leaves.
    }
  }

  @override
  Future<MeasurementSession> saveSession(String sessionId) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '$_sessionPath/$sessionId/save',
    );
    return _session(response.data!);
  }

  @override
  Future<void> discardSession(String sessionId) => deleteSession(sessionId);

  @override
  Future<void> deleteSession(String sessionId) async {
    try {
      await _dio.delete<void>('$_sessionPath/$sessionId');
    } on DioException catch (error) {
      if (error.response?.statusCode != 404) rethrow;
    }
  }

  @override
  Future<MeasurementSession> saveManualEntry(
    Map<String, double> valuesCm, {
    double? heightCm,
    double? weightKg,
  }) async => _session(
    await _create(<String, Object?>{
      'method': 'manual',
      'measurements': <Map<String, Object?>>[
        for (final MapEntry(key: name, :value) in valuesCm.entries)
          <String, Object?>{'name': name, 'value_cm': value},
      ],
      'input_height_cm': ?heightCm,
      'input_weight_kg': ?weightKg,
    }),
  );

  @override
  Future<MeasurementSession> correctMeasurement({
    required String sessionId,
    required String name,
    required double valueCm,
  }) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '$_sessionPath/$sessionId/measurements',
      data: <String, Object?>{
        'measurements': <Map<String, Object?>>[
          <String, Object?>{'name': name, 'value_cm': valueCm},
        ],
      },
    );
    return _session(response.data!);
  }

  Future<Response<T>> _export<T>(
    String sessionId,
    String format,
    ResponseType type, {
    MeasureUnit? unit,
  }) async {
    final created = await _dio.post<Map<String, dynamic>>(
      '$_sessionPath/$sessionId/exports',
      data: <String, Object?>{
        'format': format,
        if (unit != null) 'unit': unit == MeasureUnit.cm ? 'cm' : 'in',
      },
    );
    return _uploadDio.getUri<T>(
      _uploadUri(created.data!['url'] as String),
      options: Options(responseType: type),
    );
  }

  @override
  Future<String> exportSessionCsv(String sessionId) async =>
      (await _export<String>(sessionId, 'csv', ResponseType.plain)).data!;

  @override
  Future<Uint8List> exportSessionPdf(
    String sessionId, {
    MeasureUnit? unit,
  }) async {
    final response = await _export<List<int>>(
      sessionId,
      'pdf',
      ResponseType.bytes,
      unit: unit,
    );
    return Uint8List.fromList(response.data!);
  }
}
