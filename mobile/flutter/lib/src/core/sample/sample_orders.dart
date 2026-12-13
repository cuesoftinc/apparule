import 'package:apparule/src/core/sample/sample_clock.dart';
import 'package:apparule/src/core/sample/sample_prices.dart';

/// One of the ten seeded orders, one per lifecycle state. Every projection
/// (Orders list, order card, Inbox row, thread, notification, detail)
/// derives from this one row, so the status never differs between screens.
class SampleOrder {
  const SampleOrder({
    required this.id,
    required this.number,
    required this.designer,
    required this.status,
    required this.title,
    required this.still,
    required this.quote,
    required this.requestedAgo,
  });

  /// The seed id, `req-apr-1042`.
  final String id;

  /// The label the app shows, `APR-1042`.
  final String number;
  final String designer;

  /// The lifecycle wire name (`in_progress`).
  final String status;
  final String title;
  final String still;
  final SamplePrice? quote;
  final Duration requestedAgo;

  DateTime get requestedAt => sampleAgo(requestedAgo);
}

/// The orders, matching `assets/seed/dev/orders.json` by id, designer and
/// status (the world test reads the file).
const List<SampleOrder> sampleOrders = <SampleOrder>[
  SampleOrder(
    id: 'req-apr-1042',
    number: 'APR-1042',
    designer: 'maisonadaora',
    status: 'in_progress',
    title: 'Ivory Mermaid Gown',
    still: 'adaora-ivory-mermaid',
    quote: SamplePrice.ngn(4500000),
    requestedAgo: Duration(days: 4),
  ),
  SampleOrder(
    id: 'req-apr-1058',
    number: 'APR-1058',
    designer: 'yabathreadclub',
    status: 'delivered',
    title: 'Ankara Bomber',
    still: 'ytc-ankara-bomber',
    quote: SamplePrice.ngn(6200000),
    requestedAgo: Duration(days: 30),
  ),
  SampleOrder(
    id: 'req-apr-1031',
    number: 'APR-1031',
    designer: 'iyabo.asooke',
    status: 'requested',
    title: 'Royal Agbada',
    still: 'iyabo-agbada-royal',
    quote: null,
    requestedAgo: Duration(hours: 5),
  ),
  SampleOrder(
    id: 'req-apr-1033',
    number: 'APR-1033',
    designer: 'maisonadaora',
    status: 'quoted',
    title: 'Lace Aso-Ebi Set',
    still: 'adaora-lace-aso-ebi',
    quote: SamplePrice.ngn(4000000),
    requestedAgo: Duration(days: 1),
  ),
  SampleOrder(
    id: 'req-apr-1036',
    number: 'APR-1036',
    designer: 'yabathreadclub',
    status: 'paid',
    title: 'Night Set',
    still: 'ytc-night-set',
    quote: SamplePrice.ngn(3500000),
    requestedAgo: Duration(days: 3),
  ),
  SampleOrder(
    id: 'req-apr-1044',
    number: 'APR-1044',
    designer: 'iyabo.asooke',
    status: 'shipped',
    title: 'Aso-Oke Jacket',
    still: 'iyabo-asooke-jacket',
    quote: SamplePrice.ngn(2200000),
    requestedAgo: Duration(days: 12),
  ),
  SampleOrder(
    id: 'req-apr-1018',
    number: 'APR-1018',
    designer: 'iyabo.asooke',
    status: 'disputed',
    title: 'Wedding Agbada',
    still: 'iyabo-wedding-agbada',
    quote: SamplePrice.ngn(3000000),
    requestedAgo: Duration(days: 20),
  ),
  SampleOrder(
    id: 'req-apr-1012',
    number: 'APR-1012',
    designer: 'maisonadaora',
    status: 'declined',
    title: 'Blush Ballgown',
    still: 'adaora-blush-ballgown',
    quote: null,
    requestedAgo: Duration(days: 25),
  ),
  SampleOrder(
    id: 'req-apr-1009',
    number: 'APR-1009',
    designer: 'maisonadaora',
    status: 'refunded',
    title: 'Ivory Mermaid Gown',
    still: 'adaora-ivory-mermaid',
    quote: SamplePrice.ngn(4200000),
    requestedAgo: Duration(days: 40),
  ),
  SampleOrder(
    id: 'req-apr-1005',
    number: 'APR-1005',
    designer: 'yabathreadclub',
    status: 'cancelled',
    title: 'Co-Ord Set',
    still: 'ytc-co-ord',
    quote: null,
    requestedAgo: Duration(days: 50),
  ),
];
