import 'package:apparule/src/features/orders/data/order_repository.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/domain/order_exception.dart';
import 'package:apparule/src/features/orders/domain/thread_message.dart';
import 'package:apparule/src/features/reviews/domain/review.dart';
import 'package:dio/dio.dart';
import 'package:url_launcher/url_launcher.dart';

/// The real order repository over the API's `/requests` routes:
///
///   `GET /requests?role=` (both roles, merged) · `GET /requests/{id}` ·
///   `POST /posts/{id}/requests` · `POST /requests/{id}/{cancel, quote,
///   decline, status, confirm-delivery, dispute}` · `GET|POST
///   /requests/{id}/messages`
///
/// The viewer's side of an order is read off `GET /me`. What the API has no
/// route for stays out: the decline note and the message attachments have no
/// field yet.
///
/// [pay] opens the provider's hosted checkout (Stripe Checkout or Paystack's
/// page) and then asks the engine to verify the charge until the order turns
/// paid; the app never marks an order paid on its own word.
class OrderRepositoryApi implements OrderRepository {
  OrderRepositoryApi({
    required this._dio,
    Future<bool> Function(Uri url)? openCheckout,
    this._payTimeout = const Duration(minutes: 10),
    this._payInterval = const Duration(seconds: 3),
  }) : _openCheckout = openCheckout ?? _openExternal;

  static const String _mePath = '/api/v1/me';
  static const String _requestsPath = '/api/v1/requests';

  final Dio _dio;
  final Future<bool> Function(Uri url) _openCheckout;
  final Duration _payTimeout;
  final Duration _payInterval;
  String? _viewerId;

  Future<String> _viewer() async {
    final cached = _viewerId;
    if (cached != null) return cached;
    final response = await _dio.get<Map<String, dynamic>>(_mePath);
    return _viewerId = response.data!['id'] as String;
  }

  Future<List<Map<String, dynamic>>> _pages(
    String path, {
    Map<String, Object?> query = const <String, Object?>{},
  }) async {
    final items = <Map<String, dynamic>>[];
    String? cursor;
    do {
      final response = await _dio.get<Map<String, dynamic>>(
        path,
        queryParameters: <String, Object?>{
          ...query,
          'limit': 100,
          'cursor': ?cursor,
        },
      );
      final data = response.data!;
      items.addAll(
        (data['items'] as List<dynamic>? ?? const <dynamic>[])
            .cast<Map<String, dynamic>>(),
      );
      cursor = data['next_cursor'] as String?;
    } while (cursor != null);
    return items;
  }

  Order _order(Map<String, dynamic> json, OrderRole role) =>
      orderFromJson(json, role);

  @override
  Future<List<Order>> orders() async {
    final customer = await _pages(
      _requestsPath,
      query: const <String, Object?>{'role': 'customer'},
    );
    // A viewer without a designer profile has no designer book.
    final designer =
        await _pages(
          _requestsPath,
          query: const <String, Object?>{'role': 'designer'},
        ).onError<DioException>((error, _) {
          if (error.response?.statusCode == 403) {
            return <Map<String, dynamic>>[];
          }
          throw error;
        });
    final all = <Order>[
      for (final json in customer) _order(json, OrderRole.customer),
      for (final json in designer) _order(json, OrderRole.designer),
    ];
    DateTime activity(Order order) =>
        order.events.isEmpty ? order.createdAt : order.events.last.createdAt;
    return all..sort((a, b) => activity(b).compareTo(activity(a)));
  }

  @override
  Future<Order> order(String id) async {
    final viewer = await _viewer();
    final response = await _dio.get<Map<String, dynamic>>('$_requestsPath/$id');
    final json = response.data!;
    final isCustomer =
        (json['customer'] as Map<String, dynamic>)['id'] == viewer;
    return _order(json, isCustomer ? OrderRole.customer : OrderRole.designer);
  }

  Future<Order> _act(
    String id,
    String action, [
    Map<String, Object?>? body,
  ]) async {
    final viewer = await _viewer();
    final response = await _dio.post<Map<String, dynamic>>(
      '$_requestsPath/$id/$action',
      data: body ?? const <String, Object?>{},
    );
    final json = response.data!;
    final isCustomer =
        (json['customer'] as Map<String, dynamic>)['id'] == viewer;
    return _order(json, isCustomer ? OrderRole.customer : OrderRole.designer);
  }

  @override
  Future<List<ThreadMessage>> messages(String orderId) async {
    final viewer = await _viewer();
    final items = await _pages('$_requestsPath/$orderId/messages');
    return <ThreadMessage>[for (final json in items) _message(json, viewer)]
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  @override
  Future<ThreadMessage> sendMessage(String orderId, String body) async {
    final viewer = await _viewer();
    final response = await _dio.post<Map<String, dynamic>>(
      '$_requestsPath/$orderId/messages',
      data: <String, Object?>{'body': body},
    );
    return _message(response.data!, viewer);
  }

  static ThreadMessage _message(Map<String, dynamic> json, String viewer) =>
      ThreadMessage(
        id: json['id'] as String,
        orderId: json['request_id'] as String,
        authorId: json['author_id'] as String,
        body: json['body'] as String,
        imageUrl: json['image_url'] as String?,
        createdAt: DateTime.parse(json['created_at'] as String),
        own: json['author_id'] == viewer,
      );

  @override
  Future<Order> submitRequest({
    required OrderPostSummary post,
    required OrderParty designer,
    required OrderSnapshot snapshot,
    required DeliveryAddress delivery,
    String? sessionId,
    String fabric = '',
    String colour = '',
    String notes = '',
    int? budgetCents,
    DateTime? targetDate,
    String? fabricId,
    String? colourId,
  }) async {
    if (sessionId == null) {
      throw const OrderException(
        OrderErrorCode.snapshotInvalid,
        'the API freezes the snapshot from a vault session id',
      );
    }
    final viewer = await _viewer();
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/posts/${post.id}/requests',
        options: Options(
          headers: <String, Object?>{
            'Idempotency-Key':
                'req-${post.id}-${DateTime.now().microsecondsSinceEpoch}',
          },
        ),
        data: <String, Object?>{
          'session_id': sessionId,
          'notes': notes,
          'fabric': fabric,
          'colour': colour,
          'budget_cents': budgetCents,
          'target_date': targetDate == null ? null : _day(targetDate),
          'fabric_id': ?fabricId,
          'colour_id': ?colourId,
          'delivery': <String, Object?>{
            'recipient_name': delivery.recipientName,
            'phone': delivery.phone,
            'line1': delivery.line1,
            'city': delivery.city,
            'state': delivery.state,
            'country': delivery.country,
          },
        },
      );
      final json = response.data!;
      final isCustomer =
          (json['customer'] as Map<String, dynamic>)['id'] == viewer;
      return _order(json, isCustomer ? OrderRole.customer : OrderRole.designer);
    } on DioException catch (error) {
      throw switch (error.response?.statusCode) {
        409 => const OrderException(OrderErrorCode.duplicateRequest),
        400 ||
        422 => OrderException(OrderErrorCode.snapshotInvalid, error.message),
        _ => OrderException(OrderErrorCode.networkFailed, error.message),
      };
    }
  }

  @override
  Future<DeliveryAddress?> lastDeliveryAddress() async {
    final response = await _dio.get<Map<String, dynamic>>(
      _requestsPath,
      queryParameters: const <String, Object?>{'role': 'customer', 'limit': 1},
    );
    final items = response.data!['items'] as List<dynamic>? ?? <dynamic>[];
    if (items.isEmpty) return null;
    return _delivery((items.first as Map<String, dynamic>)['delivery']);
  }

  @override
  Future<Order> pay(String id) async {
    final Map<String, dynamic> checkout;
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '$_requestsPath/$id/pay',
        options: Options(
          headers: <String, Object?>{
            'Idempotency-Key':
                'pay-$id-${DateTime.now().microsecondsSinceEpoch}',
          },
        ),
        data: const <String, Object?>{},
      );
      checkout =
          (response.data!['checkout'] as Map<String, dynamic>?) ??
          (throw const OrderException(
            OrderErrorCode.paymentFailed,
            'no checkout',
          ));
    } on DioException catch (error) {
      throw OrderException(OrderErrorCode.paymentFailed, error.message);
    }
    final page = checkout['url'] as String?;
    if (page == null) {
      throw const OrderException(
        OrderErrorCode.paymentFailed,
        'the provider has no hosted page for this checkout',
      );
    }
    if (!await _openCheckout(Uri.parse(page))) {
      throw const OrderException(
        OrderErrorCode.paymentFailed,
        'the checkout page did not open',
      );
    }
    final reference = checkout['reference'] as String;
    final deadline = DateTime.now().add(_payTimeout);
    while (true) {
      final order = await _verified(id, reference);
      if (order != null) return order;
      if (DateTime.now().isAfter(deadline)) {
        throw const OrderException(
          OrderErrorCode.paymentFailed,
          'the payment was not completed in time',
        );
      }
      await Future<void>.delayed(_payInterval);
    }
  }

  /// One verify of [reference]: the paid order once the engine has settled it,
  /// else null (still pending, throttled, or settling).
  Future<Order?> _verified(String id, String reference) async {
    try {
      await _dio.post<Map<String, dynamic>>(
        '$_requestsPath/$id/verify-payment',
        data: <String, Object?>{'reference': reference},
      );
    } on DioException catch (error) {
      // 429 is the engine's throttle; 409 means the charge is no longer
      // pending (a webhook settled it first, or the checkout was replaced).
      final status = error.response?.statusCode;
      if (status != 429 && status != 409 && status != 502) {
        throw OrderException(OrderErrorCode.paymentFailed, error.message);
      }
    }
    final current = await order(id);
    return current.status == OrderStatus.paid ? current : null;
  }

  @override
  Future<Order> confirmDelivery(String id) => _act(id, 'confirm-delivery');

  @override
  Future<Order> cancel(String id) => _act(id, 'cancel');

  @override
  Future<Order> openDispute(
    String id,
    DisputeReason reason, {
    String? detail,
  }) => _act(id, 'dispute', <String, Object?>{
    'reason': reason.wireName,
    'detail': detail,
  });

  @override
  Future<Order> quote(String id, int quoteCents, {required DateTime dueAt}) =>
      _act(id, 'quote', <String, Object?>{
        'quote_cents': quoteCents,
        'due_at': _day(dueAt),
      });

  @override
  Future<Order> decline(String id, DeclineReason reason, {String? note}) =>
      _act(id, 'decline', <String, Object?>{'reason': reason.wireName});

  @override
  Future<Order> startProgress(String id) =>
      _act(id, 'status', const <String, Object?>{'status': 'in_progress'});

  @override
  Future<Order> ship(String id, {String? tracking}) => _act(
    id,
    'status',
    <String, Object?>{'status': 'shipped', 'tracking': tracking},
  );

  static Future<bool> _openExternal(Uri url) =>
      launchUrl(url, mode: LaunchMode.externalApplication);

  static String _day(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

DeliveryAddress? _delivery(Object? raw) {
  if (raw is! Map<String, dynamic>) return null;
  final recipient = raw['recipient_name'] as String? ?? '';
  if (recipient.isEmpty) return null;
  return DeliveryAddress(
    recipientName: recipient,
    phone: raw['phone'] as String? ?? '',
    line1: raw['line1'] as String? ?? '',
    city: raw['city'] as String? ?? '',
    state: raw['state'] as String? ?? '',
    country: raw['country'] as String? ?? '',
  );
}

OrderParty _party(Map<String, dynamic> json) => OrderParty(
  id: json['id'] as String,
  username: json['username'] as String,
  avatarUrl: json['avatar_url'] as String?,
);

/// An API order in the domain's shape, seen from [role].
Order orderFromJson(Map<String, dynamic> json, OrderRole role) {
  final post = json['post'] as Map<String, dynamic>;
  final values =
      (json['snapshot'] as Map<String, dynamic>)['values']
          as Map<String, dynamic>;
  final dispute = json['dispute'] as Map<String, dynamic>?;
  final payment = json['payment'] as Map<String, dynamic>?;
  final declineReason = json['decline_reason'] as String?;
  final dueAt = json['due_at'] as String?;
  return Order(
    id: json['id'] as String,
    orderNumber: json['order_number'] as String,
    post: OrderPostSummary(
      id: post['id'] as String,
      caption: post['caption'] as String,
      thumbUrl: post['thumb_url'] as String? ?? '',
    ),
    customer: _party(json['customer'] as Map<String, dynamic>),
    designer: _party(json['designer'] as Map<String, dynamic>),
    status: OrderStatus.fromWireName(json['status'] as String),
    snapshot: OrderSnapshot(
      method: values['method'] as String? ?? '',
      measuredAt: switch (values['measured_at']) {
        final String at => DateTime.parse(at),
        _ => null,
      },
      measurements: <SnapshotMeasurement>[
        for (final item
            in (values['measurements'] as List<dynamic>? ?? <dynamic>[])
                .cast<Map<String, dynamic>>())
          SnapshotMeasurement(
            name: item['name'] as String,
            valueCm: (item['value_cm'] as num).toDouble(),
          ),
      ],
    ),
    events: <OrderEvent>[
      for (final event
          in (json['events'] as List<dynamic>? ?? <dynamic>[])
              .cast<Map<String, dynamic>>())
        OrderEvent(
          kind: event['kind'] as String,
          actor: event['actor'] as String? ?? '',
          createdAt: DateTime.parse(event['created_at'] as String),
        ),
    ],
    createdAt: DateTime.parse(json['created_at'] as String),
    viewerRole: role,
    notes: json['notes'] as String? ?? '',
    fabric: json['fabric'] as String? ?? '',
    colour: json['colour'] as String? ?? '',
    targetDate: json['target_date'] == null
        ? null
        : DateTime.parse(json['target_date'] as String),
    budgetCents: (json['budget_cents'] as num?)?.toInt(),
    quoteCents: (json['quote_cents'] as num?)?.toInt(),
    currency: json['currency'] as String? ?? '',
    dueAt: dueAt == null ? null : DateTime.parse(dueAt),
    tracking: json['tracking'] as String?,
    declineReason: declineReason == null
        ? null
        : DeclineReason.fromWireName(declineReason),
    dispute: dispute == null
        ? null
        : OrderDispute(
            reason: DisputeReason.fromWireName(dispute['reason'] as String),
            detail: dispute['detail'] as String?,
          ),
    delivery: _delivery(json['delivery']),
    // A pending payment is a checkout in flight: the order is still quoted.
    payment: payment == null || payment['state'] == 'pending'
        ? null
        : OrderPayment(
            state: PaymentState.fromWireName(payment['state'] as String),
            amountCents: (payment['amount_cents'] as num).toInt(),
            platformFeeCents: (payment['platform_fee_cents'] as num).toInt(),
            refundedCents: (payment['refunded_cents'] as num?)?.toInt() ?? 0,
          ),
    autoReleaseAt: switch (json['auto_release_at']) {
      final String at => DateTime.parse(at),
      _ => null,
    },
    reviewed: json['reviewed'] as bool? ?? false,
    review: json['review'] is Map<String, dynamic>
        ? Review.fromJson(json['review'] as Map<String, dynamic>)
        : null,
  );
}
