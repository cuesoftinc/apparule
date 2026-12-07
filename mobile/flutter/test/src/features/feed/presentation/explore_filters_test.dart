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

  test('a category keeps its tagged posts, a search skips it', () {
    final f = const ExploreFilters().tapChip(4);
    expect(_ids(f.apply(posts, searching: false)), <String>['a']);
    expect(_ids(f.apply(posts, searching: true)).length, posts.length);
  });

  test('a price band keeps posts priced in its currency, no quotes', () {
    ExploreFilters band(PriceBand b, [String currency = 'NGN']) =>
        ExploreFilters(band: b, currency: currency);
    expect(
      _ids(band(PriceBand.budget).apply(posts, searching: false)),
      <String>['a'],
    );
    expect(_ids(band(PriceBand.mid).apply(posts, searching: false)), <String>[
      'b',
    ]);
    expect(
      _ids(band(PriceBand.premium).apply(posts, searching: false)),
      <String>['c'],
    );
    expect(
      _ids(band(PriceBand.budget, 'GBP').apply(posts, searching: false)),
      <String>['e'],
    );
  });

  test("the band starts on the viewer's currency, never an assumed one", () {
    expect(bandCurrencyFor('GBP'), 'GBP');
    expect(bandCurrencyFor('JPY'), isNull);
    expect(bandCurrencyFor(null), isNull);
    expect(const ExploreFilters().currency, isNull);
    // With no currency named, a band keeps nothing rather than guess one.
    expect(
      const ExploreFilters(
        band: PriceBand.budget,
      ).apply(posts, searching: false),
      isEmpty,
    );
  });

  test('city filters by the designer city', () {
    const f = ExploreFilters(city: 'Lagos');
    expect(_ids(f.apply(posts, searching: false)), <String>['a', 'c']);
  });

  test('sorts order the grid and put quotes last', () {
    List<String> sorted(ExploreSort s) =>
        _ids(ExploreFilters(sort: s).apply(posts, searching: false));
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
