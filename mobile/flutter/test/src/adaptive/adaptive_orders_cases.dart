import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository_fake.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/domain/order_exception.dart';
import 'package:apparule/src/features/orders/presentation/pad/order_detail_pad.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';
import '../../helpers/reduced_motion.dart';
import 'adaptive_helpers.dart';

/// Orders whose list never answers (the loading frames).
class PendingOrders extends OrderRepositoryFake {
  @override
  Future<List<Order>> orders() => Completer<List<Order>>().future;

  @override
  Future<Order> order(String id) => Completer<Order>().future;
}

/// The seeded orders with every measurement copy erased, as the API serves
/// a kept order of a deleted customer.
class ErasedSnapshotOrders extends OrderRepositoryFake {
  @override
  Future<Order> order(String id) async =>
      (await super.order(
        id,
      )).copyWith(
        snapshot: const OrderSnapshot(method: '', measurements: []),
      );
}

/// Orders that fail to load (the error frames).
class FailingOrders extends OrderRepositoryFake {
  @override
  Future<List<Order>> orders() => Future<List<Order>>.error(StateError('no'));

  @override
  Future<Order> order(String id) => Future<Order>.error(StateError('no'));
}

/// Four copies of every order, so the list scrolls in its columns too.
class ManyOrders extends OrderRepositoryFake {
  @override
  Future<List<Order>> orders() async => <Order>[
    for (var copy = 0; copy < 4; copy++)
      for (final order in await super.orders())
        copy == 0 ? order : order.copyWith(id: '${order.id}-$copy'),
  ];
}

/// No orders at all (the empty frame).
class EmptyOrders extends OrderRepositoryFake {
  @override
  Future<List<Order>> orders() async => <Order>[];
}

/// One order the signed-in person may not see.
class NoAccessOrders extends OrderRepositoryFake {
  @override
  Future<Order> order(String id) =>
      Future<Order>.error(NoAccessError('forbidden'));
}

/// A submit that waits (the Submitting frame).
class SlowSubmitOrders extends OrderRepositoryFake {
  final Completer<Order> gate = Completer<Order>();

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
  }) => gate.future;
}

/// Threads that load slowly, empty, or fail on the second read.
class ThreadStates extends ConversationRepositoryFake {
  ThreadStates(this.mode);

  /// loading, empty or refresh.
  final String mode;
  int _calls = 0;

  @override
  Future<ConversationThread> thread(String id) async {
    if (mode == 'loading') return Completer<ConversationThread>().future;
    final real = await super.thread(id);
    if (mode == 'empty') {
      return ConversationThread(
        summary: real.summary,
        members: real.members,
        messages: const <Message>[],
        memberAvatars: real.memberAvatars,
        memberNames: real.memberNames,
        memberCities: real.memberCities,
      );
    }
    if (_calls++ > 0) throw StateError('offline');
    return real;
  }
}

/// A vault with no sessions, or one that never answers or fails.
class VaultStates extends MeasurementRepositoryFake {
  VaultStates(this.mode);

  final String mode;

  @override
  Future<List<MeasurementSession>> vaultSessions() {
    return switch (mode) {
      'empty' => Future<List<MeasurementSession>>.value(
        const <MeasurementSession>[],
      ),
      'error' => Future<List<MeasurementSession>>.error(StateError('no')),
      _ => Completer<List<MeasurementSession>>().future,
    };
  }
}

/// The seeded order of each lifecycle state.
const Map<String, String> orderIds = <String, String>{
  'in_progress': 'req-apr-1042',
  'requested': 'req-apr-1031',
  'quoted': 'req-apr-1033',
  'declined': 'req-apr-1012',
  'paid': 'req-apr-1036',
  'shipped': 'req-apr-1044',
  'delivered': 'req-apr-1058',
  'disputed': 'req-apr-1018',
  'refunded': 'req-apr-1009',
  'cancelled': 'req-apr-1005',
};

const String requestPost = 'post-adaora-ivory-mermaid';

/// Boots the app at the given size on a route over the given fakes and
/// settles it (bounded: skeletons never settle).
Future<void> bootOrders(
  WidgetTester tester,
  Size size,
  String route, {
  OrderRepositoryFake? orders,
  ConversationRepositoryFake? conversations,
  MeasurementRepositoryFake? measurements,
  bool dark = false,
}) async {
  useWindow(tester, size);
  disableTestAnimations(tester);
  if (dark) {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  }
  await pumpBootedApp(
    tester,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    orderRepository: orders ?? OrderRepositoryFake(),
    conversationRepository: conversations,
    measurementRepository: measurements,
    preferences: <String, Object>{'capture_guide_seen': true},
  );
  routerOf(tester).go(route);
  await settle(tester);
}

/// Pumps long enough for fakes and transitions, never waiting on repeating
/// animations.
Future<void> settle(WidgetTester tester, [int frames = 8]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

/// A frame of the Orders family: the Figma code, its name and how to reach
/// it from a fresh boot at a window size.
class OrdersCase {
  const OrdersCase(this.code, this.name, this.open);

  final String code;
  final String name;
  final Future<void> Function(WidgetTester tester, Size size, {bool dark}) open;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      120,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(finder.first);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(finder.first);
  await settle(tester);
}

Future<void> _detail(
  WidgetTester tester,
  Size size,
  String status, {
  bool dark = false,
}) => bootOrders(tester, size, '/orders/${orderIds[status]}', dark: dark);

Future<void> _request(
  WidgetTester tester,
  Size size, {
  bool dark = false,
  OrderRepositoryFake? orders,
  MeasurementRepositoryFake? measurements,
}) => bootOrders(
  tester,
  size,
  '/request/$requestPost',
  orders: orders,
  measurements: measurements,
  dark: dark,
);

Future<void> _toStep2(WidgetTester tester) async {
  await _tap(tester, find.text('Continue'));
}

/// Every frame of the family, in the order of the Figma pictures.
final List<OrdersCase> ordersCases = <OrdersCase>[
  OrdersCase(
    '7a',
    'Orders',
    (t, s, {dark = false}) => bootOrders(t, s, '/orders', dark: dark),
  ),
  OrdersCase(
    '7b',
    'Orders Loading',
    (t, s, {dark = false}) =>
        bootOrders(t, s, '/orders', orders: PendingOrders(), dark: dark),
  ),
  OrdersCase(
    '7c',
    'Orders Empty',
    (t, s, {dark = false}) =>
        bootOrders(t, s, '/orders', orders: EmptyOrders(), dark: dark),
  ),
  OrdersCase(
    '7d',
    'Orders Error',
    (t, s, {dark = false}) =>
        bootOrders(t, s, '/orders', orders: FailingOrders(), dark: dark),
  ),
  OrdersCase(
    '7e',
    'Order Thread',
    (t, s, {dark = false}) =>
        bootOrders(t, s, '/messages/order/req-apr-1042', dark: dark),
  ),
  OrdersCase(
    '7f',
    'Order Thread Loading',
    (t, s, {dark = false}) => bootOrders(
      t,
      s,
      '/messages/order/req-apr-1042',
      conversations: ThreadStates('loading'),
      dark: dark,
    ),
  ),
  OrdersCase('7g', 'Order Thread Error', (t, s, {dark = false}) async {
    await bootOrders(
      t,
      s,
      '/messages/order/req-apr-1042',
      conversations: ThreadStates('refresh'),
      dark: dark,
    );
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(t);
  }),
  OrdersCase(
    '7h',
    'Order Thread Empty',
    (t, s, {dark = false}) => bootOrders(
      t,
      s,
      '/messages/order/req-apr-1042',
      conversations: ThreadStates('empty'),
      dark: dark,
    ),
  ),
  OrdersCase(
    '7i',
    'Order Detail In Progress',
    (t, s, {dark = false}) => _detail(t, s, 'in_progress', dark: dark),
  ),
  OrdersCase(
    '7j',
    'Order Detail Requested',
    (t, s, {dark = false}) => _detail(t, s, 'requested', dark: dark),
  ),
  OrdersCase(
    '7k',
    'Order Detail Quoted',
    (t, s, {dark = false}) => _detail(t, s, 'quoted', dark: dark),
  ),
  OrdersCase(
    '7l',
    'Order Detail Declined',
    (t, s, {dark = false}) => _detail(t, s, 'declined', dark: dark),
  ),
  OrdersCase(
    '7m',
    'Order Detail Paid',
    (t, s, {dark = false}) => _detail(t, s, 'paid', dark: dark),
  ),
  OrdersCase(
    '7n',
    'Order Detail Shipped',
    (t, s, {dark = false}) => _detail(t, s, 'shipped', dark: dark),
  ),
  OrdersCase(
    '7o',
    'Order Detail Delivered',
    (t, s, {dark = false}) => _detail(t, s, 'delivered', dark: dark),
  ),
  OrdersCase(
    '7p',
    'Order Detail Disputed',
    (t, s, {dark = false}) => _detail(t, s, 'disputed', dark: dark),
  ),
  OrdersCase(
    '7q',
    'Order Detail Refunded',
    (t, s, {dark = false}) => _detail(t, s, 'refunded', dark: dark),
  ),
  OrdersCase(
    '7r',
    'Order Detail Cancelled',
    (t, s, {dark = false}) => _detail(t, s, 'cancelled', dark: dark),
  ),
  OrdersCase('7s', 'Order Detail Dispute', (t, s, {dark = false}) async {
    await _detail(t, s, 'in_progress', dark: dark);
    await _tap(t, find.text('Something Wrong?'));
    await _fillDispute(t);
  }),
  OrdersCase('7t', 'Order Detail Dispute Error', (t, s, {dark = false}) async {
    final orders = OrderRepositoryFake();
    await bootOrders(
      t,
      s,
      '/orders/${orderIds['in_progress']}',
      orders: orders,
      dark: dark,
    );
    await _tap(t, find.text('Something Wrong?'));
    await _fillDispute(t);
    orders.failNext = StateError('offline');
    await _tap(t, find.text('Submit Dispute'));
  }),
  OrdersCase('7u', 'Order Detail Details', (t, s, {dark = false}) async {
    await _detail(t, s, 'in_progress', dark: dark);
    await _tap(t, find.byType(PadOrderLook));
  }),
  OrdersCase(
    '7v',
    'Order Detail Loading',
    (t, s, {dark = false}) => bootOrders(
      t,
      s,
      '/orders/${orderIds['in_progress']}',
      orders: PendingOrders(),
      dark: dark,
    ),
  ),
  OrdersCase(
    '7w',
    'Order Detail Error',
    (t, s, {dark = false}) => bootOrders(
      t,
      s,
      '/orders/${orderIds['in_progress']}',
      orders: FailingOrders(),
      dark: dark,
    ),
  ),
  OrdersCase(
    '7x',
    'Order Detail No Access',
    (t, s, {dark = false}) => bootOrders(
      t,
      s,
      '/orders/${orderIds['in_progress']}',
      orders: NoAccessOrders(),
      dark: dark,
    ),
  ),
  const OrdersCase('7y', 'Request an Outfit Step 1', _request),
  OrdersCase('7z', 'Request an Outfit Step 1 Stale', (
    t,
    s, {
    dark = false,
  }) async {
    await _request(t, s, dark: dark);
    await _tap(t, find.text('Stale'));
  }),
  OrdersCase(
    '7aa',
    'Request an Outfit Step 1 Loading',
    (t, s, {dark = false}) =>
        _request(t, s, measurements: VaultStates('loading'), dark: dark),
  ),
  OrdersCase(
    '7ab',
    'Request an Outfit Step 1 Error',
    (t, s, {dark = false}) =>
        _request(t, s, measurements: VaultStates('error'), dark: dark),
  ),
  OrdersCase(
    '7ac',
    'Request an Outfit Step 1 Empty',
    (t, s, {dark = false}) =>
        _request(t, s, measurements: VaultStates('empty'), dark: dark),
  ),
  OrdersCase('7ae', 'Request an Outfit Step 2', (t, s, {dark = false}) async {
    await _request(t, s, dark: dark);
    await _toStep2(t);
  }),
  OrdersCase('7af', 'Request an Outfit Step 2 Incomplete', (
    t,
    s, {
    dark = false,
  }) async {
    await _request(t, s, dark: dark);
    await _toStep2(t);
    await t.enterText(find.byType(EditableText).first, '');
    await settle(t);
  }),
  OrdersCase('7ag', 'Request an Outfit Step 3', (t, s, {dark = false}) async {
    await _request(t, s, dark: dark);
    await _toStep2(t);
    await _tap(t, find.text('Continue'));
  }),
  OrdersCase('7ah', 'Request an Outfit Step 3 Submitting', (
    t,
    s, {
    dark = false,
  }) async {
    await _request(t, s, orders: SlowSubmitOrders(), dark: dark);
    await _toStep2(t);
    await _tap(t, find.text('Continue'));
    await _tap(t, find.text('Submit Request'));
  }),
  OrdersCase('7ai', 'Request an Outfit Step 3 Error', (
    t,
    s, {
    dark = false,
  }) async {
    final orders = OrderRepositoryFake();
    await _request(t, s, orders: orders, dark: dark);
    await _toStep2(t);
    await _tap(t, find.text('Continue'));
    orders.failNext = const OrderException(OrderErrorCode.networkFailed);
    await _tap(t, find.text('Submit Request'));
  }),
  OrdersCase('7aj', 'Request an Outfit Step 3 Duplicate', (
    t,
    s, {
    dark = false,
  }) async {
    final orders = OrderRepositoryFake();
    await _request(t, s, orders: orders, dark: dark);
    await _toStep2(t);
    await _tap(t, find.text('Continue'));
    orders.failNext = const OrderException(OrderErrorCode.duplicateRequest);
    await _tap(t, find.text('Submit Request'));
  }),
  OrdersCase('7ak', 'Request an Outfit Sent', (t, s, {dark = false}) async {
    await _request(t, s, dark: dark);
    await _toStep2(t);
    await _tap(t, find.text('Continue'));
    await _tap(t, find.text('Submit Request'));
  }),
];

/// Picks the first dispute reason and types the details, as the Figma
/// dispute frame shows them.
Future<void> _fillDispute(WidgetTester tester) async {
  await _tap(tester, find.text('What went wrong?'));
  await _tap(tester, find.text('Size doesn’t fit'));
  await tester.enterText(
    find.byType(EditableText).first,
    'Sleeves are shorter than my measurements.',
  );
  await settle(tester);
}

/// The order status each detail case expects on screen.
OrderStatus statusOf(String key) => OrderStatus.fromWireName(key);
