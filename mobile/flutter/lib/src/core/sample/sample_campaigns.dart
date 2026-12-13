import 'package:apparule/src/core/sample/sample_clock.dart';
import 'package:apparule/src/core/sample/sample_prices.dart';

/// One ad campaign. The receipt equals its payment and budget.
class SampleCampaign {
  const SampleCampaign({
    required this.id,
    required this.owner,
    required this.name,
    required this.status,
    required this.still,
    required this.budget,
    required this.spent,
    required this.reached,
    required this.clicks,
    required this.saves,
    required this.dailyReach,
    required this.paidAgo,
    this.placements = 'Feed and Stories',
    this.cta = 'Shop the Look',
    this.rejectionReasons = const <String>[],
  });

  final String id;
  final String owner;
  final String name;

  /// `draft`, `in_review`, `rejected`, `scheduled`, `active`, `paused`,
  /// `budget_used`, `ended`.
  final String status;
  final String still;
  final SamplePrice budget;
  final SamplePrice spent;
  final int reached;
  final int clicks;
  final int saves;

  /// Reach per day, Monday to Sunday of the last week.
  final List<int> dailyReach;
  final Duration paidAgo;
  final String placements;
  final String cta;
  final List<String> rejectionReasons;

  DateTime get paidAt => sampleAgo(paidAgo);

  /// 0 to 1, spent over budget.
  double get spendFraction => spent.minor / budget.minor;
}

/// The campaigns of the designer persona.
const List<SampleCampaign> sampleCampaigns = <SampleCampaign>[
  SampleCampaign(
    id: 'cmp-adaora-mermaid',
    owner: 'maisonadaora',
    name: 'Ivory Mermaid Promotion',
    status: 'active',
    still: 'adaora-ivory-mermaid',
    budget: SamplePrice.ngn(1250000),
    spent: SamplePrice.ngn(840000),
    reached: 680,
    clicks: 40,
    saves: 14,
    dailyReach: <int>[80, 120, 190, 140, 210, 110, 40],
    paidAgo: Duration(days: 4),
  ),
  SampleCampaign(
    id: 'cmp-adaora-slip',
    owner: 'maisonadaora',
    name: 'Satin Slip Launch',
    status: 'in_review',
    still: 'adaora-satin-slip',
    budget: SamplePrice.ngn(800000),
    spent: SamplePrice.ngn(0),
    reached: 0,
    clicks: 0,
    saves: 0,
    dailyReach: <int>[0, 0, 0, 0, 0, 0, 0],
    paidAgo: Duration(hours: 2),
  ),
  SampleCampaign(
    id: 'cmp-adaora-corset',
    owner: 'maisonadaora',
    name: 'Corset Gown Promo',
    status: 'rejected',
    still: 'adaora-corset-gown',
    budget: SamplePrice.ngn(500000),
    spent: SamplePrice.ngn(0),
    reached: 0,
    clicks: 0,
    saves: 0,
    dailyReach: <int>[0, 0, 0, 0, 0, 0, 0],
    paidAgo: Duration(days: 1),
    rejectionReasons: <String>['The image has too much text'],
  ),
  SampleCampaign(
    id: 'cmp-adaora-cape',
    owner: 'maisonadaora',
    name: 'Velvet Cape Season',
    status: 'ended',
    still: 'adaora-velvet-cape',
    budget: SamplePrice.ngn(1000000),
    spent: SamplePrice.ngn(1000000),
    reached: 2100,
    clicks: 130,
    saves: 52,
    dailyReach: <int>[300, 420, 380, 410, 290, 200, 100],
    paidAgo: Duration(days: 20),
  ),
  SampleCampaign(
    id: 'cmp-kemi-aso-ebi',
    owner: 'kemi.asoebi',
    name: 'Aso-Ebi Season Ad',
    status: 'active',
    still: 'kemi-lace-asoebi',
    budget: SamplePrice.usd(200000),
    spent: SamplePrice.usd(60000),
    reached: 3200,
    clicks: 210,
    saves: 77,
    dailyReach: <int>[400, 520, 610, 480, 700, 350, 140],
    paidAgo: Duration(days: 2),
    cta: 'Learn More',
  ),
];
