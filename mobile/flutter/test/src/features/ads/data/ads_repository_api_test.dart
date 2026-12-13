import 'dart:convert';

import 'package:apparule/src/core/data/api_viewer.dart';
import 'package:apparule/src/core/ui/audience_selector.dart' show AdAudience;
import 'package:apparule/src/features/ads/data/ads_repository_api.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/data/feed_repository_api.dart'
    show feedItemFromJson;
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/stories/data/story_repository_api.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/recording_dio.dart';

const Map<String, Object?> vat = {
  'rate_bps': 750,
  'amount_minor': 240000,
  'reason': 'VAT at 7.5% for advertisers in Nigeria',
};

Map<String, Object?> campaignJson({
  String status = 'approved',
  bool paid = false,
}) => {
  'id': 'cmp-1',
  'name': 'Adire shirt',
  'status': status,
  'placements': ['feed'],
  'audience': {'kind': 'everyone'},
  'creative': {
    'kind': 'promoted_post',
    'post_id': 'post-1',
    'media_url': 'https://cdn.example.com/adire.jpg',
    'cta': 'view_look',
    'review_state': 'approved',
  },
  'currency': 'NGN',
  'budget_minor': 3200000,
  'spent_minor': 640000,
  'starts_at': '2026-12-10T08:00:00Z',
  'ends_at': '2026-12-17T08:00:00Z',
  'paid': paid,
  'created_at': '2026-12-06T08:00:00Z',
  'vat': vat,
  'total_minor': 3440000,
};

Map<String, Object?> account(String username) => {
  'id': 'id-$username',
  'username': username,
  'display_name': username.toUpperCase(),
  'avatar_url': 'https://cdn.example.com/$username.jpg',
  'is_designer': true,
};

Map<String, Object?> error(String code) => {
  'error': {'code': code, 'message': code, 'details': <String, Object?>{}},
};

void main() {
  test("a rate card with no currency asks in the viewer's region, never "
      'an assumed one; a named currency sends no region', () async {
    final rec = RecordingDio(
      (o, body) => jsonReply(200, {
        'currency': o.queryParameters['currency'] ?? 'GHS',
        'placements': [
          {'placement': 'feed', 'cpm_minor': 1800, 'min_budget_minor': 9000},
        ],
        'min_budget_minor': 9000,
        'supported_currencies': <Object?>[],
      }),
    );
    final repo = AdsRepositoryApi(dio: rec.dio);
    final card = await repo.rateCard(region: 'GH');
    expect(card.currency, 'GHS');
    expect(rec.requests.last.options.queryParameters, {'region': 'GH'});
    await repo.rateCard(currency: 'GBP', region: 'GH');
    expect(rec.requests.last.options.queryParameters, {'currency': 'GBP'});
    await repo.rateCard();
    expect(rec.requests.last.options.queryParameters, isEmpty);
  });

  test("a rate card with no currency of the advertiser's own reads as no "
      'currency and no prices, with the currencies to choose', () async {
    final rec = RecordingDio(
      (o, body) => jsonReply(200, {
        'currency': '',
        'placements': <Object?>[],
        'min_budget_minor': 0,
        'supported_currencies': [
          {'currency': 'NGN', 'provider': 'paystack', 'available': true},
          {'currency': 'USD', 'provider': 'stripe', 'available': true},
        ],
      }),
    );
    final card = await AdsRepositoryApi(dio: rec.dio).rateCard(region: 'CH');
    expect(card.currency, isEmpty);
    expect(card.minimumMinor, 0);
    expect(card.feedCpmMinor, 0);
    expect(card.currencies.map((c) => c.code), ['NGN', 'USD']);
  });

  test('a campaign reads with its dates, status, VAT and picture', () async {
    final rec = RecordingDio((o, body) {
      if (o.path == '/api/v1/ads/campaigns') {
        return jsonReply(200, {
          'items': [campaignJson(), campaignJson(status: 'rejected')],
          'next_cursor': null,
        });
      }
      return jsonReply(404, error('not_found'));
    });
    final list = await AdsRepositoryApi(dio: rec.dio).campaigns();
    expect(list, hasLength(2));
    final c = list.first;
    expect(c.status, CampaignStatus.approved);
    expect(c.paid, isFalse);
    expect(c.budgetMinor, 3200000);
    expect(c.remainingMinor, 2560000);
    expect(c.vat.amountMinor, 240000);
    expect(c.vat.percent, '7.5');
    expect(c.mediaUrl, 'https://cdn.example.com/adire.jpg');
    expect(c.postId, 'post-1');
    expect(c.placements, <AdPlacement>[AdPlacement.feed]);
    expect(c.startsAt?.toUtc(), DateTime.utc(2026, 12, 10, 8));
    expect(list.last.status, CampaignStatus.rejected);
  });

  test('an estimate carries the VAT and the audience floor', () async {
    final rec = RecordingDio((o, body) {
      expect(o.path, '/api/v1/ads/estimate');
      final sent = jsonDecode(body) as Map<String, dynamic>;
      expect(sent['placements'], ['feed']);
      expect(sent['budget_minor'], 3200000);
      return jsonReply(200, {
        'impressions': {'low': 9000, 'high': 15000},
        'reach': {'under': 1000},
        'cpm_minor': {'feed': 250000},
        'vat': vat,
        'total_minor': 3440000,
      });
    });
    final e = await AdsRepositoryApi(dio: rec.dio).estimate(
      budgetMinor: 3200000,
      currency: 'NGN',
      days: 7,
      placements: const <AdPlacement>[AdPlacement.feed],
    );
    expect(e.audienceUnder, 1000);
    expect(e.impressionsHigh, 15000);
    expect(e.vat.amountMinor, 240000);
    expect(e.cpmMinor, 250000);
  });

  test(
    'an edit patches the campaign without its currency; an appeal posts',
    () async {
      final rec = RecordingDio((o, body) {
        if (o.method == 'PATCH') {
          expect(o.path, '/api/v1/ads/campaigns/cmp-1');
          final sent = jsonDecode(body) as Map<String, dynamic>;
          expect(sent.containsKey('currency'), isFalse);
          expect(sent['budget_minor'], 3200000);
          expect((sent['creative'] as Map)['post_id'], 'post-1');
          return jsonReply(200, campaignJson(status: 'draft'));
        }
        expect(o.path, '/api/v1/ads/campaigns/cmp-1/appeal');
        return jsonReply(200, campaignJson(status: 'in_review'));
      });
      final repo = AdsRepositoryApi(dio: rec.dio);
      final edited = await repo.update(
        'cmp-1',
        AdDraft(
          name: 'Adire shirt',
          placements: const <AdPlacement>[AdPlacement.feed],
          audience: const AudienceDraft(),
          currency: 'NGN',
          budgetMinor: 3200000,
          startsAt: DateTime.utc(2026, 12, 10, 8),
          endsAt: DateTime.utc(2026, 12, 17, 8),
          postId: 'post-1',
        ),
      );
      expect(edited.status, CampaignStatus.draft);
      expect(edited.audience?.kind, AdAudience.everyone);
      expect((await repo.appeal('cmp-1')).status, CampaignStatus.inReview);
    },
  );

  test('the audience size is a rounded figure or under 1,000', () async {
    var under = false;
    final rec = RecordingDio((o, body) {
      expect(o.path, '/api/v1/ads/audience-size');
      final sent = jsonDecode(body) as Map<String, dynamic>;
      expect((sent['audience'] as Map)['kind'], 'followers');
      return jsonReply(200, under ? {'under': 1000} : {'about': 18400});
    });
    const audience = AudienceDraft(kind: AdAudience.followers);
    final repo = AdsRepositoryApi(dio: rec.dio);
    final about = await repo.audienceSize(audience);
    expect(about.about, 18400);
    expect(about.isUnder, isFalse);
    under = true;
    final small = await repo.audienceSize(audience);
    expect(small.under, 1000);
    expect(small.isUnder, isTrue);
  });

  test('a report carries the saves of the promoted post', () async {
    final rec = RecordingDio((o, body) {
      expect(o.path, '/api/v1/ads/campaigns/cmp-1/report');
      return jsonReply(200, {
        'campaign_id': 'cmp-1',
        'totals': {'impressions': 900, 'reach': 400, 'clicks': 12, 'saves': 7},
        'rows': <Object?>[],
      });
    });
    final report = await AdsRepositoryApi(dio: rec.dio).report('cmp-1');
    expect(report.saves, 7);
    expect(report.clicks, 12);
  });

  test('the checkout is the budget plus VAT through the hosted page', () async {
    final rec = RecordingDio((o, body) {
      if (o.path == '/api/v1/ads/campaigns/cmp-1/pay') {
        expect(o.headers['Idempotency-Key'], isNotNull);
        return jsonReply(200, {
          'campaign': campaignJson(),
          'checkout': {
            'provider': 'stripe',
            'reference': 'adc_1',
            'amount_minor': 3440000,
            'budget_minor': 3200000,
            'vat': vat,
            'currency': 'GBP',
            'url': 'https://checkout.stripe.test/cs_1',
          },
        });
      }
      return jsonReply(404, error('not_found'));
    });
    final checkout = await AdsRepositoryApi(dio: rec.dio).pay('cmp-1');
    expect(checkout.provider, 'stripe');
    expect(checkout.url, 'https://checkout.stripe.test/cs_1');
    expect(checkout.cost.totalMinor, 3440000);
    expect(checkout.cost.budgetMinor, 3200000);
    expect(checkout.cost.vat.amountMinor, 240000);
  });

  test(
    'a store build names its store on the checkout, and only there',
    () async {
      final rec = RecordingDio((o, body) {
        if (o.path == '/api/v1/ads/campaigns/cmp-1/pay') {
          return jsonReply(503, error('capability_unavailable'));
        }
        return jsonReply(200, campaignJson());
      });
      final store = AdsRepositoryApi(dio: rec.dio, store: 'app_store');
      await store.campaign('cmp-1');
      await expectLater(store.pay('cmp-1'), throwsA(anything));
      await expectLater(
        AdsRepositoryApi(dio: rec.dio).pay('cmp-1'),
        throwsA(anything),
      );
      expect(
        <Object?>[for (final r in rec.requests) r.options.headers[storeHeader]],
        <Object?>[null, 'app_store', null],
      );
    },
  );

  group('verifying a payment', () {
    ResponseBody reply(
      RequestOptions o,
      String body, {
      required String verify,
      required bool paid,
    }) {
      if (o.path.endsWith('/verify-payment')) {
        return verify == 'ok'
            ? jsonReply(200, {'status': 'verification_started'})
            : jsonReply(409, error(verify));
      }
      if (o.path == '/api/v1/ads/campaigns/cmp-1') {
        return jsonReply(200, campaignJson(paid: paid));
      }
      return jsonReply(404, error('not_found'));
    }

    test('is pending until commerce has settled the campaign', () async {
      final rec = RecordingDio(
        (o, b) => reply(o, b, verify: 'ok', paid: false),
      );
      expect(
        await AdsRepositoryApi(dio: rec.dio).verifyPayment('cmp-1', 'adc_1'),
        AdPaymentState.pending,
      );
    });

    test('settles once the campaign is paid', () async {
      final rec = RecordingDio((o, b) => reply(o, b, verify: 'ok', paid: true));
      expect(
        await AdsRepositoryApi(dio: rec.dio).verifyPayment('cmp-1', 'adc_1'),
        AdPaymentState.settled,
      );
    });

    test('a payment that already settled is not an error', () async {
      final rec = RecordingDio(
        (o, b) => reply(o, b, verify: 'payment_not_pending', paid: true),
      );
      expect(
        await AdsRepositoryApi(dio: rec.dio).verifyPayment('cmp-1', 'adc_1'),
        AdPaymentState.settled,
      );
    });
  });

  test(
    'the controls, hide, report and impressions go to their routes',
    () async {
      final rec = RecordingDio((o, body) {
        if (o.path == '/api/v1/ads/preferences') {
          return jsonReply(200, {'use_follows': false, 'use_location': true});
        }
        if (o.path == '/api/v1/ads/serves/s1/why') {
          return jsonReply(200, {
            'reasons': ['You follow this designer'],
          });
        }
        return jsonReply(204, <String, Object?>{});
      });
      final repo = AdsRepositoryApi(dio: rec.dio);
      expect((await repo.controls()).useFollows, isFalse);
      expect((await repo.setControls(useFollows: false)).useLocation, isTrue);
      expect(await repo.why('s1'), ['You follow this designer']);
      await repo.hide('s1', reason: 'not_interested');
      await repo.reportAd('s1', reason: 'scam');
      await repo.event('s1', click: true);
      final sent = <String, String>{
        for (final r in rec.requests)
          '${r.options.method} ${r.options.path}': r.body,
      };
      expect(sent['PUT /api/v1/ads/preferences'], '{"use_follows":false}');
      expect(jsonDecode(sent['POST /api/v1/reports']!), {
        'subject_kind': 'ad',
        'subject_id': 's1',
        'reason': 'scam',
      });
      final events = jsonDecode(sent['POST /api/v1/ads/events']!) as Map;
      final sentEvent = (events['events'] as List<dynamic>).single as Map;
      expect(sentEvent['kind'], 'click');
      expect(sentEvent['serve_id'], 's1');
    },
  );

  test('a sponsored feed card keeps its serve id, advertiser and button', () {
    final item = feedItemFromJson({
      'id': 'post-1',
      'kind': 'image',
      'caption': 'Agbada',
      'currency': 'GBP',
      'style_tags': <String>[],
      'media': [
        {'id': 'm1', 'url': 'https://cdn.example.com/a.jpg', 'alt_text': 'a'},
      ],
      'designer': {
        'id': 'd1',
        'username': 'kola',
        'display_name': 'Kola',
        'is_designer': true,
      },
      'like_count': 1,
      'comment_count': 0,
      'created_at': '2026-12-06T08:00:00Z',
      'sponsored': {
        'serve_id': 'serve-9',
        'label': 'Sponsored',
        'advertiser': account('kola'),
        'cta': 'view_profile',
        'kind': 'promoted_post',
        'post_id': 'post-1',
        'expires_at': '2026-12-06T09:00:00Z',
      },
    });
    final sponsored = item as FeedSponsoredItem;
    expect(sponsored.ad?.serveId, 'serve-9');
    expect(sponsored.ad?.advertiserUsername, 'kola');
    expect(sponsored.ad?.cta, 'view_profile');
    expect(sponsored.post?.id, 'post-1');
  });

  test('a sponsored story group is an ad entry in the tray', () async {
    final rec = RecordingDio((o, body) {
      if (o.path == '/api/v1/me') {
        return jsonReply(200, {'id': 'id-me', 'username': 'me'});
      }
      if (o.path == '/api/v1/stories/tray') {
        return jsonReply(200, {
          'items': [
            {
              'account': account('noor'),
              'unseen': true,
              'latest_at': '2026-12-05T06:00:00Z',
            },
            {
              'account': account('kola'),
              'unseen': true,
              'latest_at': '2026-12-05T06:00:00Z',
              'sponsored': {
                'serve_id': 'serve-4',
                'label': 'Sponsored',
                'advertiser': account('kola'),
                'cta': 'view_profile',
                'kind': 'story_ad',
                'media_url': 'https://cdn.example.com/s.jpg',
                'headline': 'The agbada made for you.',
                'expires_at': '2026-12-06T09:00:00Z',
              },
            },
          ],
          'next_cursor': null,
        });
      }
      return jsonReply(404, error('not_found'));
    });
    final tray = await StoryRepositoryApi(
      dio: rec.dio,
      viewer: ApiViewer(rec.dio),
    ).tray();
    final ad = tray.firstWhere((e) => e.ad != null);
    expect(ad.username, StoryTrayEntry.adKey('serve-4'));
    expect(ad.kind, StoryTrayKind.unseen);
    expect(ad.ad?.headline, 'The agbada made for you.');
    expect(ad.ad?.mediaUrl, 'https://cdn.example.com/s.jpg');
    expect(
      tray.where((e) => e.ad == null).map((e) => e.username),
      contains('noor'),
    );
  });
}
