import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:apparule/src/core/ui/qc_hint_chip.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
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
    Dio? uploadDio,
    this.pollInterval = const Duration(seconds: 1),
    this.processingTimeout = const Duration(seconds: 200),
  }) : _uploadDio =
           uploadDio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 15),
               sendTimeout: const Duration(seconds: 60),
               receiveTimeout: const Duration(seconds: 60),
             ),
           );

  static const String _sessionsPath = '/api/v1/me/sessions';
  static const String _sessionPath = '/api/v1/sessions';
  static const String _consentPath = '/api/v1/consent';
  static const String _mePath = '/api/v1/me';
  static const String _consentVersion = '1';

  final Dio _dio;
  final Dio _uploadDio;

  /// How often a processing session is read; common re-sends a stuck one
  /// after 60 s and calls it `pipeline_busy` after 180 s, so
  /// [processingTimeout] sits above. A wait that runs out keeps the session:
  /// a result that lands later is read by [resumeCapture].
  final Duration pollInterval;
  final Duration processingTimeout;

  final Random _random = Random.secure();

  String _key() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final groups = <String>[
      hex.substring(0, 8),
      hex.substring(8, 12),
      hex.substring(12, 16),
      hex.substring(16, 20),
      hex.substring(20),
    ];
    return groups.join('-');
  }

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
  }) async {
    final key = _key();
    Future<Map<String, dynamic>> post() async {
      final response = await _dio.post<Map<String, dynamic>>(
        _sessionsPath,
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
          case 'template_required' when template != null:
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

  MeasurementSession _session(Map<String, dynamic> json) {
    final rows = <String, Measurement>{};
    for (final raw in json['measurements'] as List<dynamic>? ?? <dynamic>[]) {
      final row = raw as Map<String, dynamic>;
      final name = row['name'] as String;
      final source = row['source'] as String? ?? 'pipeline';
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
      );
    }
    return MeasurementSession(
      id: json['id'] as String,
      method: json['method'] as String,
      status: SessionStatus.fromWireName(json['status'] as String),
      inputHeightCm: (json['input_height_cm'] as num?)?.toDouble(),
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
  }) async {
    final String id;
    try {
      final started = await _create(<String, Object?>{
        'input_height_cm': userHeightCm,
      }, template: template);
      id = started['id'] as String;
      final upload = started['upload'] as Map<String, dynamic>;
      await _uploadDio.postUri<void>(
        _uploadUri(upload['url'] as String),
        data: FormData.fromMap(<String, Object?>{
          'image_front': _part(front, 'image_front'),
          'image_side': _part(side, 'image_side'),
        }),
        options: Options(
          headers: <String, Object?>{'Upload-Ticket': upload['ticket']},
        ),
      );
    } on DioException catch (error) {
      throw _uploadFailure(error);
    }
    return _awaitResult(id);
  }

  /// An upload the gateway refused names the pose; what it cannot name is a
  /// network or service failure the capture retries.
  Exception _uploadFailure(DioException error) {
    final code = _errorCode(error);
    if (code == 'undecodable_image' || code == 'unsupported_type') {
      final pose = _details(error)?['pose'] as String?;
      return CaptureQcException(
        QcFailCode.undecodableImage.wireName,
        pose: pose == null ? CapturePose.front : CapturePose.fromWireName(pose),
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
        if (++failures >= 5) {
          throw CaptureUnavailableException(error.type.name, id);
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
          if (!resumed) throw CaptureUnavailableException('pipeline_busy', id);
        case 'failed':
          unawaited(_discardQuietly(id));
          throw CaptureUnavailableException(json['error_code'] as String?);
      }
      await Future<void>.delayed(pollInterval);
    }
    throw CaptureUnavailableException('timeout', id);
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
        throw const CaptureUnavailableException('gone');
      }
      throw CaptureUnavailableException(error.type.name, sessionId);
    }
    final errorCode = json['error_code'] as String?;
    if (json['status'] == 'failed' && errorCode != 'pipeline_busy') {
      unawaited(_discardQuietly(sessionId));
      throw CaptureUnavailableException(errorCode);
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
    Map<String, double> valuesCm,
  ) async => _session(
    await _create(<String, Object?>{
      'method': 'manual',
      'measurements': <Map<String, Object?>>[
        for (final MapEntry(key: name, :value) in valuesCm.entries)
          <String, Object?>{'name': name, 'value_cm': value},
      ],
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
    ResponseType type,
  ) async {
    final created = await _dio.post<Map<String, dynamic>>(
      '$_sessionPath/$sessionId/exports',
      data: <String, Object?>{'format': format},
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
  Future<Uint8List> exportSessionPdf(String sessionId) async {
    final response = await _export<List<int>>(
      sessionId,
      'pdf',
      ResponseType.bytes,
    );
    return Uint8List.fromList(response.data!);
  }
}
