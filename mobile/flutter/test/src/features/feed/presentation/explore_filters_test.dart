import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/data/reference_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/explore_filters.dart';
import 'package:flutter_test/flutter_test.dart';

Post _post(
  String id, {
  int? price,
  String currency = 'NGN',
  String? city,
  int likes = 0,
  List<String> tags = const <String>[],
  int day = 1,
}) => Post(
  id: id,
  designer: PostDesigner(
    id: 'd-$id',
    username: 'u-$id',
    displayName: id,
    locality: city,
  ),
  caption: '',
  styleTags: tags,
  media: const <PostMedia>[],
  likeCount: likes,
  commentCount: 0,
  createdAt: DateTime(2026, 12, day),
  basePriceCents: price,
  currency: currency,
);

List<String> _ids(List<Post> posts) => <String>[for (final p in posts) p.id];

void main() {
  final posts = <Post>[
    _post(
      'a',
      price: 2000000,
      city: 'Lagos',
      likes: 3,
      tags: ['ankara'],
    ),
    _post(
      'b',
      price: 5000000,
      city: 'Abuja',
      likes: 9,
      tags: ['menswear'],
      day: 3,
    ),
    _post('c', price: 20000000, city: 'Lagos', likes: 1, day: 2),
    _post('d', city: 'Accra', likes: 5, day: 4),
    _post('e', price: 30000, currency: 'GBP', city: 'London', day: 5),
  ];

  test('the default shows only Fits You on the chip row', () {
    expect(const ExploreFilters().chipSelection, <int>{0});
  });

  test('chips: a category replaces Fits You, again goes back, All clears', () {
    var f = const ExploreFilters().tapChip(4);
    expect(f.fitsYou, isFalse);
    expect(f.category, ExploreCategory.ankara);
    expect(f.chipSelection, <int>{4});
    f = f.tapChip(4);
    expect(f.fitsYou, isTrue);
    expect(f.category, isNull);
    f = f.tapChip(1);
    expect(f.chipSelection, <int>{1});
    f = f.tapChip(0);
    expect(f.chipSelection, <int>{0});
  });

  test('a category never filters the loaded posts, the server does', () {
    final f = const ExploreFilters().tapChip(4);
    expect(f.category, ExploreCategory.ankara);
    expect(
      _ids(f.apply(posts, rates: kSampleFxRates)),
      _ids(posts),
    );
  });

  test('each chip names the category the server filters by', () {
    expect(
      <String?>[for (final c in ExploreCategory.values) c.serverValue],
      <String?>[
        null,
        'women',
        'men',
        'ankara',
        'aso_oke',
        'lagos',
      ],
    );
    final men = const ExploreFilters().tapChip(3);
    expect(men.category, ExploreCategory.men);
    expect(men.categoryFor(searching: false), 'men');
    // A search never sends the category; All and Fits You send none.
    expect(men.categoryFor(searching: true), isNull);
    expect(const ExploreFilters().categoryFor(searching: false), isNull);
    expect(
      const ExploreFilters().tapChip(1).categoryFor(searching: false),
      isNull,
    );
  });

  test('a price band keeps posts priced in its currency, no quotes', () {
    ExploreFilters band(PriceBand b, [String currency = 'NGN']) =>
        ExploreFilters(band: b, currency: currency);
    expect(
      _ids(
        band(
          PriceBand.budget,
        ).apply(posts, rates: kSampleFxRates),
      ),
      <String>['a'],
    );
    expect(
      _ids(
        band(
          PriceBand.mid,
        ).apply(posts, rates: kSampleFxRates),
      ),
      <String>[
        'b',
      ],
    );
    expect(
      _ids(
        band(
          PriceBand.premium,
        ).apply(posts, rates: kSampleFxRates),
      ),
      <String>['c'],
    );
    // £300 against the naira edges at the API's rates (£15 and £61).
    expect(
      _ids(
        band(
          PriceBand.premium,
          'GBP',
        ).apply(posts, rates: kSampleFxRates),
      ),
      <String>['e'],
    );
    expect(
      _ids(
        band(
          PriceBand.budget,
          'GBP',
        ).apply(posts, rates: kSampleFxRates),
      ),
      isEmpty,
    );
    // No rates yet: no band can be read, so a band keeps nothing.
    expect(
      _ids(band(PriceBand.budget).apply(posts, rates: null)),
      isEmpty,
    );
  });

  test("band edges are the API's naira edges at the API's rates, two "
      'significant figures', () {
    expect(bandEdges('NGN', kSampleFxRates), (2500000, 10000000));
    // 25,000 / 1,500 = 16.67 and 100,000 / 1,500 = 66.67 dollars.
    expect(bandEdges('USD', kSampleFxRates), (1700, 6700));
    // Yen has no minor unit: 25,000 / 10.3 = 2,427 and 9,709 yen.
    expect(bandEdges('JPY', kSampleFxRates), (2400, 9700));
    expect(bandEdges('CHF', kSampleFxRates), isNull);
    expect(bandEdges('USD', null), isNull);
  });

  test("the price row offers the API's currencies, the viewer's own "
      'first', () {
    const rates = FxTable(
      base: 'NGN',
      perUnit: <String, double>{'NGN': 1, 'USD': 1500, 'GHS': 140},
    );
    expect(priceCurrencies(rates, 'GHS'), <String>['GHS', 'NGN', 'USD']);
    expect(priceCurrencies(rates, 'chf'), <String>['NGN', 'USD', 'GHS']);
    expect(priceCurrencies(rates, null), <String>['NGN', 'USD', 'GHS']);
    expect(priceCurrencies(null, 'USD'), isEmpty);
    // No currency is assumed until the viewer opens the price row.
    expect(const ExploreFilters().currency, isNull);
  });

  test('city filters by the designer city', () {
    const f = ExploreFilters(city: 'Lagos');
    expect(
      _ids(f.apply(posts, rates: kSampleFxRates)),
      <String>['a', 'c'],
    );
  });

  test('sorts order the grid and put quotes last', () {
    List<String> sorted(ExploreSort s) => _ids(
      ExploreFilters(
        sort: s,
      ).apply(posts, rates: kSampleFxRates),
    );
    expect(sorted(ExploreSort.bestMatch), <String>['a', 'b', 'c', 'd', 'e']);
    expect(sorted(ExploreSort.newest), <String>['e', 'd', 'b', 'c', 'a']);
    expect(sorted(ExploreSort.mostLiked), <String>['b', 'd', 'a', 'c', 'e']);
    expect(sorted(ExploreSort.priceLow).last, 'd');
    expect(sorted(ExploreSort.priceHigh).last, 'd');
    expect(sorted(ExploreSort.priceHigh).first, 'c');
  });

  test('sheetActive follows the sheet fields only', () {
    expect(const ExploreFilters().sheetActive, isFalse);
    expect(const ExploreFilters(city: 'Lagos').sheetActive, isTrue);
    expect(const ExploreFilters(fitsYou: false).sheetActive, isFalse);
  });
}
