import 'dart:io';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/data/upload_failure.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/domain/media_refusal.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

/// A file the person picked or the app bundles: absolute device path, bundled
/// asset path, or a served `/social/` seed path.
class UploadSource {
  const UploadSource(this.path);

  final String path;

  Future<List<int>> bytes() async {
    if (path.startsWith('http://') || path.startsWith('https://')) {
      final response = await Dio().get<List<int>>(
        path,
        options: Options(responseType: ResponseType.bytes),
      );
      return response.data!;
    }
    if (isSeedMediaPath(path)) return seedMediaBytes(path);
    if (path.startsWith('/')) return File(path).readAsBytes();
    return (await rootBundle.load(path)).buffer.asUint8List();
  }

  String get filename => path.split('/').last.split('?').first;

  String get _extension {
    final name = filename;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot).toLowerCase();
  }

  String get mimeType => switch (_extension) {
    '.png' => 'image/png',
    '.webp' => 'image/webp',
    '.mp4' => 'video/mp4',
    '.mov' => 'video/quicktime',
    _ => 'image/jpeg',
  };
}

/// What the person chose for a clip: the part kept (seconds into the source),
/// the cover frame (seconds into the kept part) or a cover picture of their
/// own. The upload service cuts and takes the still; all null sends the whole
/// clip with the default still.
class ClipChoices {
  const ClipChoices({this.start, this.end, this.coverAt, this.coverPath});

  final Duration? start;
  final Duration? end;
  final Duration? coverAt;
  final String? coverPath;

  /// The text parts of the upload, in seconds with millisecond precision.
  Map<String, String> get fields => <String, String>{
    if (start != null) 'trim_start': _seconds(start!),
    if (end != null) 'trim_end': _seconds(end!),
    if (coverAt != null) 'cover_at': _seconds(coverAt!),
  };

  static String _seconds(Duration d) =>
      (d.inMilliseconds / 1000).toStringAsFixed(3);
}

/// The media upload flow of the social set: reserve a batch with
/// `POST /media/tickets`, send the file to the ticket's upload URL with the
/// `Upload-Ticket` header, then poll `GET /media/batches/{id}` until the gate
/// accepts it. Returns the ready media id.
///
/// The safety check scales to zero (ruling C50): the first upload after a
/// quiet spell waits for it to start (52 to 67 s measured on staging). The
/// gateway answers 503 `moderation_unavailable` at once while the instance
/// starts, so the same file goes again with the same ticket every
/// [safetyRetry] until [safetyWait] has passed since the first refusal;
/// after that the 503 stands.
class MediaUploader {
  MediaUploader(
    this._dio, {
    this.pollEvery = const Duration(seconds: 1),
    this.safetyWait = const Duration(seconds: 120),
    this.safetyRetry = const Duration(seconds: 15),
    Dio? uploadDio,
  }) : _uploadDio = uploadDio ?? Dio();

  final Dio _dio;
  final Dio _uploadDio;
  final Duration pollEvery;
  final Duration safetyWait;
  final Duration safetyRetry;

  static const int _maxPolls = 60;

  /// [onProgress] gets the sent share (0 to 1) while the file goes up;
  /// [onSafetyCheckStarting] fires each time the safety check is found
  /// starting and the file is about to go again; [onChecking] fires once it
  /// is up and the gate is judging it.
  Future<String> upload(
    UploadSource source, {
    required String kind,
    void Function(double fraction)? onProgress,
    void Function()? onSafetyCheckStarting,
    void Function()? onChecking,
    ClipChoices? choices,
  }) => _failing(() async {
    final ticket = await mapApiErrors(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/media/tickets',
        data: <String, Object?>{'kind': kind, 'count': 1},
      ),
    );
    final batch = ticket.data!;
    final upload = mapOf(batch['upload']);
    final fields = (upload['fields'] as List<dynamic>? ?? <dynamic>['images'])
        .cast<String>();
    final field = fields.isEmpty ? 'images' : fields.first;
    final bytes = await source.bytes();
    final cover = choices?.coverPath == null
        ? null
        : UploadSource(choices!.coverPath!);
    final coverBytes = cover == null ? null : await cover.bytes();
    // A multipart body is read once, so each send builds its own.
    FormData body() => FormData.fromMap(<String, Object?>{
      ...?choices?.fields,
      field: MultipartFile.fromBytes(
        bytes,
        filename: source.filename,
        contentType: DioMediaType.parse(source.mimeType),
      ),
      if (cover != null)
        'cover': MultipartFile.fromBytes(
          coverBytes!,
          filename: cover.filename,
          contentType: DioMediaType.parse(cover.mimeType),
        ),
    });
    await _throughColdStart(
      // The upload service is a separate origin: no bearer, only the ticket.
      () => _uploadDio.post<void>(
        upload['url']! as String,
        data: body(),
        options: Options(
          headers: <String, Object?>{'Upload-Ticket': upload['ticket']},
          validateStatus: (status) => status != null && status < 300,
        ),
        onSendProgress: onProgress == null
            ? null
            : (sent, total) {
                if (total > 0) onProgress(sent / total);
              },
      ),
      onSafetyCheckStarting,
    );
    onChecking?.call();
    return _ready(batch['id']! as String);
  });

  /// Sends again while the safety check starts, every [safetyRetry] until
  /// [safetyWait] has passed since the first 503; then the 503 stands.
  Future<void> _throughColdStart(
    Future<void> Function() send,
    void Function()? onSafetyCheckStarting,
  ) async {
    DateTime? deadline;
    for (;;) {
      try {
        await send();
        return;
      } on DioException catch (error) {
        if (!_safetyCheckStarting(error)) rethrow;
        deadline ??= DateTime.now().add(safetyWait);
        if (DateTime.now().add(safetyRetry).isAfter(deadline)) rethrow;
        onSafetyCheckStarting?.call();
        await Future<void>.delayed(safetyRetry);
      }
    }
  }

  /// Runs an upload and throws its failure as an [UploadFailure], so every
  /// screen reads the same kinds. A gate refusal of a composer batch stays a
  /// [MediaRefusedException] (it names the photo), and a 403 or 404 of the
  /// ticket call stays what the screens already read (the person may not
  /// post here).
  static Future<T> _failing<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on MediaRefusedException {
      rethrow;
    } on Object catch (error) {
      if (error is NoAccessError || error is NotFoundError) rethrow;
      throw uploadFailureOf(error);
    }
  }

  /// A composer batch: one ticket for every file in [sources], all files in
  /// one multipart upload, then the ready media ids in the order sent. A
  /// photo the gate refuses throws [MediaRefusedException] naming its index;
  /// nothing of the batch is kept.
  ///
  /// [ticketPath] names another ticket route (a chat's attachment tickets
  /// take only a count).
  Future<List<String>> uploadAll(
    List<UploadSource> sources, {
    String kind = 'post',
    String? ticketPath,
    void Function()? onSafetyCheckStarting,
  }) => _failing(() async {
    final ticket = await mapApiErrors(
      () => _dio.post<Map<String, dynamic>>(
        ticketPath ?? '/api/v1/media/tickets',
        data: <String, Object?>{
          if (ticketPath == null) 'kind': kind,
          'count': sources.length,
        },
      ),
    );
    final batch = ticket.data!;
    final upload = mapOf(batch['upload']);
    final fields = (upload['fields'] as List<dynamic>? ?? <dynamic>['images'])
        .cast<String>();
    final field = fields.isEmpty ? 'images' : fields.first;
    final form = FormData();
    for (final source in sources) {
      form.files.add(
        MapEntry<String, MultipartFile>(
          field,
          MultipartFile.fromBytes(
            await source.bytes(),
            filename: source.filename,
            contentType: DioMediaType.parse(source.mimeType),
          ),
        ),
      );
    }
    try {
      await _throughColdStart(
        // The upload service is a separate origin: no bearer, only the
        // ticket. A multipart body is read once, so each send builds its own.
        () => _uploadDio.post<void>(
          upload['url']! as String,
          data: form.clone(),
          options: Options(
            headers: <String, Object?>{'Upload-Ticket': upload['ticket']},
            validateStatus: (status) => status != null && status < 300,
          ),
        ),
        onSafetyCheckStarting,
      );
    } on DioException catch (error) {
      final refused = _refusalOf(error.response?.data);
      if (refused != null) throw refused;
      rethrow;
    }
    return _readyAll(batch['id']! as String, sources.length);
  });

  /// The gate's 422 `{error: {code: refused_*, message, details: {index,
  /// appeal_token?}}}` as the refusal it names; null for any other answer.
  static MediaRefusedException? _refusalOf(Object? body) {
    if (body is! Map || body['error'] is! Map) return null;
    final error = body['error'] as Map;
    final code = error['code'];
    if (code is! String || !MediaRefusal.codes.contains(code)) return null;
    final details = error['details'] is Map
        ? error['details'] as Map
        : const <String, Object?>{};
    return MediaRefusedException(
      index: details['index'] is int ? details['index'] as int : null,
      refusal: MediaRefusal(
        code: code,
        message: error['message'] as String? ?? '',
        appealToken: details['appeal_token'] as String?,
      ),
    );
  }

  Future<List<String>> _readyAll(String batchId, int count) async {
    for (var poll = 0; poll < _maxPolls; poll++) {
      final response = await mapApiErrors(
        () => _dio.get<Map<String, dynamic>>('/api/v1/media/batches/$batchId'),
      );
      final data = response.data!;
      if (data['status'] == 'refused') throw _refusedOnPoll(data);
      if (data['status'] == 'ready') {
        final items = listOf(data['items']);
        if (items.length == count) {
          return <String>[for (final item in items) item['id']! as String];
        }
      }
      await Future<void>.delayed(pollEvery);
    }
    throw UploadFailure(
      UploadFailureKind.unavailable,
      status: 202,
      code: 'timeout',
    );
  }

  /// A batch the gate refused after it was sent: the poll's `moderation`
  /// names the outcome and the sentence the person sees.
  static UploadFailure _refusedOnPoll(Map<String, dynamic> batch) {
    final moderation = mapOf(batch['moderation']);
    final outcome = moderation['outcome'];
    final message = moderation['message'];
    return UploadFailure(
      UploadFailureKind.refused,
      message: message is String ? message : '',
      status: 422,
      code: outcome is String && outcome.isNotEmpty ? outcome : 'refused',
    );
  }

  /// The gateway's 503 when the safety check did not answer (it fails
  /// closed, and answers at once while the instance starts).
  static bool _safetyCheckStarting(DioException error) {
    if (error.response?.statusCode != 503) return false;
    final data = error.response?.data;
    if (data is! Map) return false;
    final envelope = data['error'];
    if (envelope is! Map) return false;
    final details = envelope['details'];
    return details is Map && details['reason'] == 'moderation_unavailable';
  }

  Future<String> _ready(String batchId) async {
    for (var poll = 0; poll < _maxPolls; poll++) {
      final response = await mapApiErrors(
        () => _dio.get<Map<String, dynamic>>('/api/v1/media/batches/$batchId'),
      );
      final data = response.data!;
      switch (data['status']) {
        case 'ready':
          final items = listOf(data['items']);
          if (items.isNotEmpty) return items.first['id']! as String;
        case 'refused':
          throw _refusedOnPoll(data);
      }
      await Future<void>.delayed(pollEvery);
    }
    throw UploadFailure(
      UploadFailureKind.unavailable,
      status: 202,
      code: 'timeout',
    );
  }
}
