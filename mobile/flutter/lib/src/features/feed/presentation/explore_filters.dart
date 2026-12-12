import 'dart:math' as math;

import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/utils/money.dart';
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

  /// The `category` of `GET /explore` (R120): the server filters in SQL, so
  /// a page is full of the category; null for All.
  String? get serverValue => switch (this) {
    ExploreCategory.all => null,
    ExploreCategory.women => 'women',
    ExploreCategory.men => 'men',
    ExploreCategory.ankara => 'ankara',
    ExploreCategory.asoOke => 'aso_oke',
    ExploreCategory.lagos => 'lagos',
  };
}

/// The price bands of `GET /explore?price_band` (budget, mid, premium).
enum PriceBand { budget, mid, premium }

/// The currency `GET /explore?price_band` reads its bands in, and its edges
/// in minor units (api.md §5: budget under 25,000, mid up to 100,000,
/// premium above). A contract fact, never a default for anyone: every other
/// currency's edges are these converted at the API's exchange rates.
const ({String currency, int midMinor, int premiumMinor}) _apiBands = (
  currency: 'NGN',
  midMinor: 2500000,
  premiumMinor: 10000000,
);

/// Band edges in [currency]'s minor units: below the first is budget, from
/// the first up to the second is mid, above the second is premium. The
/// API's edges converted at [rates] and rounded to two significant figures;
/// null while the rates are unknown or [currency] has none.
(int, int)? bandEdges(String currency, FxTable? rates) {
  final from = rates?.perUnit[_apiBands.currency];
  final to = rates?.perUnit[currency.toUpperCase()];
  if (from == null || to == null || to <= 0) return null;
  int convert(int minor) {
    final major =
        minor / math.pow(10, currencyExponent(_apiBands.currency)) * from / to;
    return (_twoFigures(major) * math.pow(10, currencyExponent(currency)))
        .round();
  }

  return (convert(_apiBands.midMinor), convert(_apiBands.premiumMinor));
}

double _twoFigures(double value) {
  if (value <= 0) return 0;
  final step = math.pow(10, (math.log(value) / math.ln10).floor() - 1);
  return (value / step).round() * step.toDouble();
}

/// The currencies the price row offers: every one the API's rate table
/// prices, the viewer's own first.
List<String> priceCurrencies(FxTable? rates, String? viewer) {
  final codes = rates?.perUnit.keys.toList() ?? const <String>[];
  final own = viewer?.toUpperCase();
  return <String>[
    if (own != null && codes.contains(own)) own,
    for (final code in codes)
      if (code != own) code,
  ];
}

/// How the results are ordered.
enum ExploreSort { bestMatch, newest, mostLiked, priceLow, priceHigh }

/// The Discover filters the chip row and the filter sheet share.
@immutable
class ExploreFilters {
  const ExploreFilters({
    this.fitsYou = true,
    this.category,
    this.band,
    this.currency,
    this.city,
    this.sort = ExploreSort.bestMatch,
  });

  /// Rank by proximity to the viewer's measurements and city.
  final bool fitsYou;
  final ExploreCategory? category;
  final PriceBand? band;

  /// The currency the [band] is read in; only posts priced in it match.
  /// Null until the viewer opens the price row, which starts on their own.
  final String? currency;
  final String? city;
  final ExploreSort sort;

  /// A category chip or a sheet field narrows the grid: the results are the
  /// page, with no browse sections above them.
  bool get narrowed => category != null || sheetActive;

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

  /// The `category` query a Discover read sends: the lit chip's server
  /// value, none while a search is on or for All.
  String? categoryFor({required bool searching}) =>
      searching ? null : category?.serverValue;

  /// The posts the filters keep, ordered by [sort]; a band reads its edges
  /// at [rates]. The category is the server's: it never filters here.
  List<Post> apply(List<Post> posts, {required FxTable? rates}) {
    final code = currency;
    final edges = code == null ? null : bandEdges(code, rates);
    final kept = <Post>[
      for (final post in posts)
        if ((city == null || post.designer.locality == city) &&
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
