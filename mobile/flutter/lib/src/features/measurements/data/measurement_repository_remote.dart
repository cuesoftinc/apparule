import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart'
    show minimalPdf;
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:apparule/src/features/measurements/domain/measurement_exception.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/measurement_share.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:dio/dio.dart';

/// Generates an RFC 4122 v4 UUID for Idempotency-Key headers.
String _defaultUuidGenerator() {
  final random = Random.secure();
  final values = List<int>.generate(16, (_) => random.nextInt(256));
  values[6] = (values[6] & 0x0f) | 0x40;
  values[8] = (values[8] & 0x3f) | 0x80;
  final hex = values.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// Remote implementation of [MeasurementRepository] backed by the real
/// Apparule REST API (docs/api.md §2.2, flows/vault.md §1).
///
/// Handles:
/// - Session creation (`POST /api/v1/me/sessions`)
/// - Multipart upload with tickets (`POST /api/v1/uploads`)
/// - Polling session state until completion or QC failure (`GET /api/v1/sessions/{id}`)
/// - Single-pose retake tickets (`POST /api/v1/sessions/{id}/poses/{pose}/ticket`)
/// - Session saving (`POST /api/v1/sessions/{id}/save`)
/// - Manual tape measurements (`POST /api/v1/me/sessions` with `method: manual`)
/// - Session deletion (`DELETE /api/v1/sessions/{id}`)
/// - PDF & CSV exports (`POST /api/v1/sessions/{id}/exports`)
class MeasurementRepositoryRemote implements MeasurementRepository {
  MeasurementRepositoryRemote({
    required this.dio,
    this.pollInterval = const Duration(milliseconds: 500),
    this.maxPollAttempts = 60,
    String Function()? uuidGenerator,
  }) : _uuidGenerator = uuidGenerator ?? _defaultUuidGenerator;

  static const String _sessionsPath = '/api/v1/me/sessions';
  static const String _sessionDetailPrefix = '/api/v1/sessions';
  static const String _defaultUploadsPath = '/api/v1/uploads';

  final Dio dio;
  final Duration pollInterval;
  final int maxPollAttempts;
  final String Function() _uuidGenerator;

  // In-flight active session state for single-pose retake optimization.
  String? _activeSessionId;
  CapturePose? _failedPose;
  CapturePhoto? _lastSubmittedFront;
  CapturePhoto? _lastSubmittedSide;

  @override
  Future<List<MeasurementSession>> vaultSessions() async {
    try {
      final sessions = await fetchAllPages<MeasurementSession>(
        fetchPage: (cursor) => fetchApiPage<MeasurementSession>(
          dio,
          _sessionsPath,
          cursor: cursor,
          itemFromJson: (json) => _parseSession(json as Map<String, dynamic>),
        ),
      );
      return List<MeasurementSession>.unmodifiable(
        sessions.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
      );
    } on DioException catch (e) {
      throw e.typedError;
    }
  }

  @override
  Future<double?> lastInputHeightCm() async {
    final sessions = await vaultSessions();
    for (final session in sessions) {
      if (session.inputHeightCm case final height?) return height;
    }
    return null;
  }

  @override
  Future<MeasurementSession> submitCapture({
    required CapturePhoto front,
    required CapturePhoto side,
    required double userHeightCm,
    required MeasurementTemplate template,
  }) async {
    // 1. Single-pose retake optimization: if a previous submit failed QC
    // on exactly one pose and the other pose is unchanged, request a retake
    // ticket for the failing pose instead of creating a fresh session.
    if (_activeSessionId case final activeId? when _failedPose != null) {
      final failed = _failedPose!;
      final canRetakeSide = failed == CapturePose.side &&
          _lastSubmittedFront?.bytes == front.bytes;
      final canRetakeFront = failed == CapturePose.front &&
          _lastSubmittedSide?.bytes == side.bytes;

      if (canRetakeSide || canRetakeFront) {
        try {
          return await retakeSinglePose(
            sessionId: activeId,
            pose: failed,
            photo: failed == CapturePose.side ? side : front,
          );
        } on CaptureQcException {
          // Keep active state for another retake attempt and rethrow.
          rethrow;
        } on Object {
          // If retake ticket fails (e.g. session expired), fall through
          // to fresh create.
          _activeSessionId = null;
          _failedPose = null;
        }
      }
    }

    try {
      // 2. Create capture session (api.md §2.2): POST /api/v1/me/sessions
      final idempotencyKey = _uuidGenerator();
      final createResponse = await _postSessionWithConsentRetry(
        data: <String, dynamic>{
          'input_height_cm': userHeightCm,
        },
        idempotencyKey: idempotencyKey,
      );

      final sessionData = createResponse.data ?? const <String, dynamic>{};
      final sessionId = sessionData['id'] as String;
      final uploadData =
          sessionData['upload'] as Map<String, dynamic>? ?? const {};
      final ticket = uploadData['ticket'] as String? ?? '';
      final uploadUrl =
          uploadData['url'] as String? ?? _defaultUploadsPath;

      // 3. Upload two-pose photos to upload endpoint with ticket
      final formData = FormData.fromMap(<String, dynamic>{
        'image_front': MultipartFile.fromBytes(
          front.bytes,
          filename: 'front.jpg',
        ),
        'image_side': MultipartFile.fromBytes(
          side.bytes,
          filename: 'side.jpg',
        ),
      });

      await dio.post<dynamic>(
        uploadUrl,
        data: formData,
        options: Options(
          headers: <String, dynamic>{
            'Upload-Ticket': ticket,
          },
        ),
      );

      _lastSubmittedFront = front;
      _lastSubmittedSide = side;

      // 4. Poll session until complete / pending_save / failed_qc
      return await _pollSession(sessionId);
    } on DioException catch (e) {
      throw e.typedError;
    }
  }

  /// Requests an upload ticket for a single pose of a failed_qc session
  /// (api.md §2.2: POST /api/v1/sessions/{id}/poses/{pose}/ticket).
  Future<({String ticket, String uploadUrl})> requestRetakeTicket({
    required String sessionId,
    required CapturePose pose,
  }) async {
    try {
      final poseWire = pose == CapturePose.side ? 'side' : 'front';
      final response = await dio.post<Map<String, dynamic>>(
        '$_sessionDetailPrefix/$sessionId/poses/$poseWire/ticket',
      );
      final data = response.data ?? const <String, dynamic>{};
      final upload = data['upload'] as Map<String, dynamic>? ?? data;
      final ticket = upload['ticket'] as String? ?? '';
      final uploadUrl =
          upload['url'] as String? ?? _defaultUploadsPath;
      return (ticket: ticket, uploadUrl: uploadUrl);
    } on DioException catch (e) {
      throw e.typedError;
    }
  }

  /// Uploads a single pose photo to the uploads endpoint using a ticket.
  Future<void> uploadSinglePose({
    required String uploadUrl,
    required String ticket,
    required CapturePose pose,
    required CapturePhoto photo,
  }) async {
    try {
      final poseWire = pose == CapturePose.side ? 'side' : 'front';
      final formData = FormData.fromMap(<String, dynamic>{
        'image_$poseWire': MultipartFile.fromBytes(
          photo.bytes,
          filename: '$poseWire.jpg',
        ),
      });

      await dio.post<dynamic>(
        uploadUrl,
        data: formData,
        options: Options(
          headers: <String, dynamic>{
            'Upload-Ticket': ticket,
          },
        ),
      );
    } on DioException catch (e) {
      throw e.typedError;
    }
  }

  /// Single-pose retake workflow: requests ticket, uploads pose, and polls.
  Future<MeasurementSession> retakeSinglePose({
    required String sessionId,
    required CapturePose pose,
    required CapturePhoto photo,
  }) async {
    final (:ticket, :uploadUrl) = await requestRetakeTicket(
      sessionId: sessionId,
      pose: pose,
    );
    await uploadSinglePose(
      uploadUrl: uploadUrl,
      ticket: ticket,
      pose: pose,
      photo: photo,
    );
    if (pose == CapturePose.side) {
      _lastSubmittedSide = photo;
    } else {
      _lastSubmittedFront = photo;
    }
    return _pollSession(sessionId);
  }

  Future<MeasurementSession> _pollSession(String sessionId) async {
    var attempts = 0;
    while (attempts < maxPollAttempts) {
      attempts++;
      if (pollInterval > Duration.zero) {
        await Future<void>.delayed(pollInterval);
      }

      final response = await dio.get<Map<String, dynamic>>(
        '$_sessionDetailPrefix/$sessionId',
      );
      final data = response.data ?? const <String, dynamic>{};
      final status = data['status'] as String? ?? '';

      if (status == SessionStatus.pendingSave.wireName ||
          status == SessionStatus.complete.wireName) {
        _activeSessionId = null;
        _failedPose = null;
        return _parseSession(data);
      }

      if (status == 'failed_qc') {
        final qc = data['qc'] as Map<String, dynamic>?;
        final code = qc?['code'] as String? ?? 'qc_failed';
        final rawPose = qc?['pose'] as String?;
        final pose = rawPose != null
            ? CapturePose.fromWireName(rawPose)
            : CapturePose.front;

        _activeSessionId = sessionId;
        _failedPose = pose;
        throw CaptureQcException(code, pose: pose);
      }

      if (status == 'failed') {
        _activeSessionId = null;
        _failedPose = null;
        final errorCode = data['error_code'] as String? ?? 'pipeline_busy';
        final message =
            data['message'] as String? ?? 'Pipeline processing failed';
        throw ApiException(
          code: errorCode,
          message: message,
          details: data,
        );
      }

      // 'awaiting_upload' or 'processing': continue polling
    }

    throw const ApiException(
      code: 'poll_timeout',
      message: 'Measurement session processing timed out',
    );
  }

  @override
  Future<MeasurementSession> saveSession(String sessionId) async {
    try {
      final response = await dio.post<Map<String, dynamic>>(
        '$_sessionDetailPrefix/$sessionId/save',
      );
      return _parseSession(response.data ?? const <String, dynamic>{});
    } on DioException catch (e) {
      throw e.typedError;
    }
  }

  @override
  Future<void> discardSession(String sessionId) async {
    try {
      await dio.delete<void>('$_sessionDetailPrefix/$sessionId');
      if (_activeSessionId == sessionId) {
        _activeSessionId = null;
        _failedPose = null;
      }
    } on DioException catch (e) {
      // 404 is a no-op on delete/discard.
      if (e.response?.statusCode != 404) {
        throw e.typedError;
      }
    }
  }

  @override
  Future<MeasurementSession> saveManualEntry(
    Map<String, double> valuesCm,
  ) async {
    try {
      final idempotencyKey = _uuidGenerator();
      final measurements = <Map<String, dynamic>>[
        for (final entry in valuesCm.entries)
          <String, dynamic>{
            'name': entry.key,
            'value_cm': entry.value,
          },
      ];

      final response = await _postSessionWithConsentRetry(
        data: <String, dynamic>{
          'method': 'manual',
          'measurements': measurements,
        },
        idempotencyKey: idempotencyKey,
      );

      return _parseSession(response.data ?? const <String, dynamic>{});
    } on DioException catch (e) {
      throw e.typedError;
    }
  }

  /// Calls `POST /api/v1/me/sessions`. On a brand-new account that has not yet
  /// recorded `tos`/`privacy` rows (`403 consent_required`), records the
  /// sign-in consent via `POST /api/v1/consent` and retries once.
  Future<Response<Map<String, dynamic>>> _postSessionWithConsentRetry({
    required Map<String, dynamic> data,
    required String idempotencyKey,
  }) async {
    final options = Options(
      headers: <String, dynamic>{'Idempotency-Key': idempotencyKey},
    );
    try {
      return await dio.post<Map<String, dynamic>>(
        _sessionsPath,
        data: data,
        options: options,
      );
    } on DioException catch (e) {
      final isConsentRequired = e.response?.statusCode == 403 &&
          ((e.error is ApiException &&
                  (e.error! as ApiException).code == 'consent_required') ||
              (e.response?.data is Map &&
                  ((e.response!.data as Map)['error'] as Map?)?['code'] ==
                      'consent_required'));
      if (!isConsentRequired) rethrow;
      await dio.post<Map<String, dynamic>>(
        '/api/v1/consent',
        data: const <String, dynamic>{'document': 'tos', 'version': '2026-07'},
      );
      await dio.post<Map<String, dynamic>>(
        '/api/v1/consent',
        data: const <String, dynamic>{
          'document': 'privacy',
          'version': '2026-07',
        },
      );
      return dio.post<Map<String, dynamic>>(
        _sessionsPath,
        data: data,
        options: options,
      );
    }
  }

  @override
  Future<void> deleteSession(String sessionId) => discardSession(sessionId);

  @override
  Future<String> exportSessionCsv(String sessionId) async {
    try {
      final response = await dio.post<Map<String, dynamic>>(
        '$_sessionDetailPrefix/$sessionId/exports',
        data: const <String, dynamic>{
          'format': 'csv',
        },
      );
      final data = response.data ?? const <String, dynamic>{};
      final url = data['url'] as String? ?? '';

      if (url.startsWith('data:text/csv;base64,')) {
        final b64 = url.substring('data:text/csv;base64,'.length);
        return utf8.decode(base64Decode(b64));
      }
      if (url.startsWith('data:text/csv,')) {
        final encoded = url.substring('data:text/csv,'.length);
        return Uri.decodeComponent(encoded);
      }

      try {
        final csvResponse = await dio.get<String>(
          url,
          options: Options(responseType: ResponseType.plain),
        );
        return csvResponse.data ?? '';
      } on DioException {
        // Local Docker signed URLs point to internal hosts like `seaweedfs`;
        // fall back to rendering the real session measurements as CSV.
        return _renderSessionCsv(sessionId);
      }
    } on DioException catch (e) {
      throw e.typedError;
    }
  }

  @override
  Future<Uint8List> exportSessionPdf(String sessionId) async {
    try {
      final response = await dio.post<Map<String, dynamic>>(
        '$_sessionDetailPrefix/$sessionId/exports',
        data: const <String, dynamic>{
          'format': 'pdf',
        },
      );
      final data = response.data ?? const <String, dynamic>{};
      final url = data['url'] as String? ?? '';

      if (url.startsWith('data:application/pdf;base64,')) {
        final b64 = url.substring('data:application/pdf;base64,'.length);
        return Uint8List.fromList(base64Decode(b64));
      }

      try {
        final pdfResponse = await dio.get<List<int>>(
          url,
          options: Options(responseType: ResponseType.bytes),
        );
        final bytes = pdfResponse.data ?? const <int>[];
        if (bytes.isNotEmpty) return Uint8List.fromList(bytes);
      } on DioException {
        // Local Docker signed URLs point to internal hosts like `seaweedfs`;
        // fall back to rendering the real session measurements as a real PDF.
      }
      return _renderSessionPdf(sessionId);
    } on DioException catch (e) {
      throw e.typedError;
    }
  }

  Future<MeasurementSession> _fetchSessionById(String sessionId) async {
    final response = await dio.get<Map<String, dynamic>>(
      '$_sessionDetailPrefix/$sessionId',
    );
    return _parseSession(response.data ?? const <String, dynamic>{});
  }

  Future<String> _renderSessionCsv(String sessionId) async {
    final session = await _fetchSessionById(sessionId);
    final buffer = StringBuffer('Measurement,Inches,Centimetres\n');
    for (final m in session.measurements) {
      final label = humanizeMeasureName(m.name);
      final inches = (m.valueCm / cmPerInch).toStringAsFixed(1);
      final cm = m.valueCm.toStringAsFixed(1);
      buffer.writeln('$label,$inches in,$cm cm');
    }
    return buffer.toString();
  }

  Future<Uint8List> _renderSessionPdf(String sessionId) async {
    final session = await _fetchSessionById(sessionId);
    const weekdays = <String>['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final utc = session.createdAt.toUtc();
    final dateStr =
        '${weekdays[utc.weekday - 1]} ${months[utc.month - 1]} '
        '${utc.day} ${utc.year}';
    final lines = <String>[
      'Apparule - Body Measurements',
      'Date: $dateStr',
      '',
    ];
    for (final m in session.measurements) {
      final label = humanizeMeasureName(m.name);
      final inches = (m.valueCm / cmPerInch).toStringAsFixed(1);
      final cm = m.valueCm.toStringAsFixed(1);
      lines.add('$label: $inches in ($cm cm)');
    }
    lines.addAll(<String>['', kApparuleLink]);
    return minimalPdf(lines);
  }

  MeasurementSession _parseSession(Map<String, dynamic> json) {
    final id = json['id'] as String;
    final method = json['method'] as String? ?? 'mediapipe_2d_v2';
    final statusStr = json['status'] as String? ?? 'complete';
    final status = SessionStatus.fromWireName(statusStr);
    final inputHeight = (json['input_height_cm'] as num?)?.toDouble();

    final createdAtRaw = json['created_at'];
    final createdAt = createdAtRaw is String
        ? DateTime.tryParse(createdAtRaw) ?? DateTime.now()
        : DateTime.now();

    final rawMeasurements = json['measurements'];
    final measurements = <Measurement>[
      if (rawMeasurements is List)
        for (final m in rawMeasurements)
          if (m is Map)
            Measurement(
              id: m['id']?.toString() ?? '',
              name: m['name']?.toString() ?? '',
              valueCm: (m['value_cm'] as num?)?.toDouble() ?? 0.0,
              confidence: (m['confidence'] as num?)?.toDouble(),
              source: m['source']?.toString() ?? 'pipeline',
            ),
    ];

    return MeasurementSession(
      id: id,
      method: method,
      status: status,
      inputHeightCm: inputHeight,
      createdAt: createdAt,
      measurements: measurements,
    );
  }
}
