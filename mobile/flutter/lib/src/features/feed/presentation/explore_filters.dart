import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:flutter/foundation.dart';

/// The browse categories in the Figma Chip Row order after Fits You.
enum ExploreCategory {
  all,
  women,
  men,
  ankara,
  asoOke,
  lagos;

  Set<String>? get tags => switch (this) {
    ExploreCategory.all => null,
    ExploreCategory.women => const <String>{
      'bridal',
      'bridesmaids',
      'weddingdress',
      'eveningwear',
      'evening',
      'ballgown',
      'mermaid',
      'asoebi',
      'silkslip',
      'redgown',
      'dress',
    },
    ExploreCategory.men => const <String>{
      'menswear',
      'groom',
      'groomsmen',
      'weddingmenswear',
    },
    ExploreCategory.ankara => const <String>{'ankara'},
    ExploreCategory.asoOke => const <String>{'asooke'},
    ExploreCategory.lagos => const <String>{'lagos', 'lagosbride'},
  };
}

/// The price bands of `GET /explore?price_band` (budget, mid, premium).
enum PriceBand { budget, mid, premium }

/// The currencies the price band offers, in the order the sheet draws them.
const List<String> kPriceCurrencies = <String>[
  'NGN',
  'USD',
  'GBP',
  'EUR',
  'GHS',
];

/// Band edges in minor units per currency: below the first is budget, from
/// the first up to the second is mid, above the second is premium. Naira
/// follows the API (25k and 100k); the rest are Apparule's own until the
/// C37 rate table lands.
const Map<String, (int, int)> kBandEdges = <String, (int, int)>{
  'NGN': (2500000, 10000000),
  'USD': (50000, 150000),
  'GBP': (40000, 120000),
  'EUR': (100000, 300000),
  'GHS': (150000, 500000),
};

/// How the results are ordered.
enum ExploreSort { bestMatch, newest, mostLiked, priceLow, priceHigh }

/// The Discover filters the chip row and the filter sheet share.
@immutable
class ExploreFilters {
  const ExploreFilters({
    this.fitsYou = true,
    this.category,
    this.band,
    this.currency = 'NGN',
    this.city,
    this.sort = ExploreSort.bestMatch,
  });

  /// Rank by proximity to the viewer's measurements and city.
  final bool fitsYou;
  final ExploreCategory? category;
  final PriceBand? band;

  /// The currency the [band] is read in; only posts priced in it match.
  final String currency;
  final String? city;
  final ExploreSort sort;

  /// The sheet's fields only, not the chip row's.
  bool get sheetActive =>
      band != null || city != null || sort != ExploreSort.bestMatch;

  ExploreFilters copyWith({
    bool? fitsYou,
    ExploreCategory? Function()? category,
    PriceBand? Function()? band,
    String? currency,
    String? Function()? city,
    ExploreSort? sort,
  }) => ExploreFilters(
    fitsYou: fitsYou ?? this.fitsYou,
    category: category != null ? category() : this.category,
    band: band != null ? band() : this.band,
    currency: currency ?? this.currency,
    city: city != null ? city() : this.city,
    sort: sort ?? this.sort,
  );

  /// Chip row index (Fits You, then the categories) of what is on; All when
  /// nothing narrows the grid.
  Set<int> get chipSelection => <int>{
    if (fitsYou) 0,
    if (category != null) category!.index + 1,
    if (!fitsYou && category == null) 1,
  };

  /// The chip row tap: Fits You toggles, a category replaces Fits You, All
  /// clears both, tapping the lit category goes back to Fits You.
  ExploreFilters tapChip(int index) {
    if (index == 0) {
      return copyWith(fitsYou: !fitsYou);
    }
    final next = ExploreCategory.values[index - 1];
    if (next == ExploreCategory.all) {
      return copyWith(fitsYou: false, category: () => null);
    }
    return next == category
        ? copyWith(fitsYou: true, category: () => null)
        : copyWith(fitsYou: false, category: () => next);
  }

  /// The posts the filters keep, ordered by [sort]; a search skips the
  /// category tags.
  List<Post> apply(List<Post> posts, {required bool searching}) {
    final tags = category?.tags;
    final edges = kBandEdges[currency];
    final kept = <Post>[
      for (final post in posts)
        if ((searching || tags == null || post.styleTags.any(tags.contains)) &&
            (city == null || post.designer.locality == city) &&
            (band == null || _inBand(post, edges)))
          post,
    ];
    switch (sort) {
      case ExploreSort.bestMatch:
        break;
      case ExploreSort.newest:
        kept.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      case ExploreSort.mostLiked:
        kept.sort((a, b) => b.likeCount.compareTo(a.likeCount));
      case ExploreSort.priceLow:
        kept.sort(
          (a, b) => _price(a, high: false).compareTo(_price(b, high: false)),
        );
      case ExploreSort.priceHigh:
        kept.sort(
          (a, b) => _price(b, high: true).compareTo(_price(a, high: true)),
        );
    }
    return kept;
  }

  bool _inBand(Post post, (int, int)? edges) {
    final price = post.basePriceCents;
    if (price == null || edges == null || post.currency != currency) {
      return false;
    }
    return switch (band!) {
      PriceBand.budget => price < edges.$1,
      PriceBand.mid => price >= edges.$1 && price <= edges.$2,
      PriceBand.premium => price > edges.$2,
    };
  }

  /// Quote-on-request posts sort last either way.
  static int _price(Post post, {required bool high}) =>
      post.basePriceCents ?? (high ? -1 : 1 << 62);

  @override
  bool operator ==(Object other) =>
      other is ExploreFilters &&
      other.fitsYou == fitsYou &&
      other.category == category &&
      other.band == band &&
      other.currency == currency &&
      other.city == city &&
      other.sort == sort;

  @override
  int get hashCode =>
      Object.hash(fitsYou, category, band, currency, city, sort);
}
