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
    designer: 'amara.designs',
    status: 'in_progress',
    title: 'Ankara Maxi Skirt Set',
    still: 'wax-ensemble',
    quote: SamplePrice.ngn(4500000),
    requestedAgo: Duration(days: 4),
  ),
  SampleOrder(
    id: 'req-apr-1058',
    number: 'APR-1058',
    designer: 'maisonbisi',
    status: 'delivered',
    title: 'Lace Aso Ebi Set',
    still: 'lace-aso-ebi',
    quote: SamplePrice.ngn(6200000),
    requestedAgo: Duration(days: 30),
  ),
  SampleOrder(
    id: 'req-apr-1031',
    number: 'APR-1031',
    designer: 'tunde.o',
    status: 'requested',
    title: 'Senator Suit',
    still: 'adire-kaftan',
    quote: null,
    requestedAgo: Duration(hours: 5),
  ),
  SampleOrder(
    id: 'req-apr-1033',
    number: 'APR-1033',
    designer: 'amara.designs',
    status: 'quoted',
    title: 'Ankara Wrap Dress',
    still: 'red-gown',
    quote: SamplePrice.ngn(4000000),
    requestedAgo: Duration(days: 1),
  ),
  SampleOrder(
    id: 'req-apr-1036',
    number: 'APR-1036',
    designer: 'maisonbisi',
    status: 'paid',
    title: 'Aso Ebi Blouse',
    still: 'aso-ebi-set',
    quote: SamplePrice.ngn(3500000),
    requestedAgo: Duration(days: 3),
  ),
  SampleOrder(
    id: 'req-apr-1044',
    number: 'APR-1044',
    designer: 'tunde.o',
    status: 'shipped',
    title: 'Agbada',
    still: 'royal-agbada',
    quote: SamplePrice.ngn(2200000),
    requestedAgo: Duration(days: 12),
  ),
  SampleOrder(
    id: 'req-apr-1018',
    number: 'APR-1018',
    designer: 'tunde.o',
    status: 'disputed',
    title: 'Two-Piece Suit',
    still: 'grand-boubou',
    quote: SamplePrice.ngn(3000000),
    requestedAgo: Duration(days: 20),
  ),
  SampleOrder(
    id: 'req-apr-1012',
    number: 'APR-1012',
    designer: 'amara.designs',
    status: 'declined',
    title: 'Gele Set',
    still: 'bridal-gown',
    quote: null,
    requestedAgo: Duration(days: 25),
  ),
  SampleOrder(
    id: 'req-apr-1009',
    number: 'APR-1009',
    designer: 'amara.designs',
    status: 'refunded',
    title: 'Kaftan',
    still: 'embroidered-kaftan',
    quote: SamplePrice.ngn(4200000),
    requestedAgo: Duration(days: 40),
  ),
  SampleOrder(
    id: 'req-apr-1005',
    number: 'APR-1005',
    designer: 'maisonbisi',
    status: 'cancelled',
    title: 'Corset Gown',
    still: 'evening-abaya',
    quote: null,
    requestedAgo: Duration(days: 50),
  ),
];
