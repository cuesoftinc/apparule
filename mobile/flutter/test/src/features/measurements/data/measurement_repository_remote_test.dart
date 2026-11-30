import 'dart:convert';
import 'dart:typed_data';

import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_remote.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:apparule/src/features/measurements/domain/measurement_exception.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockPersistenceService extends Mock implements PersistenceService {}

class _Adapter implements HttpClientAdapter {
  _Adapter(this._reply);

  final ResponseBody Function(RequestOptions options, String body) _reply;
  final List<({RequestOptions options, String body})> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bytes = <int>[
      if (requestStream != null)
        for (final chunk in await requestStream.toList()) ...chunk,
    ];
    final body = utf8.decode(bytes, allowMalformed: true);
    requests.add((options: options, body: body));
    return _reply(options, body);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

void main() {
  late _MockPersistenceService persistence;
  late Dio dio;

  setUp(() {
    persistence = _MockPersistenceService();
    when(() => persistence.readSessionToken())
        .thenAnswer((_) async => 'tok-test');
    when(() => persistence.clearSessionToken()).thenAnswer((_) async {});

    dio = Dio(
      BaseOptions(
        baseUrl: 'https://api.apparule.test',
      ),
    )..interceptors.add(
        ApparuleApiInterceptor(
          persistence: persistence,
        ),
      );
  });

  const sampleSessionJson = <String, dynamic>{
    'id': 'sess-1',
    'method': 'mediapipe_2d_v2',
    'status': 'complete',
    'input_height_cm': 168.0,
    'created_at': '2026-08-11T20:00:00.000Z',
    'measurements': [
      {
        'id': 'm-1',
        'name': 'shoulder',
        'value_cm': 42.5,
        'confidence': 0.93,
        'source': 'pipeline',
      },
      {
        'id': 'm-2',
        'name': 'bust',
        'value_cm': 96.5,
        'confidence': 0.90,
        'source': 'pipeline',
      },
    ],
  };

  group('vaultSessions and lastInputHeightCm', () {
    test('vaultSessions fetches, parses and sorts sessions newest first',
        () async {
      dio.httpClientAdapter = _Adapter((options, _) {
        expect(options.path, '/api/v1/me/sessions');
        return _json(200, {
          'items': [
            {
              ...sampleSessionJson,
              'id': 'sess-older',
              'created_at': '2026-08-01T12:00:00.000Z',
            },
            {
              ...sampleSessionJson,
              'id': 'sess-newer',
              'created_at': '2026-08-15T12:00:00.000Z',
            },
          ],
          'next_cursor': null,
        });
      });

      final repository = MeasurementRepositoryRemote(dio: dio);
      final sessions = await repository.vaultSessions();

      expect(sessions, hasLength(2));
      expect(sessions.first.id, 'sess-newer');
      expect(sessions.last.id, 'sess-older');
      expect(sessions.first.measurements, hasLength(2));
      expect(sessions.first.measurements.first.name, 'shoulder');
      expect(sessions.first.measurements.first.valueCm, 42.5);
    });

    test('lastInputHeightCm returns newest session height', () async {
      dio.httpClientAdapter = _Adapter((options, _) {
        return _json(200, {
          'items': [
            {
              ...sampleSessionJson,
              'input_height_cm': 175.5,
              'created_at': '2026-08-15T12:00:00.000Z',
            },
          ],
          'next_cursor': null,
        });
      });

      final repository = MeasurementRepositoryRemote(dio: dio);
      final height = await repository.lastInputHeightCm();

      expect(height, 175.5);
    });

    test('lastInputHeightCm returns null when vault is empty', () async {
      dio.httpClientAdapter = _Adapter((options, _) {
        return _json(200, {
          'items': <dynamic>[],
          'next_cursor': null,
        });
      });

      final repository = MeasurementRepositoryRemote(dio: dio);
      final height = await repository.lastInputHeightCm();

      expect(height, isNull);
    });
  });

  group('submitCapture workflow (create -> upload -> poll)', () {
    test('creates session, uploads two photos with ticket, and polls result',
        () async {
      var pollCount = 0;
      final adapter = _Adapter((options, body) {
        if (options.method == 'POST' &&
            options.path == '/api/v1/me/sessions') {
          expect(options.headers['Idempotency-Key'], isNotEmpty);
          final data = jsonDecode(body) as Map<String, dynamic>;
          expect(data['input_height_cm'], 168.0);

          return _json(201, {
            'id': 'sess-capture-1',
            'status': 'awaiting_upload',
            'upload': {
              'ticket': 'upl-ticket-123',
              'url': '/api/v1/uploads',
            },
          });
        }

        if (options.method == 'POST' && options.path == '/api/v1/uploads') {
          expect(options.headers['Upload-Ticket'], 'upl-ticket-123');
          expect(body, contains('front.jpg'));
          expect(body, contains('side.jpg'));
          return ResponseBody.fromString('', 202);
        }

        if (options.method == 'GET' &&
            options.path == '/api/v1/sessions/sess-capture-1') {
          pollCount++;
          if (pollCount == 1) {
            return _json(200, {
              'id': 'sess-capture-1',
              'status': 'processing',
            });
          }
          return _json(200, {
            ...sampleSessionJson,
            'id': 'sess-capture-1',
            'status': 'pending_save',
          });
        }

        throw StateError(
          'Unexpected request: ${options.method} ${options.path}',
        );
      });
      dio.httpClientAdapter = adapter;

      final repository = MeasurementRepositoryRemote(
        dio: dio,
        pollInterval: Duration.zero,
        uuidGenerator: () => 'fixed-uuid-1',
      );

      final front = CapturePhoto(bytes: Uint8List.fromList([1, 2, 3]));
      final side = CapturePhoto(bytes: Uint8List.fromList([4, 5, 6]));

      final result = await repository.submitCapture(
        front: front,
        side: side,
        userHeightCm: 168,
        template: MeasurementTemplate.women,
      );

      expect(result.id, 'sess-capture-1');
      expect(result.status, SessionStatus.pendingSave);
      expect(pollCount, 2);
    });

    test('throws CaptureQcException when polling returns failed_qc', () async {
      dio.httpClientAdapter = _Adapter((options, _) {
        if (options.method == 'POST' &&
            options.path == '/api/v1/me/sessions') {
          return _json(201, {
            'id': 'sess-qc-fail',
            'status': 'awaiting_upload',
            'upload': {
              'ticket': 't-1',
              'url': '/api/v1/uploads',
            },
          });
        }
        if (options.method == 'POST' && options.path == '/api/v1/uploads') {
          return ResponseBody.fromString('', 202);
        }
        if (options.method == 'GET' &&
            options.path == '/api/v1/sessions/sess-qc-fail') {
          return _json(200, {
            'id': 'sess-qc-fail',
            'status': 'failed_qc',
            'qc': {
              'code': 'poor_lighting',
              'pose': 'side',
              'message': 'Find better lighting',
            },
          });
        }
        throw StateError('Unexpected: ${options.method} ${options.path}');
      });

      final repository = MeasurementRepositoryRemote(
        dio: dio,
        pollInterval: Duration.zero,
      );

      final front = CapturePhoto(bytes: Uint8List.fromList([1]));
      final side = CapturePhoto(bytes: Uint8List.fromList([2]));

      expect(
        () => repository.submitCapture(
          front: front,
          side: side,
          userHeightCm: 165,
          template: MeasurementTemplate.women,
        ),
        throwsA(
          isA<CaptureQcException>()
              .having((e) => e.code, 'code', 'poor_lighting')
              .having((e) => e.pose, 'pose', CapturePose.side),
        ),
      );
    });

    test('throws ApiException when polling returns pipeline failure',
        () async {
      dio.httpClientAdapter = _Adapter((options, _) {
        if (options.method == 'POST' &&
            options.path == '/api/v1/me/sessions') {
          return _json(201, {
            'id': 'sess-pipeline-busy',
            'status': 'awaiting_upload',
            'upload': {'ticket': 't-1', 'url': '/api/v1/uploads'},
          });
        }
        if (options.method == 'POST' && options.path == '/api/v1/uploads') {
          return ResponseBody.fromString('', 202);
        }
        if (options.method == 'GET' &&
            options.path == '/api/v1/sessions/sess-pipeline-busy') {
          return _json(200, {
            'id': 'sess-pipeline-busy',
            'status': 'failed',
            'error_code': 'pipeline_busy',
            'message': 'Pipeline is busy',
          });
        }
        throw StateError('Unexpected: ${options.method} ${options.path}');
      });

      final repository = MeasurementRepositoryRemote(
        dio: dio,
        pollInterval: Duration.zero,
      );

      expect(
        () => repository.submitCapture(
          front: CapturePhoto(bytes: Uint8List.fromList([1])),
          side: CapturePhoto(bytes: Uint8List.fromList([2])),
          userHeightCm: 170,
          template: MeasurementTemplate.men,
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'pipeline_busy')
              .having((e) => e.message, 'message', 'Pipeline is busy'),
        ),
      );
    });
  });

  group('single-pose retake', () {
    test('requestRetakeTicket, uploadSinglePose, and retakeSinglePose succeed',
        () async {
      final adapter = _Adapter((options, body) {
        if (options.method == 'POST' &&
            options.path == '/api/v1/sessions/sess-1/poses/side/ticket') {
          return _json(200, {
            'upload': {
              'ticket': 'retake-ticket-99',
              'url': '/api/v1/uploads',
            },
          });
        }

        if (options.method == 'POST' && options.path == '/api/v1/uploads') {
          expect(options.headers['Upload-Ticket'], 'retake-ticket-99');
          expect(body, contains('side.jpg'));
          return ResponseBody.fromString('', 202);
        }

        if (options.method == 'GET' &&
            options.path == '/api/v1/sessions/sess-1') {
          return _json(200, {
            ...sampleSessionJson,
            'id': 'sess-1',
            'status': 'pending_save',
          });
        }

        throw StateError('Unexpected: ${options.method} ${options.path}');
      });
      dio.httpClientAdapter = adapter;

      final repository = MeasurementRepositoryRemote(
        dio: dio,
        pollInterval: Duration.zero,
      );

      final sidePhoto = CapturePhoto(bytes: Uint8List.fromList([10, 20]));
      final session = await repository.retakeSinglePose(
        sessionId: 'sess-1',
        pose: CapturePose.side,
        photo: sidePhoto,
      );

      expect(session.id, 'sess-1');
      expect(session.status, SessionStatus.pendingSave);
    });

    test('submitCapture automatically requests retake ticket on retried pose',
        () async {
      var createSessionsCalled = 0;
      var retakeTicketCalled = 0;

      dio.httpClientAdapter = _Adapter((options, body) {
        if (options.path == '/api/v1/me/sessions' &&
            options.method == 'POST') {
          createSessionsCalled++;
          return _json(201, {
            'id': 'sess-auto-retake',
            'status': 'awaiting_upload',
            'upload': {'ticket': 't-initial', 'url': '/api/v1/uploads'},
          });
        }

        if (options.path ==
                '/api/v1/sessions/sess-auto-retake/poses/side/ticket' &&
            options.method == 'POST') {
          retakeTicketCalled++;
          return _json(200, {
            'ticket': 't-retake-side',
            'url': '/api/v1/uploads',
          });
        }

        if (options.path == '/api/v1/uploads' && options.method == 'POST') {
          return ResponseBody.fromString('', 202);
        }

        if (options.path == '/api/v1/sessions/sess-auto-retake' &&
            options.method == 'GET') {
          if (retakeTicketCalled == 0) {
            // First submit: fail on side pose
            return _json(200, {
              'id': 'sess-auto-retake',
              'status': 'failed_qc',
              'qc': {
                'code': 'blurry',
                'pose': 'side',
              },
            });
          }
          // After retake: succeed
          return _json(200, {
            ...sampleSessionJson,
            'id': 'sess-auto-retake',
            'status': 'pending_save',
          });
        }

        throw StateError('Unexpected: ${options.method} ${options.path}');
      });

      final repository = MeasurementRepositoryRemote(
        dio: dio,
        pollInterval: Duration.zero,
      );

      final front = CapturePhoto(bytes: Uint8List.fromList([1, 1, 1]));
      final initialSide = CapturePhoto(bytes: Uint8List.fromList([2, 2, 2]));
      final freshSide = CapturePhoto(bytes: Uint8List.fromList([3, 3, 3]));

      // 1. Initial capture fails on side pose
      await expectLater(
        repository.submitCapture(
          front: front,
          side: initialSide,
          userHeightCm: 168,
          template: MeasurementTemplate.women,
        ),
        throwsA(isA<CaptureQcException>()),
      );
      expect(createSessionsCalled, 1);
      expect(retakeTicketCalled, 0);

      // 2. Resubmitting with the same front and fresh side automatically uses
      // single-pose retake!
      final result = await repository.submitCapture(
        front: front,
        side: freshSide,
        userHeightCm: 168,
        template: MeasurementTemplate.women,
      );

      expect(createSessionsCalled, 1); // No second create-session call!
      expect(retakeTicketCalled, 1);
      expect(result.id, 'sess-auto-retake');
      expect(result.status, SessionStatus.pendingSave);
    });
  });

  group('save, manual entry, delete and exports', () {
    test('saveSession calls /sessions/{id}/save and returns complete session',
        () async {
      dio.httpClientAdapter = _Adapter((options, _) {
        expect(options.method, 'POST');
        expect(options.path, '/api/v1/sessions/sess-save-1/save');
        return _json(200, {
          ...sampleSessionJson,
          'id': 'sess-save-1',
          'status': 'complete',
        });
      });

      final repository = MeasurementRepositoryRemote(dio: dio);
      final session = await repository.saveSession('sess-save-1');

      expect(session.id, 'sess-save-1');
      expect(session.status, SessionStatus.complete);
    });

    test('saveManualEntry sends manual measurements with Idempotency-Key',
        () async {
      dio.httpClientAdapter = _Adapter((options, body) {
        expect(options.method, 'POST');
        expect(options.path, '/api/v1/me/sessions');
        expect(options.headers['Idempotency-Key'], 'uuid-manual-1');
        final data = jsonDecode(body) as Map<String, dynamic>;
        expect(data['method'], 'manual');
        final rawList = data['measurements'] as List<dynamic>;
        final measurements = rawList.cast<Map<String, dynamic>>();
        expect(measurements, hasLength(2));
        expect(measurements[0]['name'], 'shoulder');
        expect(measurements[0]['value_cm'], 44);

        return _json(201, {
          'id': 'sess-manual-1',
          'method': 'manual',
          'status': 'complete',
          'created_at': '2026-08-11T20:00:00.000Z',
          'measurements': [
            {'id': 'm-1', 'name': 'shoulder', 'value_cm': 44.0},
            {'id': 'm-2', 'name': 'waist', 'value_cm': 80.0},
          ],
        });
      });

      final repository = MeasurementRepositoryRemote(
        dio: dio,
        uuidGenerator: () => 'uuid-manual-1',
      );

      final session = await repository.saveManualEntry({
        'shoulder': 44.0,
        'waist': 80.0,
      });

      expect(session.id, 'sess-manual-1');
      expect(session.method, 'manual');
      expect(session.isManual, isTrue);
      expect(session.measurements, hasLength(2));
    });

    test('discardSession and deleteSession call DELETE and absorb 404',
        () async {
      var deleteCount = 0;
      dio.httpClientAdapter = _Adapter((options, _) {
        expect(options.method, 'DELETE');
        expect(options.path, '/api/v1/sessions/sess-del-1');
        deleteCount++;
        if (deleteCount == 1) {
          return ResponseBody.fromString('', 204);
        }
        return ResponseBody.fromString('', 404);
      });

      final repository = MeasurementRepositoryRemote(dio: dio);

      await expectLater(
        repository.discardSession('sess-del-1'),
        completes,
      );
      await expectLater(
        repository.deleteSession('sess-del-1'),
        completes,
      );
      expect(deleteCount, 2);
    });

    test('exportSessionCsv decodes data URL and handles remote URL', () async {
      const csvContent = 'Measurement,Inches,Centimetres\nShoulder,16.8,42.7\n';
      final b64Csv = base64Encode(utf8.encode(csvContent));

      dio.httpClientAdapter = _Adapter((options, body) {
        if (options.path == '/api/v1/sessions/sess-data-url/exports') {
          return _json(200, {
            'format': 'csv',
            'url': 'data:text/csv;base64,$b64Csv',
          });
        }
        if (options.path == '/api/v1/sessions/sess-remote-url/exports') {
          return _json(200, {
            'format': 'csv',
            'url': 'https://cdn.apparule.test/export.csv',
          });
        }
        if (options.path == 'https://cdn.apparule.test/export.csv') {
          return ResponseBody.fromString(csvContent, 200);
        }
        throw StateError('Unexpected: ${options.method} ${options.path}');
      });

      final repository = MeasurementRepositoryRemote(dio: dio);

      final csv1 = await repository.exportSessionCsv('sess-data-url');
      expect(csv1, csvContent);

      final csv2 = await repository.exportSessionCsv('sess-remote-url');
      expect(csv2, csvContent);
    });

    test('exportSessionPdf decodes data URL and handles remote URL', () async {
      final samplePdfBytes = Uint8List.fromList([0x25, 0x50, 0x44, 0x46]);
      final b64Pdf = base64Encode(samplePdfBytes);

      dio.httpClientAdapter = _Adapter((options, _) {
        if (options.path == '/api/v1/sessions/sess-pdf-data/exports') {
          return _json(200, {
            'format': 'pdf',
            'url': 'data:application/pdf;base64,$b64Pdf',
          });
        }
        if (options.path == '/api/v1/sessions/sess-pdf-remote/exports') {
          return _json(200, {
            'format': 'pdf',
            'url': 'https://cdn.apparule.test/export.pdf',
          });
        }
        if (options.path == 'https://cdn.apparule.test/export.pdf') {
          return ResponseBody(
            Stream.value(samplePdfBytes),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/pdf'],
            },
          );
        }
        throw StateError('Unexpected: ${options.method} ${options.path}');
      });

      final repository = MeasurementRepositoryRemote(dio: dio);

      final pdf1 = await repository.exportSessionPdf('sess-pdf-data');
      expect(pdf1, samplePdfBytes);

      final pdf2 = await repository.exportSessionPdf('sess-pdf-remote');
      expect(pdf2, samplePdfBytes);
    });
  });
}
