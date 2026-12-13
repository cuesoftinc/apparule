import 'dart:async' show unawaited;

import 'package:apparule/src/features/ads/data/ads_json.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/data/iap_store.dart';
import 'package:apparule/src/features/ads/data/iap_store_fake.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ad_receipts_screen.dart';
import 'package:apparule/src/features/ads/presentation/boost_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import 'ads_screens_test.dart' show open;

/// Promotion credit (R112): unspent budget of an App Store campaign, spent on
/// the next campaign on any platform.
void main() {
  group('How credit shares a payment', () {
    CreditSplit split(int available, int budget, {bool apple = false}) =>
        splitCredit(
          availableMinor: available,
          budgetMinor: budget,
          vatRateBps: 750,
          apple: apple,
        );

    test('credit that covers a budget pays all of it, with no VAT', () {
      final s = split(3000, 2500);
      expect((s.credit, s.cash, s.vatMinor), (2500, 0, 0));
      expect(s.covers, isTrue);
    });

    test('less credit pays part, VAT only on the cash', () {
      final s = split(1000, 4000);
      expect((s.credit, s.cash), (1000, 3000));
      expect(s.vatMinor, 225);
      expect(s.covers, isFalse);
      expect(s.used, isTrue);
    });

    test('the checkout is never left less than the minimum cash', () {
      final s = split(3990, 4000);
      expect((s.credit, s.cash), (3900, 100));
    });

    test('no credit is the whole budget in cash', () {
      final s = split(0, 4000);
      expect((s.credit, s.cash, s.used), (0, 4000, false));
    });

    test(
      'a tier bought on iOS is not split: credit pays all of it or none',
      () {
        expect(split(1000, 2500, apple: true).used, isFalse);
        expect(split(1000, 2500, apple: true).cash, 2500);
        expect(split(2500, 2500, apple: true).covers, isTrue);
      },
    );
  });

  group('What the server sends', () {
    test('a checkout carries the credit and a receipt shows it', () {
      final cost = costFromJson(<String, dynamic>{
        'amount_minor': 0,
        'budget_minor': 1500,
        'credit_minor': 1500,
        'currency': 'USD',
        'vat': <String, dynamic>{
          'rate_bps': 0,
          'amount_minor': 0,
          'reason': 'Paid with promotion credit',
        },
      }, 1500);
      expect(
        (cost.totalMinor, cost.creditMinor, cost.budgetMinor),
        (0, 1500, 1500),
      );
      final r = receiptFromJson(<String, dynamic>{
        'id': 'r1',
        'campaign_id': 'c1',
        'amount_minor': 1500,
        'currency': 'USD',
        'issued_at': '2026-12-10T10:00:00Z',
        'provider': 'promo_credit',
        'credit_minor': 1500,
        'vat': <String, dynamic>{
          'rate_bps': 0,
          'amount_minor': 0,
          'reason': '',
        },
      });
      expect(r.paidWithCredit, isTrue);
      expect((r.budgetMinor, r.totalMinor), (1500, 0));
      final credit = creditFromJson(<String, dynamic>{
        'balances': <dynamic>[
          <String, dynamic>{'currency': 'USD', 'balance_minor': 1860},
        ],
      });
      expect(credit.of('USD'), 1860);
      expect(credit.of('NGN'), 0);
    });

    test('a mixed receipt is the whole budget, the credit and the cash', () {
      final r = receiptFromJson(<String, dynamic>{
        'id': 'r2',
        'campaign_id': 'c2',
        'amount_minor': 2140,
        'currency': 'USD',
        'issued_at': '2026-12-10T10:00:00Z',
        'provider': 'paystack',
        'credit_minor': 1860,
        'vat': <String, dynamic>{
          'rate_bps': 750,
          'amount_minor': 161,
          'reason': '',
        },
      });
      expect((r.budgetMinor, r.totalMinor), (4000, 2301));
    });
  });

  group('The fake repository', () {
    Future<Campaign> approved(AdsRepositoryFake ads, int budget) => ads.create(
      AdDraft(
        name: 'Boost',
        placements: const <AdPlacement>[AdPlacement.feed],
        audience: const AudienceDraft(),
        currency: 'USD',
        budgetMinor: budget,
        startsAt: DateTime.now().add(const Duration(days: 3)),
        endsAt: DateTime.now().add(const Duration(days: 10)),
        postId: 'post-iyabo-agbada-royal',
        headline: 'Agbada',
        cta: 'view_profile',
      ),
    );

    test(
      'credit that covers a campaign pays it with no purchase and is spent',
      () async {
        final ads = AdsRepositoryFake(
          apple: true,
          credit: <String, int>{'USD': 3000},
        );
        final made = await approved(ads, 2500);
        final checkout = await ads.pay(made.id);
        expect(checkout.paidWithCredit, isTrue);
        expect(checkout.paidWithApple, isFalse);
        expect(checkout.productId, isNull);
        expect(checkout.cost.totalMinor, 0);
        expect(checkout.cost.creditMinor, 2500);
        expect((await ads.credit()).of('USD'), 3000);
        expect(
          await ads.verifyPayment(made.id, checkout.reference),
          AdPaymentState.settled,
        );
        expect((await ads.credit()).of('USD'), 500);
      },
    );

    test(
      'a tier is bought whole on iOS when the credit does not cover it',
      () async {
        final ads = AdsRepositoryFake(
          apple: true,
          credit: <String, int>{'USD': 1000},
        );
        final made = await approved(ads, 2500);
        final checkout = await ads.pay(made.id);
        expect(checkout.paidWithApple, isTrue);
        expect(checkout.cost.creditMinor, 0);
        expect((await ads.credit()).of('USD'), 1000);
      },
    );
  });

  group('Boost Sheet', () {
    testWidgets(
      'on iOS, credit that covers a tier pays it with no store purchase',
      (
        tester,
      ) async {
        final store = IapStoreFake();
        final ads = await open(
          tester,
          '/',
          ads: AdsRepositoryFake(
            apple: true,
            credit: <String, int>{'USD': 3000},
          ),
          iapStore: store,
          overrides: [iapActiveProvider.overrideWithValue(true)],
        );
        unawaited(
          showBoostSheet(
            tester.element(find.byType(Scaffold).first),
            postId: 'post-iyabo-agbada-royal',
          ),
        );
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 1));
        // The tier the credit covers: no store price, the credit says so.
        await tester.tap(find.text(r'$24.99').first);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Promotion credit pays all of this.'), findsWidgets);
        expect(find.text('Boost with Credit'), findsOneWidget);
        await tester.tap(find.text('Boost with Credit'));
        await tester.pumpAndSettle();
        expect(find.text('Campaign Payment'), findsOneWidget);
        expect(find.text('Promotion Credit'), findsOneWidget);
        await tester.tap(find.text('Pay with Credit'));
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.pumpAndSettle();
        expect(store.bought, isEmpty);
        expect((await ads.credit()).of('USD'), 500);
      },
    );

    testWidgets(
      'on iOS, credit short of a tier is shown and the tier is still bought',
      (
        tester,
      ) async {
        final store = IapStoreFake();
        await open(
          tester,
          '/',
          ads: AdsRepositoryFake(
            apple: true,
            credit: <String, int>{'USD': 1000},
          ),
          iapStore: store,
          overrides: [iapActiveProvider.overrideWithValue(true)],
        );
        unawaited(
          showBoostSheet(
            tester.element(find.byType(Scaffold).first),
            postId: 'post-iyabo-agbada-royal',
          ),
        );
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 1));
        expect(
          find.text(
            r'You have $10 in promotion credit. '
            'It pays a campaign in full when it covers it.',
          ),
          findsWidgets,
        );
        expect(find.textContaining('Boost with Credit'), findsNothing);
      },
    );

    testWidgets('with no credit nothing about credit shows', (tester) async {
      await open(tester, '/', ads: AdsRepositoryFake());
      unawaited(
        showBoostSheet(
          tester.element(find.byType(Scaffold).first),
          postId: 'post-iyabo-agbada-royal',
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('romotion credit'), findsNothing);
    });
  });

  group('Receipts', () {
    Receipt receipt({
      required String provider,
      required int amount,
      required int credit,
      int vat = 0,
    }) => Receipt(
      campaignId: 'c1',
      title: 'Aso oke launch',
      amountMinor: amount,
      currency: 'USD',
      paidAt: DateTime.utc(2026, 12, 10),
      number: 'APR-AD-202612-00002',
      provider: provider,
      creditMinor: credit,
      vat: AdVat(rateBps: vat == 0 ? 0 : 750, amountMinor: vat, reason: ''),
    );

    testWidgets('a receipt paid with credit says so and charged nothing', (
      tester,
    ) async {
      await open(tester, '/');
      unawaited(
        showAdReceiptSheet(
          tester.element(find.byType(Scaffold).first),
          receipt(provider: 'promo_credit', amount: 1500, credit: 1500),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Promotion Credit'), findsNWidgets(2));
      expect(find.text(r'−$15'), findsOneWidget);
      expect(find.text(r'$0'), findsOneWidget);
      expect(find.textContaining('VAT'), findsNothing);
    });

    testWidgets(
      'a part-credit receipt shows the credit beside the cash and its VAT',
      (tester) async {
        await open(tester, '/');
        unawaited(
          showAdReceiptSheet(
            tester.element(find.byType(Scaffold).first),
            receipt(provider: 'paystack', amount: 2140, credit: 1860, vat: 161),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(r'$40'), findsOneWidget);
        expect(find.text(r'−$18.60'), findsOneWidget);
        expect(find.text(r'$23.01'), findsOneWidget);
      },
    );
  });
}
