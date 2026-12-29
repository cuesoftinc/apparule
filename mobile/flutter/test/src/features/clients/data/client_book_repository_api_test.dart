import 'dart:convert';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/features/clients/data/client_book_repository_api.dart';
import 'package:apparule/src/features/clients/domain/client_book.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/stub_dio.dart';

Map<String, Object?> _client({
  Map<String, Object?>? share,
  List<Object?> sessions = const <Object?>[],
}) => <String, Object?>{
  'id': 'c-1',
  'name': 'Zainab Bello',
  'contact': '+234 803',
  'notes': 'Prefers linen',
  'template': 'women',
  'origin': 'manual',
  'share': share,
  'measured_at': '2026-12-03T10:00:00Z',
  'session_count': sessions.length,
  'order_count': 2,
  'created_at': '2026-11-01T00:00:00Z',
  'updated_at': '2026-11-01T00:00:00Z',
  'latest': <Object?>[
    <String, Object?>{
      'id': 'm1',
      'session_id': 'x1',
      'name': 'waist',
      'value_cm': 74.5,
      'source': 'pipeline',
    },
    <String, Object?>{
      'id': 'm2',
      'session_id': 'x2',
      'name': 'hip',
      'value_cm': 98.0,
      'source': 'pipeline',
    },
  ],
  'sessions': sessions,
  'orders': <Object?>[
    <String, Object?>{
      'id': 'o-1',
      'order_number': 'APR-1042',
      'caption': 'Ankara skirt',
      'status': 'in_progress',
    },
  ],
};

void main() {
  late StubAdapter adapter;
  late ClientBookRepositoryApi repository;
  late Object reply;
  var status = 200;

  setUp(() {
    status = 200;
    reply = <String, Object?>{'items': <Object?>[]};
    adapter = StubAdapter((options, body) => stubJson(status, reply));
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'))
      ..httpClientAdapter = adapter;
    repository = ClientBookRepositoryApi(dio);
  });

  group('the book', () {
    test('asks for the search and the sort, and reads the clients', () async {
      reply = <String, Object?>{
        'items': <Object?>[_client()],
      };
      final clients = (await repository.clientsPage(
        query: ' zain ',
        sort: ClientSort.measured,
      )).items;
      final request = adapter.requests.single.options;
      expect(request.path, '/api/v1/designer/clients');
      expect(request.queryParameters['q'], 'zain');
      expect(request.queryParameters['sort'], 'measured');
      expect(clients.single.name, 'Zainab Bello');
      expect(clients.single.template, MeasurementTemplate.women);
      expect(clients.single.orderCount, 2);
      expect(clients.single.measuredAt, DateTime.utc(2026, 12, 3, 10));
    });

    test('sends no sort for the name order and no empty search', () async {
      await repository.clientsPage();
      final query = adapter.requests.single.options.queryParameters;
      expect(query.containsKey('q'), isFalse);
      expect(query.containsKey('sort'), isFalse);
    });

    test('reads a client with their sessions and orders', () async {
      reply = _client(
        share: <String, Object?>{
          'id': 's-1',
          'status': 'active',
          'requested_by': 'client',
          'username': 'kiki',
          'display_name': 'Kiki',
        },
        sessions: <Object?>[
          <String, Object?>{
            'id': 'x1',
            'source': 'shared',
            'method': 'manual',
            'status': 'complete',
            'input_height_cm': null,
            'input_weight_kg': null,
            'measurements': <Object?>[
              <String, Object?>{'id': 'm1', 'name': 'waist', 'value_cm': 74.5},
            ],
            'created_at': '2026-12-03T10:00:00Z',
          },
          <String, Object?>{
            'id': 'x2',
            'source': 'tailor',
            'method': 'mediapipe_2d_v2',
            'status': 'complete',
            'input_height_cm': 170.5,
            'input_weight_kg': 68.3,
            'measurements': <Object?>[],
            'created_at': '2026-12-01T10:00:00Z',
          },
        ],
      );
      final detail = await repository.client('c-1');
      expect(detail.client.linked, isTrue);
      expect(detail.client.share!.username, 'kiki');
      expect(detail.latest.first.valueCm, 74.5);
      // Filed as "pipeline" by the API: x1 was typed, x2 read from photos.
      expect(detail.latest.map((m) => m.source), <String>[
        'manual_correction',
        'pipeline',
      ]);
      expect(detail.sessions.first.fromClient, isTrue);
      expect(detail.sessions.last.inputWeightKg, 68.3);
      expect(detail.sessions.last.lessAccurate, isFalse);
      expect(detail.orders.single.orderNumber, 'APR-1042');
    });

    test('creates, edits and removes through the client routes', () async {
      reply = _client();
      await repository.create(
        const ClientInput(
          name: 'Zainab Bello',
          contact: '+234 803',
          template: MeasurementTemplate.men,
        ),
      );
      var request = adapter.requests.last;
      expect(request.options.method, 'POST');
      expect(jsonDecode(request.body), <String, Object?>{
        'name': 'Zainab Bello',
        'contact': '+234 803',
        'notes': '',
        'template': 'men',
      });
      await repository.update('c-1', const ClientInput(name: 'Zainab'));
      request = adapter.requests.last;
      expect(request.options.method, 'PATCH');
      expect(request.options.path, '/api/v1/designer/clients/c-1');
      await repository.remove('c-1');
      expect(adapter.requests.last.options.method, 'DELETE');
    });

    test('types tape values as a manual session with its own key', () async {
      reply = <String, Object?>{};
      await repository.addManualSession('c-1', <String, double>{'waist': 70});
      final request = adapter.requests.single;
      expect(request.options.path, '/api/v1/designer/clients/c-1/sessions');
      expect(jsonDecode(request.body), <String, Object?>{
        'method': 'manual',
        'measurements': <Object?>[
          <String, Object?>{'name': 'waist', 'value_cm': 70.0},
        ],
      });
      expect(request.options.headers['Idempotency-Key'], isNotEmpty);
    });

    test(
      'sends the height and weight typed beside the values (R130)',
      () async {
        reply = <String, Object?>{};
        await repository.addManualSession(
          'c-1',
          <String, double>{'waist': 70},
          heightCm: 172,
          weightKg: 70.5,
        );
        expect(jsonDecode(adapter.requests.single.body), <String, Object?>{
          'method': 'manual',
          'measurements': <Object?>[
            <String, Object?>{'name': 'waist', 'value_cm': 70.0},
          ],
          'input_height_cm': 172.0,
          'input_weight_kg': 70.5,
        });
      },
    );

    test(
      "another designer's client is not found; a refusal is typed",
      () async {
        status = 404;
        reply = <String, Object?>{
          'error': <String, Object?>{
            'code': 'not_found',
            'message': 'Not found',
          },
        };
        await expectLater(
          repository.client('c-9'),
          throwsA(isA<NotFoundError>()),
        );
        status = 403;
        reply = <String, Object?>{
          'error': <String, Object?>{
            'code': 'designer_profile_required',
            'message': 'Enable a designer profile',
          },
        };
        await expectLater(
          repository.clientsPage(),
          throwsA(isA<NoAccessError>()),
        );
      },
    );
  });

  group('consent by link', () {
    test('asks and cancels through the consent route', () async {
      reply = <String, Object?>{'channel': 'email'};
      await repository.askConsent('c-1', <String>['bust', 'waist']);
      var request = adapter.requests.last;
      expect(request.options.path, '/api/v1/designer/clients/c-1/consent');
      expect(request.options.method, 'POST');
      expect(jsonDecode(request.body), <String, Object?>{
        'measures': <String>['bust', 'waist'],
      });
      await repository.cancelConsent('c-1');
      request = adapter.requests.last;
      expect(request.options.method, 'DELETE');
    });

    test('reads the state and waits for an answer before measuring', () async {
      final pending = clientFromJson(<String, Object?>{
        ..._client(),
        'consent': <String, Object?>{
          'state': 'pending',
          'channel': 'sms',
          'measures': <String>['bust'],
          'requested_at': '2026-12-15T10:00:00Z',
          'expires_at': '2026-12-22T10:00:00Z',
        },
      });
      expect(pending.consent?.state, ConsentState.pending);
      expect(pending.awaitsConsent, isTrue);
      final granted = clientFromJson(<String, Object?>{
        ..._client(),
        'consent': <String, Object?>{
          'state': 'granted',
          'channel': 'email',
          'answered_by': 'parent',
        },
      });
      expect(granted.awaitsConsent, isFalse);
      expect(granted.consent?.answeredByParent, isTrue);
      expect(clientFromJson(_client()).awaitsConsent, isFalse);
      final inherited = clientFromJson(<String, Object?>{
        ..._client(),
        'consent': <String, Object?>{
          'state': 'needs_agreement',
          'channel': 'email',
          'inherited': true,
          'ask_again_after': '2026-12-22T10:00:00Z',
        },
      });
      expect(inherited.consent?.state, ConsentState.needsAgreement);
      expect(inherited.consent?.askAgainAfter, isNotNull);
      expect(inherited.awaitsConsent, isTrue);
    });
  });

  group('shares', () {
    test("asks and stops through the client's own route", () async {
      reply = _client();
      await repository.requestShare('c-1', 'kiki');
      var request = adapter.requests.last;
      expect(request.options.path, '/api/v1/designer/clients/c-1/share');
      expect(jsonDecode(request.body), <String, Object?>{'username': 'kiki'});
      await repository.stopShare('c-1');
      request = adapter.requests.last;
      expect(request.options.method, 'DELETE');
    });

    test(
      "sends the client their copy with the designer's confirmation",
      () async {
        reply = <String, Object?>{
          'channel': 'email',
          'sent_to': 'z***@example.com',
          'expires_at': '2026-12-25T00:00:00Z',
        };
        await repository.sendCopy('c-1');
        final request = adapter.requests.single;
        expect(request.options.method, 'POST');
        expect(request.options.path, '/api/v1/designer/clients/c-1/copy');
        expect(jsonDecode(request.body), <String, Object?>{
          'consent_confirmed': true,
        });
        await repository.revokeCopies('c-1');
        final stop = adapter.requests.last.options;
        expect(stop.method, 'DELETE');
        expect(stop.path, '/api/v1/designer/clients/c-1/copy');
      },
    );

    test('a client reads, shares, accepts and revokes', () async {
      final share = <String, Object?>{
        'id': 's-1',
        'status': 'pending',
        'requested_by': 'designer',
        'username': 'amara.designs',
        'display_name': 'Amara',
      };
      reply = <String, Object?>{
        'items': <Object?>[share],
      };
      final mine = (await repository.mySharesPage()).items;
      expect(mine.single.status, ShareStatus.pending);
      expect(mine.single.requestedByDesigner, isTrue);
      reply = share;
      await repository.shareWith('amara.designs');
      expect(jsonDecode(adapter.requests.last.body), <String, Object?>{
        'designer': 'amara.designs',
      });
      await repository.acceptShare('s-1');
      expect(
        adapter.requests.last.options.path,
        '/api/v1/me/measurement-shares/s-1/accept',
      );
      await repository.revokeShare('s-1');
      expect(adapter.requests.last.options.method, 'DELETE');
      status = 403;
      reply = <String, Object?>{
        'error': <String, Object?>{
          'code': 'minor_cannot_share',
          'message': 'no',
        },
      };
      await expectLater(
        repository.shareWith('amara.designs'),
        throwsA(isA<NoAccessError>()),
      );
    });
  });
}
