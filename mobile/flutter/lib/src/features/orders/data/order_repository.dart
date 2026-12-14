import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/domain/shipping.dart';
import 'package:apparule/src/features/orders/domain/thread_message.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'order_repository.g.dart';

/// Abstract order repository — C5/C8 (mobile-implementation.md §3).
/// Every mutation is a REAL lifecycle transition validated against the
/// order-lifecycle.md §1 table (the web mock store's semantics); illegal
/// moves throw [StateError], they never silently no-op.
abstract class OrderRepository {
  /// One page of the signed-in user's orders in [role], newest first (C8).
  /// A viewer with no designer profile has no designer book: that page is
  /// empty.
  Future<PagedPage<Order>> ordersPage(OrderRole role, {String? cursor});

  /// One order by id.
  Future<Order> order(String id);

  /// The order's message thread, oldest first (SOC-005, MI-17).
  Future<List<ThreadMessage>> messages(String orderId);

  /// Appends to the thread; the counterparty sends one scripted reply per
  /// thread (web store parity — gives MI-17 a real payoff over fakes).
  Future<ThreadMessage> sendMessage(String orderId, String body);

  /// Sends the photos at [paths] (device or bundled files, up to ten) as one
  /// message with an optional caption. Each photo goes up through the order's
  /// attachment ticket and the message names them by media id, in order.
  Future<ThreadMessage> sendPhotos(
    String orderId,
    List<String> paths, {
    String body = '',
  });

  /// C5 submit: freezes the measurement snapshot the caller picked
  /// (order-lifecycle.md §1 — later vault changes never mutate an order).
  /// The post/designer summary arrives as plain values because
  /// repositories never reference each other (mobile-implementation.md
  /// §3) — the C5 ViewModel bridges the post domain into this call.
  /// [sessionId] is the vault session the API freezes the snapshot from.
  /// [fabricId] and [colourId] are the choice made in Try On, the designer's
  /// ids or the app's preset ids. [idempotencyKey] is the one key of the
  /// request in progress, so a send that is repeated after a lost answer
  /// (or a killed app) opens one order.
  Future<Order> submitRequest({
    required OrderPostSummary post,
    required OrderParty designer,
    required OrderSnapshot snapshot,
    required DeliveryAddress delivery,
    String? sessionId,
    String fabric,
    String colour,
    String notes,
    int? budgetCents,
    DateTime? targetDate,
    String? fabricId,
    String? colourId,
    String? idempotencyKey,
  });

  /// Pre-fills C5 step 2 from the most recent order (data-model.md §6.3 —
  /// no saved address book in v1); `null` when no orders exist.
  Future<DeliveryAddress?> lastDeliveryAddress();

  /// Customer pays the quote — escrow hold (quoted → paid).
  Future<Order> pay(String id);

  /// Customer confirms delivery — payout releases (shipped → delivered).
  Future<Order> confirmDelivery(String id);

  /// Customer withdraws (requested) or rejects the quote (quoted).
  Future<Order> cancel(String id);

  /// Either party opens a dispute — payout freezes
  /// (paid/in_progress/shipped → disputed).
  Future<Order> openDispute(String id, DisputeReason reason, {String? detail});

  /// Designer quotes (requested → quoted; requote while quoted replaces
  /// the amount without a transition, flows/designer.md §2).
  Future<Order> quote(String id, int quoteCents, {required DateTime dueAt});

  /// Designer declines with a required reason and an optional note to
  /// the customer (requested → declined; pages.md B3 "reason enum +
  /// optional note" — web `orders-repo.decline(id, reason, note)`).
  Future<Order> decline(String id, DeclineReason reason, {String? note});

  /// Designer starts work (paid → in_progress).
  Future<Order> startProgress(String id);

  /// Designer ships, tracking optional (in_progress → shipped). When the
  /// shopper paid for carrier shipping the label is bought here and its
  /// tracking number replaces [tracking].
  Future<Order> ship(String id, {String? tracking});

  /// Customer asks the carrier for live rates (R48); throws an
  /// OrderException `shippingUnavailable` when no carrier is configured,
  /// `shipFromMissing` before the designer set a pickup address and
  /// `addressInvalid` (with fields) for a delivery address a country rejects.
  Future<Order> quoteShipping(String id);

  /// Customer chooses a rate; pay then adds it to the designer's price.
  Future<Order> selectShipping(String id, String rateId);

  /// Customer corrects the delivery address until payment starts; a quote
  /// made for the old address is dropped.
  Future<Order> updateDelivery(String id, DeliveryAddress delivery);

  /// The garment types and the HS code of each fibre (the designer's pickers).
  Future<List<ShippingGarment>> shippingGarments();

  /// Designer corrects the parcel as weighed and packed; an OrderException
  /// `shippingInvalid` names the fields that fail.
  Future<Order> setShippingParcel(String id, ShippingParcel parcel);

  /// Designer confirms the customs declaration: HS code, contents, quantity,
  /// declared value and origin per line.
  Future<Order> setShippingCustoms(String id, List<CustomsItem> items);

  /// The designer's pickup address, or null before one is set.
  Future<ShippingAddress?> shipFrom();

  /// Designer saves the pickup address, validated per country.
  Future<ShippingAddress> saveShipFrom(ShippingAddress address);
}

/// Overridden per entrypoint (di.dart) — no default implementation exists
/// until the API wave lands `*Remote` (mobile-implementation.md §6).
@Riverpod(keepAlive: true)
OrderRepository orderRepository(Ref ref) => throw UnimplementedError(
  'orderRepository must be overridden with a *Fake or *Remote '
  'implementation (mobile-implementation.md §6)',
);
