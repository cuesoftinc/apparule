import 'dart:convert';
import 'dart:typed_data';

import 'package:apparule/src/features/orders/data/order_repository_remote.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Dio dio;
  late _MockAdapter adapter;
  late OrderRepositoryRemote repository;
  final fixedNow = DateTime.utc(2026, 7, 22, 12, 0);

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.test'));
    adapter = _MockAdapter();
    dio.httpClientAdapter = adapter;
    repository = OrderRepositoryRemote(
      dio: dio,
      now: () => fixedNow,
      uuidGenerator: () => 'fixed-uuid-1234',
      viewerUsername: 'kiki.adeyemi',
    );
  });

  group('orders list, detail and lastDeliveryAddress', () {
    test('orders parses list of orders and determines viewerRole', () async {
      adapter.onGet('/api/v1/requests', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{
                'id': 'req-1',
                'order_number': 'APR-1001',
                'status': 'requested',
                'customer': <String, dynamic>{
                  'id': 'acc-1',
                  'username': 'kiki.adeyemi',
                },
                'designer': <String, dynamic>{
                  'id': 'acc-2',
                  'username': 'amara.designs',
                },
                'post': <String, dynamic>{
                  'id': 'p-1',
                  'caption': 'Silk cape',
                  'thumb_url': '/demo/cape.jpg',
                },
                'delivery': <String, dynamic>{
                  'recipient_name': 'Kiki Adeyemi',
                  'phone': '08012345678',
                  'line1': '12 Broad St',
                  'city': 'Lagos',
                  'state': 'Lagos',
                  'country': 'Nigeria',
                },
                'events': <dynamic>[
                  <String, dynamic>{
                    'kind': 'requested',
                    'actor': 'kiki.adeyemi',
                    'created_at': '2026-07-22T09:00:00Z',
                  },
                ],
              },
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final orders = await repository.orders();
      expect(orders, hasLength(1));
      final order = orders.first;
      expect(order.id, 'req-1');
      expect(order.orderNumber, 'APR-1001');
      expect(order.status, OrderStatus.requested);
      expect(order.viewerRole, OrderRole.customer);
      expect(order.delivery?.city, 'Lagos');

      final lastAddress = await repository.lastDeliveryAddress();
      expect(lastAddress?.recipientName, 'Kiki Adeyemi');
    });

    test('order detail fetches single order by id', () async {
      adapter.onGet('/api/v1/requests/req-123', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'req-123',
            'order_number': 'APR-1042',
            'status': 'in_progress',
            'quote_cents': 4500000,
            'customer': <String, dynamic>{'username': 'kiki.adeyemi'},
            'designer': <String, dynamic>{'username': 'tunde.o'},
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final order = await repository.order('req-123');
      expect(order.id, 'req-123');
      expect(order.orderNumber, 'APR-1042');
      expect(order.status, OrderStatus.inProgress);
      expect(order.quoteCents, 4500000);
    });
  });

  group('messages and thread', () {
    test('messages fetches thread messages', () async {
      adapter.onGet('/api/v1/requests/req-1/messages', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{
                'id': 'msg-1',
                'order_id': 'req-1',
                'author_id': 'acc-1',
                'body': 'Can we expedite this?',
                'own': true,
                'created_at': '2026-07-22T10:00:00Z',
              },
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final messages = await repository.messages('req-1');
      expect(messages, hasLength(1));
      expect(messages.first.body, 'Can we expedite this?');
      expect(messages.first.own, isTrue);
    });

    test('sendMessage posts new message to order thread', () async {
      adapter.onPost('/api/v1/requests/req-1/messages', (options) {
        final data = options.data as Map<String, dynamic>;
        expect(data['body'], 'Sure, next week!');
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'msg-2',
            'order_id': 'req-1',
            'body': 'Sure, next week!',
            'own': true,
          }),
          201,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final msg = await repository.sendMessage('req-1', 'Sure, next week!');
      expect(msg.id, 'msg-2');
      expect(msg.body, 'Sure, next week!');
    });
  });

  group('commission request submission', () {
    test('submitRequest posts snapshot, delivery and Idempotency-Key',
        () async {
      adapter.onPost('/api/v1/posts/p-10/requests', (options) {
        expect(options.headers['Idempotency-Key'], 'fixed-uuid-1234');
        final data = options.data as Map<String, dynamic>;
        expect(data['notes'], 'Please add gold embroidery');
        expect(data['budget_cents'], 5000000);
        final delivery = data['delivery'] as Map<String, dynamic>;
        expect(delivery['recipient_name'], 'Kiki Adeyemi');
        final snapshot = data['snapshot'] as Map<String, dynamic>;
        expect(snapshot['method'], 'camera');
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'req-new',
            'order_number': 'APR-1099',
            'status': 'requested',
            'notes': 'Please add gold embroidery',
            'budget_cents': 5000000,
          }),
          201,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final order = await repository.submitRequest(
        post: const OrderPostSummary(
          id: 'p-10',
          caption: 'Kaftan',
          thumbUrl: '/demo/kaftan.jpg',
        ),
        designer: const OrderParty(id: 'd-1', username: 'amara.designs'),
        snapshot: OrderSnapshot(
          method: 'camera',
          measuredAt: fixedNow,
          measurements: const <SnapshotMeasurement>[
            SnapshotMeasurement(name: 'Chest', valueCm: 96),
          ],
        ),
        delivery: const DeliveryAddress(
          recipientName: 'Kiki Adeyemi',
          phone: '08012345678',
          line1: '12 Broad St',
          city: 'Lagos',
          state: 'Lagos',
          country: 'Nigeria',
        ),
        notes: 'Please add gold embroidery',
        budgetCents: 5000000,
      );

      expect(order.id, 'req-new');
      expect(order.orderNumber, 'APR-1099');
      expect(order.status, OrderStatus.requested);
    });
  });

  group('lifecycle transitions: quote, decline, status, pay, confirm, dispute',
      () {
    test('quote posts quote_cents and due_at', () async {
      adapter.onPost('/api/v1/requests/req-1/quote', (options) {
        final data = options.data as Map<String, dynamic>;
        expect(data['quote_cents'], 6000000);
        expect(data['currency'], 'NGN');
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'req-1',
            'status': 'quoted',
            'quote_cents': 6000000,
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final order = await repository.quote(
        'req-1',
        6000000,
        dueAt: DateTime.utc(2026, 8, 1),
      );
      expect(order.status, OrderStatus.quoted);
      expect(order.quoteCents, 6000000);
    });

    test('decline posts wire reason and optional note', () async {
      adapter.onPost('/api/v1/requests/req-1/decline', (options) {
        final data = options.data as Map<String, dynamic>;
        expect(data['reason'], 'timeline_too_tight');
        expect(data['note'], 'Booked through August');
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'req-1',
            'status': 'declined',
            'decline_reason': 'timeline_too_tight',
            'decline_note': 'Booked through August',
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final order = await repository.decline(
        'req-1',
        DeclineReason.timelineTooTight,
        note: 'Booked through August',
      );
      expect(order.status, OrderStatus.declined);
      expect(order.declineReason, DeclineReason.timelineTooTight);
      expect(order.declineNote, 'Booked through August');
    });

    test('startProgress calls status with in_progress', () async {
      adapter.onPost('/api/v1/requests/req-1/status', (options) {
        final data = options.data as Map<String, dynamic>;
        expect(data['status'], 'in_progress');
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'req-1',
            'status': 'in_progress',
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final order = await repository.startProgress('req-1');
      expect(order.status, OrderStatus.inProgress);
    });

    test('ship calls status with shipped and tracking', () async {
      adapter.onPost('/api/v1/requests/req-1/status', (options) {
        final data = options.data as Map<String, dynamic>;
        expect(data['status'], 'shipped');
        expect(data['tracking'], 'TRK-98765');
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'req-1',
            'status': 'shipped',
            'tracking': 'TRK-98765',
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final order = await repository.ship('req-1', tracking: 'TRK-98765');
      expect(order.status, OrderStatus.shipped);
      expect(order.tracking, 'TRK-98765');
    });

    test('cancel posts to cancel endpoint', () async {
      adapter.onPost('/api/v1/requests/req-1/cancel', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'req-1',
            'status': 'cancelled',
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final order = await repository.cancel('req-1');
      expect(order.status, OrderStatus.cancelled);
    });

    test('pay sends Idempotency-Key and transitions to paid', () async {
      adapter.onPost('/api/v1/requests/req-1/pay', (options) {
        expect(options.headers['Idempotency-Key'], 'fixed-uuid-1234');
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'order': <String, dynamic>{
              'id': 'req-1',
              'status': 'paid',
              'payment': <String, dynamic>{
                'state': 'held',
                'amount_cents': 6000000,
                'platform_fee_cents': 600000,
              },
            },
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final order = await repository.pay('req-1');
      expect(order.status, OrderStatus.paid);
      expect(order.payment?.state, PaymentState.held);
      expect(order.payment?.amountCents, 6000000);
    });

    test('pay falls back to mock payment when server returns 503', () async {
      adapter.onGet('/api/v1/requests/req-1', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'req-1',
            'status': 'quoted',
            'quote_cents': 5000000,
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      adapter.onPost('/api/v1/requests/req-1/pay', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'error': <String, dynamic>{
              'code': 'provider_unavailable',
              'message': 'Payments are not configured',
            },
          }),
          503,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final order = await repository.pay('req-1');
      expect(order.status, OrderStatus.paid);
      expect(order.payment?.state, PaymentState.held);
      expect(order.payment?.amountCents, 5000000);
      expect(order.payment?.platformFeeCents, 500000);
    });

    test('confirmDelivery releases payout and transitions to delivered',
        () async {
      adapter.onPost('/api/v1/requests/req-1/confirm-delivery', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'req-1',
            'status': 'delivered',
            'payment': <String, dynamic>{
              'state': 'released',
              'amount_cents': 6000000,
              'platform_fee_cents': 600000,
            },
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final order = await repository.confirmDelivery('req-1');
      expect(order.status, OrderStatus.delivered);
      expect(order.payment?.state, PaymentState.released);
    });

    test('openDispute sends wire reason and transitions to disputed', () async {
      adapter.onPost('/api/v1/requests/req-1/dispute', (options) {
        final data = options.data as Map<String, dynamic>;
        expect(data['reason'], 'size_wrong');
        expect(data['detail'], 'Sleeve is 5cm too short');
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'req-1',
            'status': 'disputed',
            'dispute': <String, dynamic>{
              'reason': 'size_wrong',
              'detail': 'Sleeve is 5cm too short',
            },
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final order = await repository.openDispute(
        'req-1',
        DisputeReason.sizeWrong,
        detail: 'Sleeve is 5cm too short',
      );
      expect(order.status, OrderStatus.disputed);
      expect(order.dispute?.reason, DisputeReason.sizeWrong);
      expect(order.dispute?.detail, 'Sleeve is 5cm too short');
    });
  });
}

class _MockAdapter implements HttpClientAdapter {
  final Map<String, ResponseBody Function(RequestOptions options)> _handlers =
      <String, ResponseBody Function(RequestOptions options)>{};

  void onGet(
    String path,
    ResponseBody Function(RequestOptions options) handler,
  ) {
    _handlers['GET $path'] = handler;
  }

  void onPost(
    String path,
    ResponseBody Function(RequestOptions options) handler,
  ) {
    _handlers['POST $path'] = handler;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final key = '${options.method} ${options.path}';
    final handler = _handlers[key];
    if (handler != null) {
      return handler(options);
    }

    return ResponseBody.fromString(
      jsonEncode(<String, dynamic>{
        'error': <String, dynamic>{
          'code': 'not_found',
          'message': 'No mock for $key',
        },
      }),
      404,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
