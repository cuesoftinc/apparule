import 'dart:async' show unawaited;
import 'dart:convert';
import 'dart:io';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/data/iap_delivery.dart';
import 'package:apparule/src/features/ads/data/iap_store.dart';
import 'package:apparule/src/features/ads/data/iap_store_fake.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ad_checkout.dart';
import 'package:apparule/src/features/ads/presentation/boost_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import 'ads_screens_test.dart' show open;

/// A repository that refuses the next verifies the way the server would.
class _Refusing extends AdsRepositoryFake {
  _Refusing(this.error) : super(apple: true);

  ApiFailure? error;
  int calls = 0;

  @override
  Future<IapTransactionState> verifyAppleTransaction(String signed) async {
    calls++;
    final e = error;
    if (e != null) throw e;
    return super.verifyAppleTransaction(signed);
  }
}

Future<(AdsRepositoryFake, Campaign, AdCheckout)> _approved(
  AdsRepositoryFake ads,
) async {
  final made = await ads.create(
    AdDraft(
      name: 'Boost',
      placements: const <AdPlacement>[AdPlacement.feed],
      audience: const AudienceDraft(),
      currency: 'USD',
      budgetMinor: 2500,
      startsAt: DateTime.now().add(const Duration(days: 3)),
      endsAt: DateTime.now().add(const Duration(days: 10)),
      postId: 'post-iyabo-agbada-royal',
      headline: 'Agbada',
      cta: 'view_profile',
    ),
  );
  final checkout = await ads.pay(made.id);
  return (ads, made, checkout);
}

void main() {
  group('Promotion tiers', () {
    test('the fake store and repository sell exactly tiers.json', () {
      final json =
          jsonDecode(
                File(
                  '../../api/common/internal/iap/tiers.json',
                ).readAsStringSync(),
              )
              as Map<String, dynamic>;
      final tiers = (json['tiers'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(tiers, isNotEmpty);
      expect(AdsRepositoryFake.appleTiers.length, tiers.length);
      for (var i = 0; i < tiers.length; i++) {
        final t = AdsRepositoryFake.appleTiers[i];
        expect(t.tier, tiers[i]['tier']);
        expect(t.productId, tiers[i]['product_id']);
        expect(t.budgetMinor, tiers[i]['budget_minor']);
      }
      final store = IapStoreFake();
      expect(store.prices.keys.toSet(), {
        for (final t in tiers) t['product_id'] as String,
      });
    });
  });

  group('Apple checkout', () {
    late IapStoreFake store;
    late IapDelivery delivery;

    Future<IapEnd> pay(AdsRepositoryFake ads, AdCheckout checkout) async {
      store = IapStoreFake();
      delivery = IapDelivery(
        store: store,
        repo: ads,
        retryEvery: const Duration(milliseconds: 10),
        patience: const Duration(milliseconds: 200),
      );
      addTearDown(delivery.dispose);
      return runAppleCheckout(
        store,
        delivery,
        checkout,
        timeout: const Duration(seconds: 2),
      );
    }

    test('settles, then finishes the purchase and activates the ad', () async {
      final (ads, c, checkout) = await _approved(
        AdsRepositoryFake(apple: true),
      );
      expect(await pay(ads, checkout), IapEnd.settled);
      expect(store.bought.single.productId, checkout.productId);
      expect(store.bought.single.accountToken, checkout.appAccountToken);
      expect(store.finished.length, 1);
      expect((await ads.campaign(c.id)).status, CampaignStatus.active);
    });

    test('a closed sheet is cancelled and nothing is finished', () async {
      final (ads, _, checkout) = await _approved(
        AdsRepositoryFake(apple: true),
      );
      store = IapStoreFake(outcome: IapStatus.canceled);
      delivery = IapDelivery(store: store, repo: ads);
      addTearDown(delivery.dispose);
      final end = await runAppleCheckout(store, delivery, checkout);
      expect(end, IapEnd.cancelled);
      expect(store.finished, isEmpty);
    });

    test('a failed purchase is failed and nothing is finished', () async {
      final (ads, _, checkout) = await _approved(
        AdsRepositoryFake(apple: true),
      );
      store = IapStoreFake(outcome: IapStatus.failed);
      delivery = IapDelivery(store: store, repo: ads);
      addTearDown(delivery.dispose);
      expect(await runAppleCheckout(store, delivery, checkout), IapEnd.failed);
      expect(store.finished, isEmpty);
    });

    test('Ask to Buy waits and leaves the purchase unfinished', () async {
      final (ads, _, checkout) = await _approved(
        AdsRepositoryFake(apple: true),
      );
      store = IapStoreFake(outcome: IapStatus.pending);
      delivery = IapDelivery(store: store, repo: ads);
      addTearDown(delivery.dispose);
      expect(await runAppleCheckout(store, delivery, checkout), IapEnd.pending);
      expect(store.finished, isEmpty);
    });

    test('a server that is down keeps the purchase unfinished', () async {
      final repo = _Refusing(
        ApiFailure('down', status: 503, code: 'unavailable'),
      );
      final (_, _, checkout) = await _approved(repo);
      expect(await pay(repo, checkout), IapEnd.pending);
      expect(repo.calls, greaterThan(1));
      expect(store.finished, isEmpty);
    });

    test(
      'a refusal the server will not change fails and is not finished',
      () async {
        final repo = _Refusing(
          ApiFailure('other account', status: 409, code: 'iap_wrong_account'),
        );
        final (_, _, checkout) = await _approved(repo);
        expect(await pay(repo, checkout), IapEnd.failed);
        expect(repo.calls, 1);
        expect(store.finished, isEmpty);
      },
    );

    test(
      'a purchase Apple refunded is finished so it stops returning',
      () async {
        final repo = _Refusing(
          ApiFailure('refunded', status: 409, code: 'iap_transaction_revoked'),
        );
        final (_, _, checkout) = await _approved(repo);
        expect(await pay(repo, checkout), IapEnd.failed);
        expect(store.finished.length, 1);
      },
    );

    test(
      'an unfinished purchase from an earlier run is delivered at launch',
      () async {
        final ads = AdsRepositoryFake(apple: true);
        final (_, c, checkout) = await _approved(ads);
        final store = IapStoreFake();
        final delivery = IapDelivery(store: store, repo: ads)..start();
        addTearDown(delivery.dispose);
        final outcome = delivery.outcomes.first;
        store.emit(
          IapPurchase(
            productId: checkout.productId!,
            status: IapStatus.purchased,
            signedTransaction:
                'signed.${checkout.productId}.${checkout.appAccountToken}.9',
            transactionId: '20000009',
          ),
        );
        final o = await outcome;
        expect(o.end, IapEnd.settled);
        expect(o.reference, checkout.reference);
        expect(store.finished.length, 1);
        expect((await ads.campaign(c.id)).status, CampaignStatus.active);
      },
    );

    test('a restored purchase is delivered once, not twice', () async {
      final ads = AdsRepositoryFake(apple: true);
      final (_, _, checkout) = await _approved(ads);
      final store = IapStoreFake();
      final delivery = IapDelivery(store: store, repo: ads)..start();
      addTearDown(delivery.dispose);
      final p = IapPurchase(
        productId: checkout.productId!,
        status: IapStatus.restored,
        signedTransaction:
            'signed.${checkout.productId}.${checkout.appAccountToken}.7',
        transactionId: '20000007',
      );
      store
        ..emit(p)
        ..emit(p);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(store.finished.length, 1);
    });
  });

  group('Boost Sheet on iOS', () {
    testWidgets(
      'offers store tiers at store prices, no VAT, pays with the App Store',
      (tester) async {
        final store = IapStoreFake();
        final ads = await open(
          tester,
          '/',
          ads: AdsRepositoryFake(apple: true),
          iapStore: store,
          overrides: [
            iapActiveProvider.overrideWithValue(true),
          ],
        );
        final before = (await ads.campaigns()).length;
        unawaited(
          showBoostSheet(
            tester.element(find.byType(Scaffold).first),
            postId: 'post-iyabo-agbada-royal',
          ),
        );
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Boost Post'), findsOneWidget);
        // The store's own prices, never ours.
        for (final price in store.prices.values) {
          expect(find.text(price), findsWidgets);
        }
        expect(find.textContaining('VAT'), findsNothing);
        expect(find.textContaining('Min'), findsNothing);
        await tester.tap(find.text(r'$24.99').first);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.textContaining(r'Boost for $24.99'));
        await tester.pumpAndSettle();
        expect(find.text('Campaign Payment'), findsOneWidget);
        expect((await ads.campaigns()).length, before + 1);
        expect(find.textContaining('VAT'), findsNothing);
        // The payment screen asks for the same store price.
        await tester.tap(find.textContaining(r'Pay $24.99'));
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(
          store.bought.single.productId,
          'io.cuesoft.apparule.promo.tier2',
        );
        expect(store.finished.length, 1);
      },
    );

    testWidgets('says the App Store is unavailable when it has no prices', (
      tester,
    ) async {
      final store = IapStoreFake(isAvailable: false);
      await open(
        tester,
        '/',
        ads: AdsRepositoryFake(apple: true),
        iapStore: store,
        overrides: [
          iapActiveProvider.overrideWithValue(true),
        ],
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
          'The App Store isn’t available right now. Try again in a moment.',
        ),
        findsWidgets,
      );
    });
  });
}
