import 'dart:convert';
import 'dart:io';

import 'package:apparule/src/features/orders/data/order_repository_api.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/domain/order_exception.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/recording_dio.dart';
import '../../../../helpers/stub_dio.dart';

const _me = {'id': 'u-customer'};

Map<String, dynamic> _order({
  String id = 'r-1',
  String status = 'requested',
  String customer = 'u-customer',
  String createdAt = '2026-12-01T10:00:00Z',
}) => {
  'id': id,
  'order_number': 'APR-1042',
  'status': status,
  'created_at': createdAt,
  'notes': 'Hem at the knee',
  'budget_cents': 4000000,
  'quote_cents': 4000000,
  'currency': 'NGN',
  'due_at': '2026-12-20T00:00:00Z',
  'post': {'id': 'p-1', 'caption': 'Ankara gown', 'thumb_url': 'https://x/y'},
  'customer': {'id': customer, 'username': 'temi'},
  'designer': {'id': 'u-designer', 'username': 'iyabo.asooke'},
  'snapshot': {
    'values': {
      'method': 'scan',
      'measured_at': '2026-11-20T09:00:00Z',
      'measurements': [
        {
          'name': 'Bust',
          'value_cm': 90.5,
          'source': 'manual_correction',
          'less_certain': true,
          'to_floor': true,
        },
      ],
      'confirm_before_cut': true,
    },
  },
  'events': [
    {'kind': 'requested', 'actor': 'temi', 'created_at': createdAt},
  ],
  'delivery': {
    'recipient_name': 'Temitope Adeyemi',
    'phone': '+2348000000000',
    'line1': '1 Marina',
    'city': 'Lagos',
    'state': 'Lagos',
    'country': 'NG',
  },
  'payment': {
    'state': 'held',
    'amount_cents': 4000000,
    'platform_fee_cents': 400000,
  },
};

void main() {
  late StubAdapter adapter;
  late Dio dio;
  var designerForbidden = false;

  OrderRepositoryApi build() => OrderRepositoryApi(dio: dio);

  void useReply(StubReply reply) {
    adapter = StubAdapter(reply);
    dio.httpClientAdapter = adapter;
  }

  setUp(() {
    designerForbidden = false;
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
    useReply((options, body) {
      final path = options.path;
      if (path == '/api/v1/me') return stubJson(200, _me);
      if (path == '/api/v1/requests' && options.method == 'GET') {
        final role = options.queryParameters['role'];
        if (role == 'designer') {
          if (designerForbidden) return stubJson(403, {'error': 'forbidden'});
          return stubJson(200, {
            'items': [
              _order(
                id: 'r-2',
                customer: 'u-other',
                createdAt: '2026-12-03T10:00:00Z',
              ),
            ],
            'next_cursor': null,
          });
        }
        return stubJson(200, {
          'items': [_order()],
          'next_cursor': null,
        });
      }
      if (path.endsWith('/messages') && options.method == 'GET') {
        return stubJson(200, {
          'items': [
            {
              'id': 'm-2',
              'request_id': 'r-1',
              'author_id': 'u-designer',
              'body': 'Hello',
              'created_at': '2026-12-02T10:00:00Z',
            },
            {
              'id': 'm-1',
              'request_id': 'r-1',
              'author_id': 'u-customer',
              'body': 'Hi',
              'created_at': '2026-12-01T10:00:00Z',
            },
          ],
          'next_cursor': null,
        });
      }
      if (options.method == 'POST' && path.startsWith('/api/v1/posts/')) {
        return stubJson(201, _order());
      }
      if (options.method == 'POST' && path.endsWith('/messages')) {
        return stubJson(201, {
          'id': 'm-3',
          'request_id': 'r-1',
          'author_id': 'u-customer',
          'body': 'Thanks',
          'created_at': '2026-12-02T11:00:00Z',
        });
      }
      if (options.method == 'POST') return stubJson(200, _order());
      if (path.startsWith('/api/v1/requests/')) {
        return stubJson(200, _order(customer: 'u-other'));
      }
      return stubJson(404, {});
    });
  });

  Map<String, dynamic> posted(String suffix) {
    final request = adapter.requests.lastWhere(
      (r) => r.options.method == 'POST' && r.options.path.endsWith(suffix),
    );
    return jsonDecode(request.body) as Map<String, dynamic>;
  }

  test('ordersPage reads one role a page at a time', () async {
    final designer = (await build().ordersPage(OrderRole.designer)).items;
    final customer = (await build().ordersPage(OrderRole.customer)).items;

    expect(designer.map((o) => o.id), ['r-2']);
    expect(designer.single.viewerRole, OrderRole.designer);
    expect(customer.map((o) => o.id), ['r-1']);
    expect(customer.single.viewerRole, OrderRole.customer);
    final queries = adapter.requests
        .map((r) => r.options.queryParameters)
        .toList();
    expect(queries.map((q) => q['role']), ['designer', 'customer']);
    expect(queries.every((q) => q['limit'] == 20), isTrue);
    final first = customer.single;
    expect(first.status, OrderStatus.requested);
    expect(first.snapshot.measurements.single.valueCm, 90.5);
    expect(first.snapshot.measurements.single.source, 'manual_correction');
    expect(first.snapshot.measurements.single.lessCertain, isTrue);
    expect(first.snapshot.measurements.single.toFloor, isTrue);
    expect(first.snapshot.confirmBeforeCut, isTrue);
    expect(first.payment?.state, PaymentState.held);
    expect(first.delivery?.city, 'Lagos');
  });

  test('a 403 on the designer book reads as no designer orders', () async {
    designerForbidden = true;

    final designer = await build().ordersPage(OrderRole.designer);

    expect(designer.items, isEmpty);
    expect(designer.nextCursor, isNull);
  });

  test('order reads the viewer side off GET /me', () async {
    final order = await build().order('r-1');

    expect(order.viewerRole, OrderRole.designer);
  });

  test('an order names no currency the server did not name', () {
    final order = orderFromJson(
      {..._order()}..remove('currency'),
      OrderRole.designer,
    );

    expect(order.currency, isEmpty);
  });

  test("a quoted order carries the server's word on Paystack's fee", () {
    final json = _order(status: 'quoted');
    expect(orderFromJson(json, OrderRole.customer).feeRefunded, isFalse);
    expect(
      orderFromJson(
        <String, dynamic>{...json, 'fee_refunded': true},
        OrderRole.customer,
      ).feeRefunded,
      isTrue,
    );
  });

  test(
    'the refund opens on a paid or in-progress order with the sweep event',
    () {
      Map<String, dynamic> overdueJson(String status) => {
        ..._order(status: status),
        'events': [
          {
            'kind': 'requested',
            'actor': 'temi',
            'created_at': '2026-12-01T10:00:00Z',
          },
          {
            'kind': 'refund_open',
            'actor': 'system',
            'created_at': '2026-12-20T08:00:00Z',
          },
        ],
      };

      expect(
        orderFromJson(
          overdueJson('in_progress'),
          OrderRole.customer,
        ).refundOpen,
        isTrue,
      );
      expect(
        orderFromJson(overdueJson('paid'), OrderRole.customer).refundOpen,
        isTrue,
      );
      // Shipped orders no longer take the refund, and a plain order never did.
      expect(
        orderFromJson(overdueJson('shipped'), OrderRole.customer).refundOpen,
        isFalse,
      );
      expect(
        orderFromJson(
          _order(status: 'in_progress'),
          OrderRole.customer,
        ).refundOpen,
        isFalse,
      );
    },
  );

  test('an erased measurement copy reads with no method, date or values', () {
    final order = orderFromJson({
      ..._order(),
      'snapshot': {
        'values': {'measurements': <Object>[]},
      },
    }, OrderRole.designer);

    expect(order.snapshot.measurements, isEmpty);
    expect(order.snapshot.measuredAt, isNull);
    expect(order.snapshot.method, isEmpty);
  });

  test('messages mark the viewer own and sort oldest first', () async {
    final messages = await build().messages('r-1');

    expect(messages.map((m) => m.id), ['m-1', 'm-2']);
    expect(messages.map((m) => m.own), [true, false]);
  });

  test('sendMessage posts the body', () async {
    final sent = await build().sendMessage('r-1', 'Thanks');

    expect(sent.own, isTrue);
    expect(posted('/messages'), {'body': 'Thanks'});
  });

  test(
    'sendPhotos goes up through the order ticket and names the media id',
    () async {
      final uploads = RecordingDio(
        (o, b) => jsonReply(202, <String, Object?>{}),
      );
      final file = File('${Directory.systemTemp.path}/order_thread_photo.jpg')
        ..writeAsBytesSync(<int>[0, 1, 2]);
      addTearDown(file.deleteSync);
      useReply((options, body) {
        final path = options.path;
        if (path == '/api/v1/me') return stubJson(200, _me);
        if (path == '/api/v1/requests/r-1/attachments/tickets') {
          return stubJson(201, {
            'id': 'b1',
            'status': 'awaiting_upload',
            'items': <Object?>[],
            'upload': {
              'ticket': 'v1.t',
              'url': 'https://uploads.example.com/api/v1/uploads',
              'fields': ['images'],
            },
          });
        }
        if (path == '/api/v1/media/batches/b1') {
          return stubJson(200, {
            'status': 'ready',
            'items': [
              {'id': 'media-7'},
            ],
          });
        }
        if (path == '/api/v1/requests/r-1/messages') {
          return stubJson(201, {
            'id': 'm-4',
            'request_id': 'r-1',
            'author_id': 'u-customer',
            'body': 'Ivory, like this',
            'image_url': null,
            'attachments': [
              {'id': 'media-7', 'url': 'https://cdn.example.com/media-7.jpg'},
            ],
            'created_at': '2026-12-02T11:00:00Z',
          });
        }
        return stubJson(404, {});
      });
      final repository = OrderRepositoryApi(
        dio: dio,
        uploader: MediaUploader(
          dio,
          pollEvery: Duration.zero,
          uploadDio: uploads.dio,
        ),
      );

      final sent = await repository.sendPhotos(
        'r-1',
        <String>[file.path],
        body: ' Ivory, like this ',
      );

      expect(posted('/attachments/tickets'), {'count': 1});
      expect(uploads.requests.single.options.headers['Upload-Ticket'], 'v1.t');
      expect(posted('/messages'), {
        'media_ids': ['media-7'],
        'body': 'Ivory, like this',
      });
      expect(sent.own, isTrue);
      expect(sent.imageUrls, <String>['https://cdn.example.com/media-7.jpg']);
    },
  );

  test('a photo-only message sends no body key', () async {
    final uploads = RecordingDio((o, b) => jsonReply(202, <String, Object?>{}));
    final file = File('${Directory.systemTemp.path}/order_thread_only.jpg')
      ..writeAsBytesSync(<int>[0, 1, 2]);
    addTearDown(file.deleteSync);
    useReply((options, body) {
      final path = options.path;
      if (path == '/api/v1/me') return stubJson(200, _me);
      if (path.endsWith('/attachments/tickets')) {
        return stubJson(201, {
          'id': 'b1',
          'upload': {
            'ticket': 'v1.t',
            'url': 'https://uploads.example.com/api/v1/uploads',
            'fields': ['images'],
          },
        });
      }
      if (path == '/api/v1/media/batches/b1') {
        return stubJson(200, {
          'status': 'ready',
          'items': [
            {'id': 'media-8'},
          ],
        });
      }
      return stubJson(201, {
        'id': 'm-5',
        'request_id': 'r-1',
        'author_id': 'u-customer',
        'body': '',
        'image_url': 'https://cdn.example.com/media-8.jpg',
        'created_at': '2026-12-02T11:00:00Z',
      });
    });
    final repository = OrderRepositoryApi(
      dio: dio,
      uploader: MediaUploader(
        dio,
        pollEvery: Duration.zero,
        uploadDio: uploads.dio,
      ),
    );

    final sent = await repository.sendPhotos('r-1', <String>[file.path]);

    expect(posted('/messages'), {
      'media_ids': ['media-8'],
    });
    expect(sent.body, isEmpty);
    expect(sent.imageUrls, <String>['https://cdn.example.com/media-8.jpg']);
  });

  test('several photos go in one batch and one message, in order', () async {
    final uploads = RecordingDio((o, b) => jsonReply(202, <String, Object?>{}));
    final files = <File>[
      for (final name in <String>['a', 'b', 'c'])
        File('${Directory.systemTemp.path}/order_thread_multi_$name.jpg')
          ..writeAsBytesSync(<int>[0, 1, 2]),
    ];
    addTearDown(() {
      for (final file in files) {
        file.deleteSync();
      }
    });
    useReply((options, body) {
      final path = options.path;
      if (path == '/api/v1/me') return stubJson(200, _me);
      if (path == '/api/v1/requests/r-1/attachments/tickets') {
        return stubJson(201, {
          'id': 'b1',
          'upload': {
            'ticket': 'v1.t',
            'url': 'https://uploads.example.com/api/v1/uploads',
            'fields': ['images'],
          },
        });
      }
      if (path == '/api/v1/media/batches/b1') {
        return stubJson(200, {
          'status': 'ready',
          'items': [
            {'id': 'media-1'},
            {'id': 'media-2'},
            {'id': 'media-3'},
          ],
        });
      }
      return stubJson(201, {
        'id': 'm-6',
        'request_id': 'r-1',
        'author_id': 'u-customer',
        'body': 'Three angles',
        'image_url': 'https://cdn.example.com/media-1.jpg',
        'attachments': [
          {'id': 'media-1', 'url': 'https://cdn.example.com/media-1.jpg'},
          {'id': 'media-2', 'url': 'https://cdn.example.com/media-2.jpg'},
          {'id': 'media-3', 'url': 'https://cdn.example.com/media-3.jpg'},
        ],
        'created_at': '2026-12-02T11:00:00Z',
      });
    });
    final repository = OrderRepositoryApi(
      dio: dio,
      uploader: MediaUploader(
        dio,
        pollEvery: Duration.zero,
        uploadDio: uploads.dio,
      ),
    );

    final sent = await repository.sendPhotos('r-1', <String>[
      for (final file in files) file.path,
    ], body: 'Three angles');

    expect(posted('/attachments/tickets'), {'count': 3});
    expect(posted('/messages'), {
      'media_ids': ['media-1', 'media-2', 'media-3'],
      'body': 'Three angles',
    });
    expect(sent.imageUrls, <String>[
      'https://cdn.example.com/media-1.jpg',
      'https://cdn.example.com/media-2.jpg',
      'https://cdn.example.com/media-3.jpg',
    ]);
  });

  group('actions', () {
    test(
      'quote, decline, status, dispute and cancel use their routes',
      () async {
        final repository = build();

        await repository.quote('r-1', 4500000, dueAt: DateTime(2026, 12, 5));
        expect(posted('/quote'), {
          'quote_cents': 4500000,
          'due_at': '2026-12-05',
        });

        await repository.decline('r-1', DeclineReason.workload, note: 'busy');
        expect(posted('/decline'), {'reason': 'workload'});

        await repository.startProgress('r-1');
        expect(posted('/status'), {'status': 'in_progress'});

        await repository.ship('r-1', tracking: 'DHL-1');
        expect(posted('/status'), {'status': 'shipped', 'tracking': 'DHL-1'});

        await repository.openDispute(
          'r-1',
          DisputeReason.notReceived,
          detail: 'Never came',
        );
        expect(posted('/dispute'), {
          'reason': 'not_received',
          'detail': 'Never came',
        });

        await repository.openDispute('r-1', DisputeReason.overdue);
        expect(posted('/dispute'), {'reason': 'overdue'});

        await repository.confirmDelivery('r-1');
        await repository.cancel('r-1');
        final paths = adapter.requests.map((r) => r.options.path).toList();
        expect(
          paths,
          containsAll(<String>[
            '/api/v1/requests/r-1/confirm-delivery',
            '/api/v1/requests/r-1/cancel',
          ]),
        );
      },
    );
  });

  group('pay', () {
    OrderRepositoryApi buildPay({
      required List<Uri> opened,
      bool opens = true,
      Duration timeout = const Duration(milliseconds: 200),
    }) => OrderRepositoryApi(
      dio: dio,
      openCheckout: (url) async {
        opened.add(url);
        return opens;
      },
      payTimeout: timeout,
      payInterval: const Duration(milliseconds: 5),
    );

    Map<String, dynamic> checkout({String? url = 'https://pay.test/cs_1'}) => {
      ..._order(status: 'quoted'),
      'checkout': {
        'provider': 'stripe',
        'reference': 'apr_1_1',
        'amount_cents': 4000000,
        'currency': 'NGN',
        'url': ?url,
      },
    };

    void serve({
      required Map<String, dynamic> checkoutBody,
      required int Function() verifyStatus,
      required String Function() orderStatus,
    }) {
      useReply((options, body) {
        final path = options.path;
        if (path == '/api/v1/me') return stubJson(200, _me);
        if (path.endsWith('/pay')) return stubJson(200, checkoutBody);
        if (path.endsWith('/verify-payment')) {
          final status = verifyStatus();
          return stubJson(
            status,
            status == 200 ? {'status': 'pending'} : {'error': 'x'},
          );
        }
        if (path.startsWith('/api/v1/requests/')) {
          return stubJson(200, _order(status: orderStatus()));
        }
        return stubJson(404, {});
      });
    }

    test(
      'opens the hosted page, verifies, and returns the paid order',
      () async {
        var reads = 0;
        serve(
          checkoutBody: checkout(),
          verifyStatus: () => 200,
          orderStatus: () => ++reads < 3 ? 'quoted' : 'paid',
        );
        final opened = <Uri>[];

        final order = await buildPay(opened: opened).pay('r-1');

        expect(opened, [Uri.parse('https://pay.test/cs_1')]);
        expect(order.status, OrderStatus.paid);
        final verify = adapter.requests.firstWhere(
          (r) => r.options.path.endsWith('/verify-payment'),
        );
        expect(jsonDecode(verify.body), {'reference': 'apr_1_1'});
        final pay = adapter.requests.firstWhere(
          (r) => r.options.path.endsWith('/pay'),
        );
        expect(pay.options.headers['Idempotency-Key'], isNotEmpty);
      },
    );

    test('a throttled or already settled verify keeps polling', () async {
      var verifies = 0;
      serve(
        checkoutBody: checkout(),
        verifyStatus: () => ++verifies == 1 ? 429 : 409,
        orderStatus: () => verifies >= 2 ? 'paid' : 'quoted',
      );

      final order = await buildPay(opened: <Uri>[]).pay('r-1');

      expect(order.status, OrderStatus.paid);
    });

    test('a payment never completed ends in a payment failure', () async {
      serve(
        checkoutBody: checkout(),
        verifyStatus: () => 200,
        orderStatus: () => 'quoted',
      );

      await expectLater(
        buildPay(opened: <Uri>[]).pay('r-1'),
        throwsA(
          isA<OrderException>().having(
            (e) => e.code,
            'code',
            OrderErrorCode.paymentFailed,
          ),
        ),
      );
    });

    test(
      'no hosted page, or a page that will not open, is a failure',
      () async {
        serve(
          checkoutBody: checkout(url: null),
          verifyStatus: () => 200,
          orderStatus: () => 'quoted',
        );
        await expectLater(
          buildPay(opened: <Uri>[]).pay('r-1'),
          throwsA(isA<OrderException>()),
        );

        serve(
          checkoutBody: checkout(),
          verifyStatus: () => 200,
          orderStatus: () => 'quoted',
        );
        final opened = <Uri>[];
        await expectLater(
          buildPay(opened: opened, opens: false).pay('r-1'),
          throwsA(isA<OrderException>()),
        );
        expect(
          adapter.requests.where(
            (r) => r.options.path.endsWith('/verify-payment'),
          ),
          isEmpty,
        );
      },
    );

    test('a refused pay (no provider keys) is a payment failure', () async {
      useReply((options, body) {
        if (options.path == '/api/v1/me') return stubJson(200, _me);
        return stubJson(503, {'error': 'provider_unavailable'});
      });

      await expectLater(
        buildPay(opened: <Uri>[]).pay('r-1'),
        throwsA(
          isA<OrderException>().having(
            (e) => e.code,
            'code',
            OrderErrorCode.paymentFailed,
          ),
        ),
      );
    });

    test('a pending payment on a quoted order reads as no payment yet', () {
      final order = orderFromJson({
        ..._order(status: 'quoted'),
        'payment': {
          'state': 'pending',
          'amount_cents': 4000000,
          'platform_fee_cents': 0,
        },
      }, OrderRole.customer);

      expect(order.status, OrderStatus.quoted);
      expect(order.payment, isNull);
    });
  });

  group('submitRequest', () {
    Future<Order> submit({
      String? sessionId = 'vault-1',
      String? fabricId,
      String? colourId,
      String? idempotencyKey,
    }) => build().submitRequest(
      post: const OrderPostSummary(id: 'p-1', caption: 'c', thumbUrl: ''),
      designer: const OrderParty(id: 'u-designer', username: 'iyabo.asooke'),
      snapshot: OrderSnapshot(
        method: 'scan',
        measuredAt: DateTime(2026, 11, 20),
        measurements: const [],
      ),
      delivery: const DeliveryAddress(
        recipientName: 'Temitope Adeyemi',
        phone: '+2348000000000',
        line1: '1 Marina',
        city: 'Lagos',
        state: 'Lagos',
        country: 'NG',
      ),
      sessionId: sessionId,
      fabric: 'Aso Oke',
      colour: 'Indigo',
      notes: 'Hem',
      budgetCents: 4000000,
      targetDate: DateTime(2026, 12, 20),
      fabricId: fabricId,
      colourId: colourId,
      idempotencyKey: idempotencyKey,
    );

    test(
      'posts the vault session, the address and an idempotency key',
      () async {
        await submit();

        final request = adapter.requests.lastWhere(
          (r) => r.options.path == '/api/v1/posts/p-1/requests',
        );
        expect(request.options.headers['Idempotency-Key'], isNotEmpty);
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['session_id'], 'vault-1');
        expect(body['target_date'], '2026-12-20');
        expect(body['budget_cents'], 4000000);
        expect(body['fabric'], 'Aso Oke');
        expect(body['colour'], 'Indigo');
        expect((body['delivery'] as Map)['recipient_name'], 'Temitope Adeyemi');
      },
    );

    test('repeats the key of the draft, so a resent request is one', () async {
      await submit(idempotencyKey: 'draft-key-1');
      await submit(idempotencyKey: 'draft-key-1');

      final keys = adapter.requests
          .where((r) => r.options.path == '/api/v1/posts/p-1/requests')
          .map((r) => r.options.headers['Idempotency-Key'])
          .toList();
      expect(keys, ['req-p-1-draft-key-1', 'req-p-1-draft-key-1']);
    });

    test('carries the fabric and colour chosen in Try On', () async {
      await submit(fabricId: 'satin', colourId: 'rose-dust');

      final request = adapter.requests.lastWhere(
        (r) => r.options.path == '/api/v1/posts/p-1/requests',
      );
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['fabric_id'], 'satin');
      expect(body['colour_id'], 'rose-dust');
    });

    test('sends no fabric or colour when none was chosen', () async {
      await submit();

      final request = adapter.requests.lastWhere(
        (r) => r.options.path == '/api/v1/posts/p-1/requests',
      );
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body.containsKey('fabric_id'), isFalse);
      expect(body.containsKey('colour_id'), isFalse);
    });

    test(
      'no vault session id is a snapshot error, with no call made',
      () async {
        await expectLater(
          submit(sessionId: null),
          throwsA(
            isA<OrderException>().having(
              (e) => e.code,
              'code',
              OrderErrorCode.snapshotInvalid,
            ),
          ),
        );
        expect(adapter.requests, isEmpty);
      },
    );

    for (final (status, code) in [
      (409, OrderErrorCode.duplicateRequest),
      (422, OrderErrorCode.snapshotInvalid),
      (500, OrderErrorCode.networkFailed),
    ]) {
      test('HTTP $status maps to ${code.name}', () async {
        useReply((options, body) {
          if (options.path == '/api/v1/me') return stubJson(200, _me);
          return stubJson(status, {'error': 'x'});
        });

        await expectLater(
          submit(),
          throwsA(isA<OrderException>().having((e) => e.code, 'code', code)),
        );
      });
    }
  });

  test('lastDeliveryAddress comes from the latest customer order', () async {
    final address = await build().lastDeliveryAddress();

    expect(address?.line1, '1 Marina');
    final list = adapter.requests.firstWhere(
      (r) => r.options.path == '/api/v1/requests',
    );
    expect(list.options.queryParameters['limit'], 1);
  });

  test('lastDeliveryAddress is null with no orders', () async {
    useReply((options, body) => stubJson(200, {'items': <Object>[]}));

    expect(await build().lastDeliveryAddress(), isNull);
  });

  test('ordersPage hands on the next cursor and sends it back', () async {
    var page = 0;
    useReply((options, body) {
      if (options.path == '/api/v1/me') return stubJson(200, _me);
      if (options.queryParameters['role'] == 'designer') {
        return stubJson(200, {'items': <Object>[]});
      }
      page++;
      return stubJson(200, {
        'items': [_order(id: 'r-$page')],
        'next_cursor': page < 3 ? 'c$page' : null,
      });
    });

    final first = await build().ordersPage(OrderRole.customer);
    final second = await build().ordersPage(
      OrderRole.customer,
      cursor: first.nextCursor,
    );

    expect(first.items.single.id, 'r-1');
    expect(first.nextCursor, 'c1');
    expect(second.items.single.id, 'r-2');
    expect(adapter.requests.last.options.queryParameters['cursor'], 'c1');
  });
}
