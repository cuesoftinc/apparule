import 'dart:async' show unawaited;

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/ui/money_input.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/presentation/boost_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show EditableText, Image, Scaffold, Scrollable;

import 'ads_screens_test.dart' show open;

/// An advertiser whose country and region map to no priced currency: asked
/// with none, the rate card names no currency and only lists the priced
/// ones; asked in one of them it is priced in it; [unsupported] ones are
/// refused as the API refuses them.
class _NoOwnCurrency extends AdsRepositoryFake {
  _NoOwnCurrency({this.unsupported = const <String>{}});

  final Set<String> unsupported;
  final List<String?> reads = <String?>[];

  static const List<AdCurrency> _priced = <AdCurrency>[
    AdCurrency(code: 'NGN', provider: 'paystack', available: true),
    AdCurrency(code: 'USD', provider: 'stripe', available: true),
  ];

  @override
  Future<RateCard> rateCard({String? currency, String? region}) async {
    reads.add(currency);
    if (currency != null && unsupported.contains(currency)) {
      throw ApiFailure(
        'currency_unsupported',
        status: 422,
        code: 'currency_unsupported',
      );
    }
    if (currency == null) {
      return const RateCard(
        currency: '',
        currencies: _priced,
        minimumMinor: 0,
        feedCpmMinor: 0,
        storyCpmMinor: 0,
      );
    }
    final base = await super.rateCard(currency: currency, region: region);
    return RateCard(
      currency: currency,
      currencies: _priced,
      minimumMinor: base.minimumMinor,
      feedCpmMinor: base.feedCpmMinor,
      storyCpmMinor: base.storyCpmMinor,
    );
  }
}

/// With no currency of the advertiser's own the ads flows never dead-end:
/// the advertiser chooses from the rate card's currencies.
void main() {
  testWidgets('a new campaign with no currency of its own offers the '
      "rate card's currencies, holds the Budget step until one is chosen, "
      'then prices it', (tester) async {
    final ads = _NoOwnCurrency();
    await open(tester, '/ads/new', ads: ads);
    await tester.tap(find.byType(Image).first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Continue'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Continue'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Set Budget and Dates'), findsOneWidget);
    expect(find.text('Choose the currency to pay in'), findsOneWidget);
    expect(find.textContaining('Minimum'), findsNothing);
    // No currency: even with a budget typed, Continue does not move on.
    await tester.enterText(
      find.descendant(
        of: find.byType(MoneyInput),
        matching: find.byType(EditableText),
      ),
      '50000',
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Continue'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Set Budget and Dates'), findsOneWidget);

    final before = ads.reads.length;
    await tester.tap(find.text('Choose the currency to pay in'));
    await tester.pumpAndSettle();
    expect(find.text('Naira'), findsOneWidget);
    expect(find.text('Dollar'), findsOneWidget);
    // Opening the picker asks for no card: the choices are already there.
    expect(ads.reads.length, before);
    await tester.tap(find.text('Dollar'));
    await tester.pumpAndSettle();
    expect(ads.reads.last, 'USD');
    expect(find.text(r'Dollar ($)'), findsOneWidget);
    expect(find.textContaining(r'Minimum $'), findsOneWidget);
  });

  testWidgets('a boost in a currency ads are not priced in, with none of '
      'its own, offers the currencies and boosts in the chosen one', (
    tester,
  ) async {
    final ads = _NoOwnCurrency(unsupported: const <String>{'NGN'});
    await open(tester, '/', ads: ads);
    unawaited(
      showBoostSheet(
        tester.element(find.byType(Scaffold).first),
        postId: 'post-iyabo-agbada-royal',
      ),
    );
    await tester.pumpAndSettle();
    expect(ads.reads, <String?>['NGN', null]);
    expect(find.text('Could not load this boost'), findsNothing);
    expect(find.text('Choose the currency to pay in'), findsOneWidget);
    expect(find.text('Naira'), findsOneWidget);
    await tester.tap(find.text('Dollar'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(ads.reads.last, 'USD');
    expect(find.textContaining(r'Min $'), findsOneWidget);
    final boost = find.textContaining(r'Boost for $');
    expect(boost, findsOneWidget);
    final before = (await ads.campaigns()).length;
    await tester.tap(boost);
    await tester.pumpAndSettle();
    final after = await ads.campaigns();
    expect(after.length, before + 1);
    expect(after.any((c) => c.currency == 'USD'), isTrue);
  });
}
