import 'package:apparule/src/core/data/fail_next_seam.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/data/reference_repository_fake.dart';
import 'package:apparule/src/core/data/seed_json.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/orders/data/order_repository.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/domain/order_exception.dart';
import 'package:apparule/src/features/orders/domain/shipping.dart';
import 'package:apparule/src/features/orders/domain/thread_message.dart';
import 'package:flutter/services.dart';

/// Seed-backed fake (mobile-implementation.md §6): all ten lifecycle
/// states from the web mock seed (same order numbers, quotes, events,
/// frozen snapshots and thread cadence as `web/src/mocks/seed.ts`), with
/// the web store's transition semantics — every mutation runs through the
/// order-lifecycle.md §1 table and the §2 permissions matrix; illegal
/// moves throw instead of mutating. State persists for the provider's
/// keepAlive lifetime, so paying a quote on C8 updates the same order the
/// list re-reads.
class OrderRepositoryFake with FailNextSeam implements OrderRepository {
  /// [viewer] switches the seeded role perspective over the SAME
  /// narrative: the default is the §6 test user (`temi.adeyemi`,
  /// customer side); tests pass a designer username (`iyabo.asooke`) to walk
  /// the designer surfaces (quote/decline) — the web store's
  /// username-scoped method shape.
  OrderRepositoryFake({
    AssetBundle? bundle,
    DateTime Function()? now,
    this.viewer = 'temi.adeyemi',
    this.shippingEnabled = false,
    this.overdueOrderIds = const <String>{},
  }) : _bundle = bundle ?? PlatformAssetBundle(),
       _now = now ?? DateTime.now;

  /// The Try On fabric and colour each request carried, for tests to read.
  final List<({String? fabricId, String? colourId})> requestChoices = [];

  /// The idempotency key each submitted request carried.
  final List<String?> requestKeys = <String?>[];

  static const String _ordersAsset = 'assets/seed/dev/orders.json';

  /// Web store parity: the seed's counter starts past its last seeded
  /// order number.
  static const int _firstLocalOrderNumber = 1059;

  final AssetBundle _bundle;
  final DateTime Function() _now;

  /// The signed-in username the §2 permissions matrix evaluates against.
  String viewer;

  /// True when the fake carrier is on: quotes, labels and tracking work as
  /// the API's fake carrier does; off, shipping answers `shippingUnavailable`.
  final bool shippingEnabled;

  /// Seeded orders that sit 15 days past their due date, so the sweep has
  /// opened their refund (the refund fixture; the default seed has none).
  final Set<String> overdueOrderIds;

  ShippingAddress? _shipFrom;

  /// The one in-flight load — concurrent first callers (two providers
  /// watching one keepAlive fake) must all await the SAME parse instead
  /// of the second reading half-loaded state; once loaded, callers get
  /// a fresh completed future built in THEIR zone, so a fake
  /// pre-arranged inside `tester.runAsync` never hands the FakeAsync
  /// test zone a future pinned to another zone (both are profile-wave
  /// findings — the same trap as the C6 rootBundle string cache).
  bool _loaded = false;
  Future<void>? _loading;
  final List<Order> _orders = <Order>[];
  final List<ThreadMessage> _messages = <ThreadMessage>[];
  final Set<String> _autoReplied = <String>{};
  int _orderSequence = 0;
  int _messageSequence = 0;

  Future<void> _ensureLoaded() {
    if (_loaded) return Future<void>.value();
    return _loading ??= () async {
      await _load();
      _loaded = true;
    }();
  }

  Future<void> _load() async {
    final now = _now();
    if (await loadSeedJson(_bundle, _ordersAsset) case final seed?) {
      for (final entry in seed['orders'] as List<dynamic>) {
        _orders.add(_orderFromSeed(entry as Map<String, dynamic>, now));
      }
      for (final entry in seed['messages'] as List<dynamic>) {
        _messages.add(_messageFromSeed(entry as Map<String, dynamic>, now));
      }
    }
  }

  Order _orderFromSeed(Map<String, dynamic> json, DateTime now) {
    final customer = _partyFromSeed(json['customer'] as Map<String, dynamic>);
    final designer = _partyFromSeed(json['designer'] as Map<String, dynamic>);
    final post = json['post'] as Map<String, dynamic>;
    final snapshot = json['snapshot'] as Map<String, dynamic>;
    final payment = json['payment'] as Map<String, dynamic>?;
    final dispute = json['dispute'] as Map<String, dynamic>?;
    final dueInDays = overdueOrderIds.contains(json['id'])
        ? -15
        : json['due_in_days'] as num?;
    final events = <OrderEvent>[
      for (final event in json['events'] as List<dynamic>)
        OrderEvent(
          kind: (event as Map<String, dynamic>)['kind'] as String,
          actor: event['actor'] as String,
          createdAt: seedDaysAgoAt(
            now,
            event['days_ago'] as num,
            event['time'] as String?,
          ),
        ),
    ];
    // The order (and the snapshot freeze) exists from the moment it was
    // requested — anchored to the first event (web seed parity).
    final requestedAt = events.first.createdAt;
    return Order(
      id: json['id'] as String,
      orderNumber: json['order_number'] as String,
      post: OrderPostSummary(
        id: post['id'] as String,
        caption: post['caption'] as String,
        thumbUrl: post['thumb_url'] as String,
      ),
      customer: customer,
      designer: designer,
      status: OrderStatus.fromWireName(json['status'] as String),
      viewerRole: _roleFor(customer, designer),
      notes: json['notes'] as String? ?? '',
      budgetCents: (json['budget_cents'] as num?)?.toInt(),
      quoteCents: (json['quote_cents'] as num?)?.toInt(),
      currency: json['currency'] as String? ?? '',
      dueAt: dueInDays == null ? null : seedDaysAgo(now, -dueInDays),
      tracking: json['tracking'] as String?,
      declineReason: switch (json['decline_reason'] as String?) {
        null => null,
        final reason => DeclineReason.fromWireName(reason),
      },
      declineNote: json['decline_note'] as String?,
      dispute: dispute == null
          ? null
          : OrderDispute(
              reason: DisputeReason.fromWireName(dispute['reason'] as String),
              detail: dispute['detail'] as String?,
            ),
      delivery: _deliveryFromSeed(json['delivery'] as Map<String, dynamic>),
      snapshot: OrderSnapshot(
        method: snapshot['method'] as String,
        measuredAt: seedDaysAgo(now, snapshot['measured_days_ago'] as num),
        measurements: <SnapshotMeasurement>[
          for (final measurement in snapshot['measurements'] as List<dynamic>)
            SnapshotMeasurement(
              name: (measurement as Map<String, dynamic>)['name'] as String,
              valueCm: (measurement['value_cm'] as num).toDouble(),
            ),
        ],
      ),
      events: _withSweepEvents(
        events,
        status: OrderStatus.fromWireName(json['status'] as String),
        dueAt: dueInDays == null ? null : seedDaysAgo(now, -dueInDays),
        now: now,
      ),
      payment: payment == null
          ? null
          : OrderPayment(
              state: PaymentState.fromWireName(payment['state'] as String),
              amountCents: (payment['amount_cents'] as num).toInt(),
              platformFeeCents: (payment['platform_fee_cents'] as num).toInt(),
            ),
      createdAt: requestedAt,
    );
  }

  static OrderParty _partyFromSeed(Map<String, dynamic> json) => OrderParty(
    id: json['id'] as String,
    username: json['username'] as String,
    avatarUrl: json['avatar_url'] as String?,
  );

  static DeliveryAddress _deliveryFromSeed(Map<String, dynamic> json) =>
      DeliveryAddress(
        recipientName: json['recipient_name'] as String,
        phone: json['phone'] as String,
        line1: json['line1'] as String,
        city: json['city'] as String,
        state: json['state'] as String,
        country: json['country'] as String,
      );

  ThreadMessage _messageFromSeed(Map<String, dynamic> json, DateTime now) {
    final authorId = json['author_id'] as String;
    return ThreadMessage(
      id: json['id'] as String,
      orderId: json['request_id'] as String,
      authorId: authorId,
      body: json['body'] as String,
      imageUrls: <String>[
        if (json['image_url'] case final String url) url,
      ],
      own: _isViewerAccount(authorId),
      createdAt: seedDaysAgoAt(
        now,
        json['days_ago'] as num,
        json['time'] as String?,
      ),
    );
  }

  OrderRole _roleFor(OrderParty customer, OrderParty designer) =>
      designer.username == viewer ? OrderRole.designer : OrderRole.customer;

  /// The seeded account/designer-profile ids the viewer authors under
  /// (web threads carry `acc-*` for customers, `des-*` for designers).
  bool _isViewerAccount(String authorId) {
    for (final order in _orders) {
      if (order.customer.username == viewer && order.customer.id == authorId) {
        return true;
      }
      if (order.designer.username == viewer && order.designer.id == authorId) {
        return true;
      }
    }
    return false;
  }

  Order _orderById(String id) => _orders.firstWhere(
    (order) => order.id == id,
    orElse: () {
      throw NotFoundError('Order not found: $id');
    },
  );

  void _replace(Order updated) {
    final index = _orders.indexWhere((order) => order.id == updated.id);
    _orders[index] = updated;
  }

  /// The single transition gate (web store `transition()` parity): every
  /// status move validates against order-lifecycle.md §1 and appends its
  /// timeline event.
  Order _transition(Order order, OrderStatus to, String actor) {
    if (!order.status.canTransitionTo(to)) {
      throw StateError(
        'Cannot move an order from ${order.status.wireName} to '
        '${to.wireName} (order-lifecycle.md §1)',
      );
    }
    return order.copyWith(
      status: to,
      events: <OrderEvent>[
        ...order.events,
        OrderEvent(kind: to.wireName, actor: actor, createdAt: _now()),
      ],
    );
  }

  /// §2 permissions matrix: the viewer must hold [role] on this order.
  Order _orderAs(String id, OrderRole role) {
    final order = _orderById(id);
    // The side the viewer is on now, so a test can act as either party.
    final side = order.customer.username == viewer
        ? OrderRole.customer
        : order.designer.username == viewer
        ? OrderRole.designer
        : order.viewerRole;
    if (side != role) {
      throw StateError(
        'Only the ${role.name} may perform this action '
        '(order-lifecycle.md §2)',
      );
    }
    return order;
  }

  @override
  Future<PagedPage<Order>> ordersPage(OrderRole role, {String? cursor}) async {
    await _ensureLoaded();
    final visible =
        _orders
            .where(
              (order) =>
                  order.viewerRole == role &&
                  (order.customer.username == viewer ||
                      order.designer.username == viewer),
            )
            .toList()
          // Newest activity first — the C8 list leads with what moved.
          ..sort(
            (a, b) =>
                b.events.last.createdAt.compareTo(a.events.last.createdAt),
          );
    return pageOfList(visible, cursor);
  }

  @override
  Future<Order> order(String id) async {
    await _ensureLoaded();
    final order = _orderById(id);
    // Seen from the side the viewer is on now.
    return order.copyWith(viewerRole: _roleFor(order.customer, order.designer));
  }

  @override
  Future<List<ThreadMessage>> messages(String orderId) async {
    await _ensureLoaded();
    return <ThreadMessage>[
      for (final message in _messages)
        if (message.orderId == orderId) message,
    ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  @override
  Future<ThreadMessage> sendMessage(String orderId, String body) async {
    await _ensureLoaded();
    maybeFailNext();
    final order = _orderById(orderId);
    final ownParty = order.viewerRole == OrderRole.designer
        ? order.designer
        : order.customer;
    final message = ThreadMessage(
      id: 'msg-local-${++_messageSequence}',
      orderId: orderId,
      authorId: ownParty.id,
      body: body,
      own: true,
      createdAt: _now(),
    );
    _messages.add(message);
    // Scripted counterparty reply, once per thread (web store parity —
    // MI-17's "responding…" indicator gets a real payoff over fakes).
    if (order.viewerRole == OrderRole.customer && _autoReplied.add(orderId)) {
      _messages.add(
        ThreadMessage(
          id: 'msg-local-${++_messageSequence}',
          orderId: orderId,
          authorId: order.designer.id,
          body: 'Got it — thanks! I’ll take a look and reply properly shortly.',
          own: false,
          createdAt: _now().add(const Duration(milliseconds: 1)),
        ),
      );
    }
    return message;
  }

  @override
  Future<ThreadMessage> sendPhotos(
    String orderId,
    List<String> paths, {
    String body = '',
  }) async {
    await _ensureLoaded();
    maybeFailNext();
    final order = _orderById(orderId);
    final ownParty = order.viewerRole == OrderRole.designer
        ? order.designer
        : order.customer;
    final message = ThreadMessage(
      id: 'msg-local-${++_messageSequence}',
      orderId: orderId,
      authorId: ownParty.id,
      body: body.trim(),
      own: true,
      createdAt: _now(),
      imageUrls: List<String>.of(paths),
    );
    _messages.add(message);
    return message;
  }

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
    String? idempotencyKey,
  }) async {
    await _ensureLoaded();
    maybeFailNext();
    requestChoices.add((fabricId: fabricId, colourId: colourId));
    requestKeys.add(idempotencyKey);
    final now = _now();
    final order = Order(
      id: 'req-local-${++_orderSequence}',
      orderNumber: 'APR-${_firstLocalOrderNumber + _orderSequence - 1}',
      post: post,
      // The §6 signed-in test user submits as the customer.
      customer: OrderParty(id: 'acc-temi', username: viewer),
      designer: designer,
      status: OrderStatus.requested,
      viewerRole: OrderRole.customer,
      notes: notes,
      budgetCents: budgetCents,
      // The summary carries no price: the dev set's currency stands in.
      currency: 'NGN',
      delivery: delivery,
      // Frozen copy — later vault changes never mutate the order.
      snapshot: snapshot,
      events: <OrderEvent>[
        OrderEvent(kind: 'requested', actor: 'customer', createdAt: now),
      ],
      createdAt: now,
    );
    _orders.insert(0, order);
    return order;
  }

  @override
  Future<DeliveryAddress?> lastDeliveryAddress() async {
    await _ensureLoaded();
    Order? newest;
    for (final order in _orders) {
      if (order.customer.username != viewer || order.delivery == null) {
        continue;
      }
      if (newest == null || order.createdAt.isAfter(newest.createdAt)) {
        newest = order;
      }
    }
    return newest?.delivery;
  }

  @override
  Future<Order> pay(String id) async {
    await _ensureLoaded();
    maybeFailNext();
    final order = _orderAs(id, OrderRole.customer);
    final quote = order.quoteCents;
    if (quote == null) throw StateError('Order has no quote to pay');
    var shippingCents = 0;
    var insuranceCents = 0;
    if (order.shipping case final shipping?) {
      final rate = shipping.selected;
      if (rate == null) {
        throw StateError('Choose how your order ships before paying');
      }
      if (!_now().isBefore(rate.expiresAt)) {
        throw StateError('That shipping price has expired');
      }
      shippingCents = rate.totalCents;
      insuranceCents = rate.insuranceCents;
    }
    // charge.success lands directly in held (Paystack capture model);
    // 10% platform fee (A-1, ratified).
    final updated = _transition(order, OrderStatus.paid, 'customer').copyWith(
      payment: OrderPayment(
        state: PaymentState.held,
        amountCents: quote + shippingCents,
        // A share of the goods: shipping pays the carrier.
        platformFeeCents: (quote * 0.1).round(),
        shippingCents: shippingCents,
        insuranceCents: insuranceCents,
      ),
    );
    _replace(updated);
    return updated;
  }

  @override
  Future<Order> confirmDelivery(String id) async {
    await _ensureLoaded();
    maybeFailNext();
    final order = _orderAs(id, OrderRole.customer);
    var updated = _transition(order, OrderStatus.delivered, 'customer');
    if (updated.payment case final payment?) {
      updated = updated.copyWith(
        payment: payment.copyWith(state: PaymentState.released),
      );
    }
    _replace(updated);
    return updated;
  }

  @override
  Future<Order> cancel(String id) async {
    await _ensureLoaded();
    maybeFailNext();
    final order = _orderAs(id, OrderRole.customer);
    final updated = _transition(order, OrderStatus.cancelled, 'customer');
    _replace(updated);
    return updated;
  }

  /// The API's due-date sweep, replayed at load: a paid or in-progress
  /// order 14 days past its due date carries the `refund_open` event.
  static List<OrderEvent> _withSweepEvents(
    List<OrderEvent> events, {
    required OrderStatus status,
    required DateTime? dueAt,
    required DateTime now,
  }) {
    const refundAfter = Duration(days: 14);
    final open =
        (status == OrderStatus.paid || status == OrderStatus.inProgress) &&
        dueAt != null &&
        now.isAfter(dueAt.add(refundAfter)) &&
        !events.any((event) => event.kind == 'refund_open');
    if (!open) return events;
    return <OrderEvent>[
      ...events,
      OrderEvent(
        kind: 'refund_open',
        actor: 'system',
        createdAt: dueAt.add(refundAfter),
      ),
    ];
  }

  @override
  Future<Order> openDispute(
    String id,
    DisputeReason reason, {
    String? detail,
  }) async {
    await _ensureLoaded();
    maybeFailNext();
    // Either party (order-lifecycle.md §2).
    final order = _orderById(id);
    // The one-tap refund is the shopper's, and only while it is open.
    if (reason == DisputeReason.overdue &&
        (order.viewerRole != OrderRole.customer || !order.refundOpen)) {
      throw StateError('A refund can be requested 14 days after the due date');
    }
    final updated =
        _transition(
          order,
          OrderStatus.disputed,
          order.viewerRole.name,
        ).copyWith(
          dispute: OrderDispute(reason: reason, detail: detail),
        );
    _replace(updated);
    return updated;
  }

  @override
  Future<Order> quote(
    String id,
    int quoteCents, {
    required DateTime dueAt,
  }) async {
    await _ensureLoaded();
    maybeFailNext();
    if (quoteCents <= 0) throw StateError('Quote must be positive');
    var order = _orderAs(id, OrderRole.designer);
    if (order.status != OrderStatus.quoted) {
      // Requote while `quoted` replaces the amount without a transition
      // (flows/designer.md §2); otherwise requested → quoted.
      order = _transition(order, OrderStatus.quoted, 'designer');
    }
    final updated = order.copyWith(quoteCents: quoteCents, dueAt: dueAt);
    _replace(updated);
    return updated;
  }

  @override
  Future<Order> decline(String id, DeclineReason reason, {String? note}) async {
    await _ensureLoaded();
    maybeFailNext();
    final order = _orderAs(id, OrderRole.designer);
    final updated = _transition(
      order,
      OrderStatus.declined,
      'designer',
    ).copyWith(declineReason: reason, declineNote: note);
    _replace(updated);
    return updated;
  }

  @override
  Future<Order> startProgress(String id) async {
    await _ensureLoaded();
    maybeFailNext();
    final order = _orderAs(id, OrderRole.designer);
    final updated = _transition(order, OrderStatus.inProgress, 'designer');
    _replace(updated);
    return updated;
  }

  @override
  Future<Order> ship(String id, {String? tracking}) async {
    await _ensureLoaded();
    maybeFailNext();
    final order = _orderAs(id, OrderRole.designer);
    var number = tracking ?? order.tracking;
    var shipping = order.shipping;
    if (shipping != null && shipping.selected != null) {
      // The label is bought with the rate the shopper paid for.
      number = 'FK${order.orderNumber.replaceAll(RegExp(r'\D'), '')}';
      shipping = shipping.copyWith(
        carrier: 'fake',
        trackingNumber: number,
        status: ShipmentStatus.labelCreated,
      );
    }
    final updated = _transition(
      order,
      OrderStatus.shipped,
      'designer',
    ).copyWith(tracking: number, shipping: shipping);
    _replace(updated);
    return updated;
  }

  /// The API's garment table (api/common/internal/shipping/customs.go).
  static const List<ShippingGarment> garments = <ShippingGarment>[
    ShippingGarment(
      type: 'dress',
      label: 'Dress',
      hsCotton: '620442',
      hsSynthetic: '620443',
      hsOther: '620449',
      weightG: 600,
      lengthCm: 40,
      widthCm: 30,
      heightCm: 8,
    ),
    ShippingGarment(
      type: 'gown',
      label: 'Gown',
      hsCotton: '620442',
      hsSynthetic: '620443',
      hsOther: '620449',
      weightG: 1500,
      lengthCm: 50,
      widthCm: 40,
      heightCm: 12,
    ),
    ShippingGarment(
      type: 'skirt',
      label: 'Skirt',
      hsCotton: '620452',
      hsSynthetic: '620453',
      hsOther: '620459',
      weightG: 450,
      lengthCm: 35,
      widthCm: 28,
      heightCm: 7,
    ),
    ShippingGarment(
      type: 'trousers',
      label: 'Trousers',
      hsCotton: '620462',
      hsSynthetic: '620463',
      hsOther: '620469',
      weightG: 550,
      lengthCm: 38,
      widthCm: 30,
      heightCm: 8,
    ),
    ShippingGarment(
      type: 'shirt',
      label: 'Shirt',
      hsCotton: '620520',
      hsSynthetic: '620530',
      hsOther: '620590',
      weightG: 350,
      lengthCm: 35,
      widthCm: 28,
      heightCm: 6,
    ),
    ShippingGarment(
      type: 'blouse',
      label: 'Blouse',
      hsCotton: '620630',
      hsSynthetic: '620640',
      hsOther: '620690',
      weightG: 300,
      lengthCm: 35,
      widthCm: 28,
      heightCm: 5,
    ),
    ShippingGarment(
      type: 'jacket',
      label: 'Jacket',
      hsCotton: '620432',
      hsSynthetic: '620433',
      hsOther: '620439',
      weightG: 900,
      lengthCm: 45,
      widthCm: 35,
      heightCm: 10,
    ),
    ShippingGarment(
      type: 'suit',
      label: 'Suit',
      hsCotton: '620412',
      hsSynthetic: '620413',
      hsOther: '620419',
      weightG: 1800,
      lengthCm: 55,
      widthCm: 40,
      heightCm: 12,
    ),
    ShippingGarment(
      type: 'agbada',
      label: 'Agbada or boubou',
      hsCotton: '621132',
      hsSynthetic: '621133',
      hsOther: '621139',
      weightG: 1700,
      lengthCm: 50,
      widthCm: 40,
      heightCm: 12,
    ),
    ShippingGarment(
      type: 'kaftan',
      label: 'Kaftan',
      hsCotton: '621142',
      hsSynthetic: '621143',
      hsOther: '621149',
      weightG: 700,
      lengthCm: 40,
      widthCm: 32,
      heightCm: 8,
    ),
    ShippingGarment(
      type: 'headwear',
      label: 'Headwear',
      hsCotton: '650500',
      hsSynthetic: '650500',
      hsOther: '650500',
      weightG: 250,
      lengthCm: 35,
      widthCm: 30,
      heightCm: 15,
    ),
    ShippingGarment(
      type: 'accessory',
      label: 'Scarf or accessory',
      hsCotton: '621490',
      hsSynthetic: '621430',
      hsOther: '621490',
      weightG: 200,
      lengthCm: 30,
      widthCm: 20,
      heightCm: 5,
    ),
  ];

  @override
  Future<List<ShippingGarment>> shippingGarments() async => garments;

  /// What a quote was priced for changed: until payment, its rates and the
  /// shopper's choice are dropped so the shipping is quoted again.
  static OrderShipping _requote(Order order, OrderShipping shipping) =>
      order.status == OrderStatus.quoted
      ? shipping.copyWith(
          rates: const <ShippingRate>[],
          selected: null,
          status: ShipmentStatus.quoted,
        )
      : shipping;

  /// The parcel a garment packs into, read from the post's caption.
  static ShippingParcel _estimate(String caption) {
    final lower = caption.toLowerCase();
    final garment = garments.firstWhere(
      (g) => lower.contains(g.type) || lower.contains(g.label.toLowerCase()),
      orElse: () => garments.first,
    );
    return ShippingParcel(
      garmentType: garment.type,
      weightG: garment.weightG,
      lengthCm: garment.lengthCm,
      widthCm: garment.widthCm,
      heightCm: garment.heightCm,
    );
  }

  @override
  Future<Order> setShippingParcel(String id, ShippingParcel parcel) async {
    await _ensureLoaded();
    maybeFailNext();
    final order = _orderAs(id, OrderRole.designer);
    final fields = <String, String>{
      if (!garments.any((g) => g.type == parcel.garmentType))
        'garment_type': 'Pick a garment type',
      if (parcel.weightG < 50 || parcel.weightG > 30000)
        'weight_g': 'Between 50 g and 30 kg',
      for (final (name, v) in <(String, int)>[
        ('length_cm', parcel.lengthCm),
        ('width_cm', parcel.widthCm),
        ('height_cm', parcel.heightCm),
      ])
        if (v < 1 || v > 120) name: 'Between 1 and 120 cm',
    };
    if (fields.isNotEmpty) {
      throw OrderException(OrderErrorCode.shippingInvalid, null, fields);
    }
    final shipping = order.shipping;
    if (shipping == null) {
      throw StateError('The shopper has not asked for shipping yet');
    }
    final updated = order.copyWith(
      shipping: _requote(order, shipping.copyWith(parcel: parcel)),
    );
    _replace(updated);
    return updated;
  }

  @override
  Future<Order> setShippingCustoms(String id, List<CustomsItem> items) async {
    await _ensureLoaded();
    maybeFailNext();
    final order = _orderAs(id, OrderRole.designer);
    final fields = <String, String>{};
    final cleaned = <CustomsItem>[];
    if (items.isEmpty) fields['customs'] = 'At least one item';
    if (items.length > 20) fields['customs'] = 'At most 20 lines';
    for (final (i, item) in items.indexed) {
      final hs = item.hsCode.replaceAll(RegExp(r'[.\s-]'), '');
      if (!RegExp(r'^\d{6}(\d{2}|\d{4})?$').hasMatch(hs)) {
        fields['customs[$i].hs_code'] = 'An HS code has 6, 8 or 10 digits';
      }
      final d = item.description.trim();
      if (d.length < 3 || d.length > 200) {
        fields['customs[$i].description'] =
            'Describe the contents in 3 to 200 characters';
      }
      if (item.quantity < 1 || item.quantity > 99) {
        fields['customs[$i].quantity'] = 'Between 1 and 99';
      }
      if (item.declaredCents <= 0 || item.declaredCents > 100000000000) {
        fields['customs[$i].declared_cents'] =
            'Declared value must be above zero and a realistic price';
      }
      if (!RegExp(r'^[A-Z]{2}$').hasMatch(item.originCountry)) {
        fields['customs[$i].origin_country'] = 'Use a two letter country code';
      }
      cleaned.add(item.copyWith(hsCode: hs, description: d));
    }
    // The declared total is never more than the price of the order.
    if (fields.isEmpty &&
        cleaned.fold<int>(0, (sum, c) => sum + c.declaredCents * c.quantity) >
            (order.quoteCents ?? 0)) {
      fields['customs'] =
          'The declared total can’t be more than the price of the order';
    }
    if (fields.isNotEmpty) {
      throw OrderException(OrderErrorCode.shippingInvalid, null, fields);
    }
    final shipping = order.shipping;
    if (shipping == null) {
      throw StateError('The shopper has not asked for shipping yet');
    }
    final updated = order.copyWith(
      shipping: _requote(order, shipping.copyWith(customs: cleaned)),
    );
    _replace(updated);
    return updated;
  }

  @override
  Future<ShippingAddress?> shipFrom() async => _shipFrom;

  @override
  Future<ShippingAddress> saveShipFrom(ShippingAddress address) async {
    maybeFailNext();
    final fields = _addressProblems(
      name: address.name,
      phone: address.phone,
      line1: address.line1,
      city: address.city,
      state: address.state,
      postalCode: address.postalCode,
      country: address.country,
    );
    if (fields.isNotEmpty) {
      throw OrderException(OrderErrorCode.addressInvalid, null, fields);
    }
    return _shipFrom = address;
  }

  @override
  Future<Order> updateDelivery(String id, DeliveryAddress delivery) async {
    await _ensureLoaded();
    maybeFailNext();
    final order = _orderAs(id, OrderRole.customer);
    final fields = _addressProblems(
      name: delivery.recipientName,
      phone: delivery.phone,
      line1: delivery.line1,
      city: delivery.city,
      state: delivery.state,
      postalCode: delivery.postalCode,
      country: delivery.country,
    );
    if (fields.isNotEmpty) {
      throw OrderException(OrderErrorCode.addressInvalid, null, fields);
    }
    if (order.status != OrderStatus.requested &&
        order.status != OrderStatus.quoted) {
      throw StateError('The delivery address can’t change after payment');
    }
    final updated = order.copyWith(delivery: delivery, shipping: null);
    _replace(updated);
    return updated;
  }

  @override
  Future<Order> quoteShipping(String id) async {
    await _ensureLoaded();
    maybeFailNext();
    if (!shippingEnabled) {
      throw const OrderException(OrderErrorCode.shippingUnavailable);
    }
    final order = _orderAs(id, OrderRole.customer);
    final quote = order.quoteCents;
    if (order.status != OrderStatus.quoted || quote == null) {
      throw StateError('Shipping is quoted once the designer has priced it');
    }
    final from = _shipFrom;
    if (from == null) {
      throw const OrderException(OrderErrorCode.shipFromMissing);
    }
    final to = order.delivery;
    final fields = to == null
        ? const <String, String>{'line1': 'Required'}
        : _addressProblems(
            name: to.recipientName,
            phone: to.phone,
            line1: to.line1,
            city: to.city,
            state: to.state,
            postalCode: to.postalCode,
            country: to.country,
          );
    if (fields.isNotEmpty) {
      throw OrderException(OrderErrorCode.addressInvalid, null, fields);
    }
    final international = from.country != to!.country;
    final base = !international ? 800 : 5200;
    final usd = base + base ~/ 4;
    // The dev set's rates are naira per unit, so one US dollar of carriage
    // is the dollar's naira rate over the order currency's.
    final rates = kSampleFxRates.perUnit;
    final mult = (rates['USD'] ?? 1) / (rates[order.currency] ?? 1);
    final expires = _now().add(const Duration(hours: 24));
    final customs = !international
        ? const <CustomsItem>[]
        : (order.shipping?.customs.isNotEmpty ?? false)
        ? order.shipping!.customs
        : <CustomsItem>[
            CustomsItem(
              description: order.post.caption.split(' — ').first,
              hsCode: '621139',
              originCountry: from.country,
              quantity: 1,
              declaredCents: quote,
            ),
          ];
    // Every parcel is insured at its declared value, never above the price
    // of the order (R58).
    final declared = customs.fold<int>(
      0,
      (sum, item) => sum + item.declaredCents * item.quantity,
    );
    final insured = international && declared < quote ? declared : quote;
    ShippingRate rate(String service, double factor, int lo, int hi) =>
        ShippingRate(
          id: 'fake-${service.toLowerCase()}',
          carrier: 'fake',
          service: service,
          amountCents: (usd * factor * mult).round(),
          // The fake carrier insures at 1.5 % of the declared value.
          insuranceCents: insured * 15 ~/ 1000,
          insuredCents: insured,
          currency: order.currency,
          etaMinDays: lo,
          etaMaxDays: hi,
          dutiesIncluded: false,
          expiresAt: expires,
        );
    final updated = order.copyWith(
      shipping: OrderShipping(
        international: international,
        currency: order.currency,
        rates: <ShippingRate>[
          rate('Express', 1.6, international ? 1 : 1, international ? 4 : 2),
          rate('Standard', 1, international ? 3 : 1, international ? 7 : 3),
        ],
        dutiesPayer: international
            ? DutiesPayer.buyerAtDelivery
            : DutiesPayer.none,
        dutiesNote: international
            ? 'Import duties and taxes are set by ${to.country} customs and '
                  'are not in this price. The carrier collects them from you '
                  'when the parcel is delivered.'
            : '',
        status: ShipmentStatus.quoted,
        parcel: order.shipping?.parcel ?? _estimate(order.post.caption),
        events: const <TrackingEvent>[],
        customs: customs,
      ),
    );
    _replace(updated);
    return updated;
  }

  @override
  Future<Order> selectShipping(String id, String rateId) async {
    await _ensureLoaded();
    maybeFailNext();
    final order = _orderAs(id, OrderRole.customer);
    final shipping = order.shipping;
    if (order.status != OrderStatus.quoted || shipping == null) {
      throw StateError('Ask for shipping quotes first');
    }
    final rate = shipping.rates.where((r) => r.id == rateId).firstOrNull;
    if (rate == null) throw StateError('Unknown shipping rate');
    final updated = order.copyWith(
      shipping: shipping.copyWith(
        selected: rate,
        status: ShipmentStatus.selected,
      ),
    );
    _replace(updated);
    return updated;
  }

  /// Test seam: the carrier reports the parcel's next step (the API takes
  /// the same events by webhook or polling); a delivered report starts the
  /// auto-release clock and leaves the order shipped.
  Future<Order> advanceTracking(String id) async {
    await _ensureLoaded();
    final order = _orderById(id);
    final shipping = order.shipping;
    if (shipping?.trackingNumber == null) {
      throw StateError('No parcel to track');
    }
    const steps = <(ShipmentStatus, String, String)>[
      (ShipmentStatus.inTransit, 'Picked up and on its way', 'Origin hub'),
      (ShipmentStatus.inTransit, 'Cleared customs', 'Destination country'),
      (ShipmentStatus.outForDelivery, 'Out for delivery', 'Destination city'),
      (ShipmentStatus.delivered, 'Delivered', 'Destination city'),
    ];
    final n = shipping!.events.length;
    if (n >= steps.length) return order;
    final (status, description, location) = steps[n];
    var updated = order.copyWith(
      shipping: shipping.copyWith(
        status: status,
        events: <TrackingEvent>[
          ...shipping.events,
          TrackingEvent(
            key: 'fake-${n + 1}',
            status: status,
            description: description,
            location: location,
            occurredAt: _now(),
          ),
        ],
      ),
    );
    // A carrier's delivery starts the auto-release clock: the order stays
    // shipped and the payment held until the shopper confirms or it runs out.
    if (status == ShipmentStatus.delivered &&
        order.status == OrderStatus.shipped) {
      updated = updated.copyWith(
        autoReleaseAt: _now().add(const Duration(days: 14)),
      );
    }
    _replace(updated);
    return updated;
  }

  /// The rules the API applies per country, for the fields the fake knows.
  static Map<String, String> _addressProblems({
    required String name,
    required String phone,
    required String line1,
    required String city,
    required String state,
    required String postalCode,
    required String country,
  }) {
    const postcodes = <String, (String, String)>{
      'US': (r'^\d{5}(-\d{4})?$', '94107'),
      'GB': (r'^[A-Za-z]{1,2}\d[A-Za-z\d]? ?\d[A-Za-z]{2}$', 'SW1A 1AA'),
      'NG': (r'^\d{6}$', '100001'),
      'KE': (r'^\d{5}$', '00100'),
      'ZA': (r'^\d{4}$', '2196'),
      'DE': (r'^\d{5}$', '10115'),
    };
    final out = <String, String>{};
    for (final (field, value) in <(String, String)>[
      ('name', name),
      ('line1', line1),
      ('city', city),
      ('state', state),
    ]) {
      if (value.trim().isEmpty) out[field] = 'Required';
    }
    if (!RegExp(r'^\+?[0-9][0-9 ()-]{5,18}[0-9]$').hasMatch(phone.trim())) {
      out['phone'] = 'Enter a phone number with the country code';
    }
    if (!RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      out['country'] = 'Use a two letter country code';
      return out;
    }
    if (postcodes[country] case (final pattern, final example)) {
      final code = postalCode.trim();
      if (code.isEmpty) {
        out['postal_code'] = 'Required, for example $example';
      } else if (!RegExp(pattern).hasMatch(code)) {
        out['postal_code'] = 'Not a $country postcode, for example $example';
      }
    }
    return out;
  }
}
