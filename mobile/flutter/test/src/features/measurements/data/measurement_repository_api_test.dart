import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_api.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:apparule/src/features/measurements/domain/measurement_exception.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/stub_dio.dart';

Map<String, dynamic> _session({
  String id = 's-1',
  String status = 'pending_save',
  List<Map<String, dynamic>>? measurements,
  Map<String, dynamic>? qc,
  Map<String, dynamic>? pipelineMeta,
  String? errorCode,
}) => {
  'id': id,
  'method': 'anny_fit_v1',
  'status': status,
  'input_height_cm': 159.1,
  'created_at': '2026-12-05T10:00:00Z',
  'measurements':
      measurements ??
      [
        {
          'id': 'm-1',
          'name': 'bust',
          'value_cm': 90.6,
          'source': 'pipeline',
          'confidence': 0.9,
        },
      ],
  'qc': ?qc,
  'pipeline_meta': ?pipelineMeta,
  'error_code': ?errorCode,
};

Map<String, dynamic> _error(String code, [Map<String, dynamic>? details]) => {
  'error': {'code': code, 'message': code, 'details': details ?? {}},
};

final _photo = CapturePhoto(bytes: Uint8List.fromList(utf8.encode('photo')));

void main() {
  late Dio dio;
  late Dio uploads;
  late StubAdapter api;
  late StubAdapter uploadAdapter;
  late List<Map<String, dynamic>> sessionReads;
  var created = 0;
  Map<String, dynamic>? createError;
  ResponseBody Function(RequestOptions)? uploadReply;
  var readsFail = false;

  MeasurementRepositoryApi build({
    Duration safetyWait = const Duration(seconds: 120),
    Duration safetyRetry = Duration.zero,
  }) => MeasurementRepositoryApi(
    dio: dio,
    uploadDio: uploads,
    pollInterval: Duration.zero,
    processingTimeout: const Duration(seconds: 5),
    safetyWait: safetyWait,
    safetyRetry: safetyRetry,
    networkRetries: const <Duration>[
      Duration.zero,
      Duration.zero,
      Duration.zero,
    ],
  );
  var createReply = <String, dynamic>{};

  setUp(() {
    created = 0;
    readsFail = false;
    createReply = <String, dynamic>{};
    createError = null;
    uploadReply = null;
    sessionReads = [
      _session(status: 'processing'),
      _session(status: 'processing'),
      _session(),
    ];
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
    uploads = Dio();
    api = StubAdapter((options, body) {
      final path = options.path;
      if ((path == '/api/v1/me/sessions' ||
              path == '/api/v1/designer/clients/c-1/sessions') &&
          options.method == 'POST') {
        if (createError != null) {
          final error = createError!;
          createError = null;
          return stubJson(403, error);
        }
        created++;
        if (createReply.isNotEmpty) return stubJson(201, createReply);
        return stubJson(201, {
          ..._session(status: 'awaiting_upload', measurements: []),
          'upload': {
            'ticket': 'tk-1',
            'url': 'https://uploads.example.com/api/v1/uploads',
          },
        });
      }
      if (path == '/api/v1/sessions/s-1' && options.method == 'GET') {
        if (readsFail) return stubJson(502, _error('bad_gateway'));
        return stubJson(
          200,
          sessionReads.length > 1 ? sessionReads.removeAt(0) : sessionReads[0],
        );
      }
      if (options.method == 'DELETE') return stubJson(204, {});
      if (path.endsWith('/save')) {
        return stubJson(200, _session(status: 'complete'));
      }
      if (path.endsWith('/exports')) {
        return stubJson(201, {'url': 'https://files.example.com/x.csv'});
      }
      if (path == '/api/v1/consent' || path == '/api/v1/me') {
        return stubJson(200, {});
      }
      return stubJson(404, _error('not_found'));
    });
    uploadAdapter = StubAdapter((options, body) {
      if (options.uri.host == 'files.example.com') {
        return ResponseBody.fromString('Measurement,Inches\nBust,35.7\n', 200);
      }
      final custom = uploadReply;
      if (custom != null) return custom(options);
      return stubJson(202, {});
    });
    dio.httpClientAdapter = api;
    uploads.httpClientAdapter = uploadAdapter;
  });

  test('a designer capturing for a client creates it in their book, with the '
      'weight (R21, R38)', () async {
    final repo = MeasurementRepositoryApi(
      dio: dio,
      uploadDio: uploads,
      pollInterval: Duration.zero,
      processingTimeout: const Duration(seconds: 5),
      captureTarget: () => 'c-1',
    );
    await repo.submitCapture(
      front: _photo,
      side: _photo,
      userHeightCm: 170,
      userWeightKg: 68.5,
      template: MeasurementTemplate.women,
    );
    final create = api.requests.firstWhere((r) => r.options.method == 'POST');
    expect(create.options.path, '/api/v1/designer/clients/c-1/sessions');
    expect(jsonDecode(create.body), <String, Object?>{
      'input_height_cm': 170.0,
      'input_weight_kg': 68.5,
    });
  });

  Future<MeasurementSession> submit() => build().submitCapture(
    front: _photo,
    side: _photo,
    userHeightCm: 159.1,
    template: MeasurementTemplate.women,
  );

  test(
    'a capture creates the session, uploads both photos and waits',
    () async {
      final session = await submit();

      expect(session.status, SessionStatus.pendingSave);
      expect(session.method, 'anny_fit_v1');
      expect(session.measurements.single.valueCm, 90.6);
      final create = api.requests.first;
      expect(create.options.headers['Idempotency-Key'], isNotEmpty);
      expect(jsonDecode(create.body), {'input_height_cm': 159.1});
      final upload = uploadAdapter.requests.single;
      expect(upload.options.uri.toString(), contains('uploads.example.com'));
      expect(upload.options.headers['Upload-Ticket'], 'tk-1');
      expect(upload.body, contains('name="image_front"'));
      expect(upload.body, contains('name="image_side"'));
      expect(
        api.requests.where((r) => r.options.path == '/api/v1/sessions/s-1'),
        hasLength(3),
      );
    },
  );

  test(
    'a manual entry sends the height and weight typed with it (R130)',
    () async {
      await build().saveManualEntry(
        <String, double>{'waist': 70, 'bust': 90},
        heightCm: 168,
        weightKg: 62.5,
      );
      expect(jsonDecode(api.requests.first.body), {
        'method': 'manual',
        'measurements': [
          {'name': 'waist', 'value_cm': 70.0},
          {'name': 'bust', 'value_cm': 90.0},
        ],
        'input_height_cm': 168.0,
        'input_weight_kg': 62.5,
      });
      await build().saveManualEntry(<String, double>{'waist': 70});
      expect(jsonDecode(api.requests.last.body), {
        'method': 'manual',
        'measurements': [
          {'name': 'waist', 'value_cm': 70.0},
        ],
      });
    },
  );

  test(
    'a given weight rides the create call and an empty one does not',
    () async {
      final session = await build().submitCapture(
        front: _photo,
        side: _photo,
        userHeightCm: 159.1,
        userWeightKg: 62.5,
        template: MeasurementTemplate.women,
      );
      expect(session.weightMissing, isTrue, reason: 'the stub echoes none');
      expect(jsonDecode(api.requests.first.body), {
        'input_height_cm': 159.1,
        'input_weight_kg': 62.5,
      });
    },
  );

  test('the height flag is read from pipeline_meta.qc', () async {
    sessionReads = [
      _session(
        pipelineMeta: {
          'qc': {'thresholds_version': '1', 'height_suspect': true},
        },
      ),
    ];
    final flagged = await submit();
    expect(flagged.heightSuspect, isTrue);

    sessionReads = [
      _session(
        pipelineMeta: {
          'qc': {'thresholds_version': '1', 'height_suspect': false},
        },
      ),
    ];
    expect((await submit()).heightSuspect, isFalse);

    sessionReads = [_session()];
    expect((await submit()).heightSuspect, isFalse);
  });

  test('a relative ticket url resolves against the API origin', () async {
    api = StubAdapter((options, body) {
      if (options.method == 'POST') {
        return stubJson(201, {
          ..._session(status: 'awaiting_upload'),
          'upload': {'ticket': 'tk-1', 'url': '/api/v1/uploads'},
        });
      }
      return stubJson(200, _session());
    });
    dio.httpClientAdapter = api;
    await submit();
    expect(
      uploadAdapter.requests.single.options.uri.toString(),
      'https://api.example.com/api/v1/uploads',
    );
  });

  test('consent_required records both documents and retries once', () async {
    createError = _error('consent_required');
    await submit();

    final paths = [for (final r in api.requests) r.options.path];
    expect(paths.where((p) => p == '/api/v1/consent'), hasLength(2));
    expect(created, 1);
    expect(
      jsonDecode(
        api.requests
            .firstWhere((r) => r.options.path == '/api/v1/consent')
            .body,
      ),
      {'document': 'tos', 'version': '1'},
    );
  });

  test('template_required sets the template and retries', () async {
    createError = _error('template_required');
    await submit();

    final patch = api.requests.firstWhere((r) => r.options.method == 'PATCH');
    expect(jsonDecode(patch.body), {'measurement_template': 'women'});
    expect(created, 1);
  });

  test('failed_qc throws the code and pose and deletes the session', () async {
    sessionReads = [
      _session(
        status: 'failed_qc',
        qc: {'code': 'not_side_profile', 'pose': 'side'},
      ),
    ];

    await expectLater(
      submit(),
      throwsA(
        isA<CaptureQcException>()
            .having((e) => e.code, 'code', 'not_side_profile')
            .having((e) => e.pose, 'pose', CapturePose.side),
      ),
    );
    for (var turn = 0; turn < 20; turn++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(api.requests.any((r) => r.options.method == 'DELETE'), isTrue);
  });

  test('an unknown qc code reads as not_measurable', () async {
    sessionReads = [
      _session(status: 'failed_qc', qc: {'code': 'new_code', 'pose': 'front'}),
    ];

    await expectLater(
      submit(),
      throwsA(
        isA<CaptureQcException>().having(
          (e) => e.code,
          'code',
          'not_measurable',
        ),
      ),
    );
  });

  test('an undecodable photo names its pose', () async {
    uploadReply = (_) =>
        stubJson(422, _error('undecodable_image', {'pose': 'side'}));

    await expectLater(
      submit(),
      throwsA(
        isA<CaptureQcException>()
            .having((e) => e.code, 'code', 'undecodable_image')
            .having((e) => e.pose, 'pose', CapturePose.side),
      ),
    );
  });

  test('a photo the safety check refused is retaken on its pose', () async {
    uploadReply = (_) => stubJson(
      422,
      _error('refused_unsafe', {
        'outcome': 'refused_unsafe',
        'index': 1,
        'pose': 'side',
      }),
    );

    await expectLater(
      submit(),
      throwsA(
        isA<CaptureQcException>()
            .having((e) => e.code, 'code', 'refused_unsafe')
            .having((e) => e.pose, 'pose', CapturePose.side),
      ),
    );
  });

  test('an unavailable gateway or a failed pipeline can be retried', () async {
    uploadReply = (_) => stubJson(503, _error('service_unavailable'));
    await expectLater(submit(), throwsA(isA<CaptureUnavailableException>()));

    uploadReply = null;
    sessionReads = [_session(status: 'failed', errorCode: 'pipeline_busy')];
    await expectLater(
      submit(),
      throwsA(
        isA<CaptureUnavailableException>()
            .having((e) => e.reason, 'reason', 'pipeline_busy')
            // The photos uploaded: a failed measuring is not a lost upload.
            .having((e) => e.problem, 'problem', CaptureProblem.measuring),
      ),
    );
  });

  test('a capture still processing past the wait failed measuring', () async {
    sessionReads = [_session(status: 'processing')];
    await expectLater(
      submit(),
      throwsA(
        isA<CaptureUnavailableException>().having(
          (e) => e.problem,
          'problem',
          CaptureProblem.measuring,
        ),
      ),
    );
  });

  test('a result that cannot be read is not a lost upload', () async {
    readsFail = true;
    await expectLater(
      submit(),
      throwsA(
        isA<CaptureUnavailableException>().having(
          (e) => e.problem,
          'problem',
          CaptureProblem.resultsUnreachable,
        ),
      ),
    );
    expect(
      api.requests.where(
        (r) => r.options.method == 'GET' && r.options.path.endsWith('/s-1'),
      ),
      hasLength(5),
    );
  });

  test('an error the API answered is not a connection problem', () async {
    uploadReply = (_) => stubJson(500, _error('internal'));
    await expectLater(
      submit(),
      throwsA(
        isA<CaptureUnavailableException>().having(
          (e) => e.problem,
          'problem',
          CaptureProblem.server,
        ),
      ),
    );
  });

  group('what a capture can be answered before QC', () {
    Map<String, dynamic> coldGate() => {
      'error': {
        'code': 'service_unavailable',
        'message': 'Uploads are temporarily unavailable; try again shortly',
        'details': {'reason': 'moderation_unavailable', 'retry_after': 30},
      },
    };

    test('the photos go again while the safety check starts', () async {
      var sent = 0;
      var starting = 0;
      uploadReply = (_) =>
          ++sent <= 2 ? stubJson(503, coldGate()) : stubJson(202, {});
      final session = await build().submitCapture(
        front: _photo,
        side: _photo,
        userHeightCm: 159.1,
        template: MeasurementTemplate.women,
        onSafetyCheckStarting: () => starting++,
      );
      expect(session.status, SessionStatus.pendingSave);
      expect(sent, 3);
      expect(starting, 2);
      expect(created, 1, reason: 'the same ticket is used again');
    });

    test('the wait is bounded, then the safety check is unavailable', () async {
      var sent = 0;
      uploadReply = (_) {
        sent++;
        return stubJson(503, coldGate());
      };
      await expectLater(
        build(
          safetyWait: const Duration(milliseconds: 60),
          safetyRetry: const Duration(milliseconds: 20),
        ).submitCapture(
          front: _photo,
          side: _photo,
          userHeightCm: 159.1,
          template: MeasurementTemplate.women,
        ),
        throwsA(
          isA<CaptureUnavailableException>().having(
            (e) => e.problem,
            'problem',
            CaptureProblem.safetyUnavailable,
          ),
        ),
      );
      expect(sent, inInclusiveRange(2, 4));
    });

    test('another 503 is not waited on', () async {
      var sent = 0;
      uploadReply = (_) {
        sent++;
        return stubJson(503, _error('service_unavailable'));
      };
      await expectLater(
        submit(),
        throwsA(
          isA<CaptureUnavailableException>().having(
            (e) => e.problem,
            'problem',
            CaptureProblem.server,
          ),
        ),
      );
      expect(sent, 1);
    });

    test('an upload pause keeps the API sentence', () async {
      const sentence =
          'Several of your uploads were turned away, so uploads are paused '
          'for now. Try again in 42 minutes.';
      createError = {
        'error': {
          'code': 'uploads_paused',
          'message': sentence,
          'details': <String, dynamic>{},
        },
      };
      await expectLater(
        submit(),
        throwsA(
          isA<CaptureUnavailableException>()
              .having((e) => e.problem, 'problem', CaptureProblem.uploadsPaused)
              .having((e) => e.message, 'message', sentence),
        ),
      );
    });

    test('a capture limit or the daily quota keeps the API sentence', () async {
      const sentence = 'Daily upload limit reached. Try again in 5 hours.';
      createError = {
        'error': {
          'code': 'rate_limited',
          'message': sentence,
          'details': <String, dynamic>{},
        },
      };
      await expectLater(
        submit(),
        throwsA(
          isA<CaptureUnavailableException>()
              .having((e) => e.problem, 'problem', CaptureProblem.limited)
              .having((e) => e.message, 'message', sentence),
        ),
      );
    });

    test('a deployment without photo uploads says so', () async {
      createError = _error('capability_unavailable', {
        'capability': 'uploads_images',
      });
      await expectLater(
        submit(),
        throwsA(
          isA<CaptureUnavailableException>().having(
            (e) => e.problem,
            'problem',
            CaptureProblem.uploadsOff,
          ),
        ),
      );
    });

    test('a camera capture refused for the Privacy switch says so', () async {
      createError = _error('ai_processing_off', <String, dynamic>{});
      await expectLater(
        submit(),
        throwsA(
          isA<CaptureUnavailableException>().having(
            (e) => e.problem,
            'problem',
            CaptureProblem.photoProcessingOff,
          ),
        ),
      );
    });

    test('a safety refusal carries the gateway sentence', () async {
      const sentence =
          'This photo can’t be used for measuring. It may show nudity, '
          'violence or hateful symbols. Retake it in fitted clothes.';
      uploadReply = (_) => stubJson(422, {
        'error': {
          'code': 'refused_unsafe',
          'message': sentence,
          'details': {'pose': 'front'},
        },
      });
      await expectLater(
        submit(),
        throwsA(
          isA<CaptureQcException>().having(
            (e) => e.message,
            'message',
            sentence,
          ),
        ),
      );
    });

    test('a retried create past its upload sends nothing', () async {
      var sent = 0;
      uploadReply = (_) {
        sent++;
        return stubJson(202, {});
      };
      createReply = _session(status: 'processing', measurements: []);
      final session = await submit();
      expect(session.status, SessionStatus.pendingSave);
      expect(sent, 0);
    });
  });

  /// Whether a DELETE went out, after the turns the unawaited discard takes.
  Future<bool> deleted() async {
    for (var turn = 0; turn < 20; turn++) {
      await Future<void>.delayed(Duration.zero);
    }
    return api.requests.any((r) => r.options.method == 'DELETE');
  }

  test('a wait that runs out keeps the session, and its late result reaches '
      'the phone on resume', () async {
    sessionReads = [_session(status: 'processing')];
    final repository = MeasurementRepositoryApi(
      dio: dio,
      uploadDio: uploads,
      pollInterval: Duration.zero,
      processingTimeout: Duration.zero,
    );
    await expectLater(
      repository.submitCapture(
        front: _photo,
        side: _photo,
        userHeightCm: 159.1,
        template: MeasurementTemplate.women,
      ),
      throwsA(
        isA<CaptureUnavailableException>()
            .having((e) => e.reason, 'reason', 'timeout')
            .having((e) => e.sessionId, 'sessionId', 's-1'),
      ),
    );
    expect(await deleted(), isFalse);

    sessionReads = [_session(status: 'processing'), _session()];
    final session = await build().resumeCapture('s-1');
    expect(session.status, SessionStatus.pendingSave);
    expect(await deleted(), isFalse);
  });

  test('pipeline_busy keeps the session for a late result; a failed fit is '
      'discarded and resume says to send the photos again', () async {
    sessionReads = [_session(status: 'failed', errorCode: 'pipeline_busy')];
    await expectLater(
      submit(),
      throwsA(
        isA<CaptureUnavailableException>().having(
          (e) => e.sessionId,
          'sessionId',
          's-1',
        ),
      ),
    );
    expect(await deleted(), isFalse);

    sessionReads = [_session(status: 'failed', errorCode: 'pipeline_error')];
    await expectLater(
      submit(),
      throwsA(
        isA<CaptureUnavailableException>()
            .having((e) => e.reason, 'reason', 'pipeline_error')
            .having((e) => e.sessionId, 'sessionId', isNull),
      ),
    );
    expect(await deleted(), isTrue);

    await expectLater(
      build().resumeCapture('s-1'),
      throwsA(
        isA<CaptureUnavailableException>().having(
          (e) => e.sessionId,
          'sessionId',
          isNull,
        ),
      ),
    );
  });

  test('resume after pipeline_busy keeps the session and reads the result '
      'that lands late; nothing is sent again', () async {
    sessionReads = [_session(status: 'failed', errorCode: 'pipeline_busy')];
    await expectLater(
      submit(),
      throwsA(
        isA<CaptureUnavailableException>()
            .having((e) => e.reason, 'reason', 'pipeline_busy')
            .having((e) => e.sessionId, 'sessionId', 's-1'),
      ),
    );
    final uploadsBefore = uploadAdapter.requests.length;

    sessionReads = [
      _session(status: 'failed', errorCode: 'pipeline_busy'),
      _session(status: 'failed', errorCode: 'pipeline_busy'),
      _session(status: 'failed', errorCode: 'pipeline_busy'),
      _session(),
    ];
    final session = await build().resumeCapture('s-1');

    expect(session.status, SessionStatus.pendingSave);
    expect(session.measurements.single.valueCm, 90.6);
    expect(await deleted(), isFalse);
    expect(created, 1);
    expect(uploadAdapter.requests, hasLength(uploadsBefore));
  });

  test('resume of a session still pipeline_busy when the wait runs out keeps '
      'it for the next Continue', () async {
    sessionReads = [_session(status: 'failed', errorCode: 'pipeline_busy')];
    final repository = MeasurementRepositoryApi(
      dio: dio,
      uploadDio: uploads,
      pollInterval: Duration.zero,
      processingTimeout: Duration.zero,
    );

    await expectLater(
      repository.resumeCapture('s-1'),
      throwsA(
        isA<CaptureUnavailableException>().having(
          (e) => e.sessionId,
          'sessionId',
          's-1',
        ),
      ),
    );
    expect(await deleted(), isFalse);
    expect(created, 0);
  });

  test('the vault lists complete sessions with corrections applied', () async {
    api = StubAdapter((options, body) {
      return stubJson(200, {
        'items': [
          _session(),
          _session(
            id: 's-2',
            status: 'complete',
            measurements: [
              {
                'id': 'a',
                'name': 'bust',
                'value_cm': 90.0,
                'source': 'pipeline',
                'confidence': 0.9,
              },
              {
                'id': 'b',
                'name': 'bust',
                'value_cm': 92.0,
                'source': 'manual_correction',
                'confidence': null,
              },
            ],
          ),
        ],
        'next_cursor': null,
      });
    });
    dio.httpClientAdapter = api;
    final repository = build();

    final sessions = await repository.vaultSessions();

    expect(sessions.map((s) => s.id), ['s-2']);
    expect(sessions.single.measurements.single.valueCm, 92);
    expect(sessions.single.measurements.single.confidence, isNull);
    expect(await repository.lastInputHeightCm(), 159.1);
  });

  test('save, manual entry and the csv export use their routes', () async {
    final repository = build();

    final saved = await repository.saveSession('s-1');
    expect(saved.status, SessionStatus.complete);
    expect(await repository.exportSessionCsv('s-1'), startsWith('Measurement'));
    await repository.discardSession('s-1');

    final paths = [
      for (final r in api.requests) '${r.options.method} ${r.options.path}',
    ];
    expect(paths, contains('POST /api/v1/sessions/s-1/save'));
    expect(paths, contains('POST /api/v1/sessions/s-1/exports'));
    expect(paths, contains('DELETE /api/v1/sessions/s-1'));
  });

  test('the pdf export names the unit picked, else leaves it to the saved one', () async {
    final repository = build();

    await repository.exportSessionPdf('s-1', unit: MeasureUnit.cm);
    await repository.exportSessionPdf('s-1');

    final bodies = [
      for (final r in api.requests)
        if (r.options.path.endsWith('/exports')) jsonDecode(r.body),
    ];
    expect(bodies, [
      {'format': 'pdf', 'unit': 'cm'},
      {'format': 'pdf'},
    ]);
  });

  group('a lost connection (flows/vault.md §1: three tries, one key)', () {
    test('the capture goes again with the same key, then measures', () async {
      var drops = 2;
      final keys = <Object?>[];
      final adapter = api;
      dio.httpClientAdapter = _Dropping(adapter, () {
        if (drops > 0) {
          drops--;
          return true;
        }
        return false;
      }, keys);
      final session = await build().submitCapture(
        front: _photo,
        side: _photo,
        userHeightCm: 159.1,
        template: MeasurementTemplate.women,
        idempotencyKey: 'attempt-1',
      );
      expect(session.status, SessionStatus.pendingSave);
      expect(keys, <Object?>['attempt-1', 'attempt-1', 'attempt-1']);
    });

    test('after three more tries the network state stands', () async {
      final keys = <Object?>[];
      dio.httpClientAdapter = _Dropping(api, () => true, keys);
      await expectLater(
        submit(),
        throwsA(
          isA<CaptureUnavailableException>().having(
            (e) => e.problem,
            'problem',
            CaptureProblem.network,
          ),
        ),
      );
      expect(keys, hasLength(4));
      expect(keys.toSet(), hasLength(1), reason: 'one attempt, one key');
    });
  });
}

/// Drops the create request while `drop` says so (no answer at all, as when
/// the phone is offline), recording each create's Idempotency-Key.
class _Dropping implements HttpClientAdapter {
  _Dropping(this._inner, this._drop, this._keys);

  final HttpClientAdapter _inner;
  final bool Function() _drop;
  final List<Object?> _keys;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    if (options.path == '/api/v1/me/sessions' && options.method == 'POST') {
      _keys.add(options.headers['Idempotency-Key']);
      if (_drop()) throw const SocketException('Network is unreachable');
    }
    return _inner.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}
