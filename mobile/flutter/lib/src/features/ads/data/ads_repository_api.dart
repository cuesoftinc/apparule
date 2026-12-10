import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/ads/data/ads_json.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:dio/dio.dart';

/// The real ads calls over `/api/v1/ads` (api.md §2.10): the rate card, the
/// estimate, campaigns and their review, the hosted checkout, pause and end,
/// the report and receipts, and the serve calls (why, hide, report, events).
/// A store build names its [store] on the checkout, so the server refuses
/// one the store may not sell (`503 capability_unavailable`).
class AdsRepositoryApi implements AdsRepository {
  AdsRepositoryApi({required this._dio, MediaUploader? uploader, this.store})
    : _uploader = uploader ?? MediaUploader(_dio);

  static const String _ads = '/api/v1/ads';

  final Dio _dio;
  final MediaUploader _uploader;

  /// The app store this build was published through; null on a dev build.
  final String? store;

  @override
  Future<String> uploadCreative(
    String source, {
    void Function(double fraction)? onProgress,
    void Function()? onSafetyCheckStarting,
  }) => mapApiErrors(
    () => _uploader.upload(
      UploadSource(source),
      kind: 'ad_creative',
      onProgress: onProgress,
      onSafetyCheckStarting: onSafetyCheckStarting,
    ),
  );

  Future<Map<String, dynamic>> _post(
    String path, [
    Map<String, Object?> body = const <String, Object?>{},
    Map<String, String> headers = const <String, String>{},
  ]) async {
    final response = await _dio.post<Map<String, dynamic>>(
      path,
      data: body,
      options: Options(headers: headers),
    );
    return response.data ?? const <String, dynamic>{};
  }

  @override
  Future<List<Campaign>> campaigns({CampaignStatus? status}) =>
      mapApiErrors(() async {
        final rows = await fetchAll(
          _dio,
          '$_ads/campaigns',
          query: <String, Object?>{'status': ?status?.wireName},
        );
        return <Campaign>[for (final row in rows) campaignFromJson(row)];
      });

  @override
  Future<PagedPage<Campaign>> campaignsPage({
    CampaignStatus? status,
    String? cursor,
  }) => mapApiErrors(() async {
    final page = await fetchPage(
      _dio,
      '$_ads/campaigns',
      query: <String, Object?>{'status': ?status?.wireName},
      cursor: cursor,
      limit: 20,
    );
    return PagedPage<Campaign>(<Campaign>[
      for (final row in page.items) campaignFromJson(row),
    ], page.nextCursor);
  });

  @override
  Future<Campaign> campaign(String id) => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '$_ads/campaigns/$id',
    );
    return campaignFromJson(response.data!);
  });

  @override
  Future<RateCard> rateCard({String? currency, String? region}) => mapApiErrors(
    () async {
      final response = await _dio.get<Map<String, dynamic>>(
        '$_ads/rate-card',
        queryParameters: <String, Object?>{
          'currency': ?currency,
          if (currency == null) 'region': ?region,
        },
        // The App Store sells promotion in USD only; the server answers in it.
        options: store == 'app_store'
            ? Options(headers: <String, String>{storeHeader: store!})
            : null,
      );
      final json = response.data!;
      final placements = listOf(json['placements']);
      int cpm(String placement) =>
          (placements
                      .where((p) => p['placement'] == placement)
                      .firstOrNull?['cpm_minor']
                  as num?)
              ?.toInt() ??
          0;
      return RateCard(
        currency: json['currency'] as String? ?? '',
        currencies: <AdCurrency>[
          for (final c in listOf(json['supported_currencies']))
            AdCurrency(
              code: c['currency'] as String,
              provider: c['provider'] as String? ?? '',
              available: c['available'] as bool? ?? false,
            ),
        ],
        minimumMinor: (json['min_budget_minor'] as num?)?.toInt() ?? 0,
        feedCpmMinor: cpm('feed'),
        storyCpmMinor: cpm('story'),
      );
    },
  );

  @override
  Future<AudienceSize> audienceSize(AudienceDraft audience) =>
      mapApiErrors(() async {
        final json = await _post('$_ads/audience-size', <String, Object?>{
          'audience': audience.toJson(),
        });
        return AudienceSize(
          about: (json['about'] as num?)?.toInt(),
          under: (json['under'] as num?)?.toInt(),
        );
      });

  @override
  Future<Estimate> estimate({
    required int budgetMinor,
    required String currency,
    required int days,
    List<AdPlacement> placements = const <AdPlacement>[
      AdPlacement.feed,
      AdPlacement.story,
    ],
    AudienceDraft audience = const AudienceDraft(),
    DateTime? startsAt,
  }) => mapApiErrors(() async {
    final start = (startsAt ?? DateTime.now().add(const Duration(hours: 2)))
        .toUtc();
    try {
      final json = await _post('$_ads/estimate', <String, Object?>{
        'placements': <String>[for (final p in placements) p.name],
        'audience': audience.toJson(),
        'budget_minor': budgetMinor,
        'currency': currency,
        'starts_at': start.toIso8601String(),
        'ends_at': start.add(Duration(days: days)).toIso8601String(),
      });
      final impressions = mapOf(json['impressions']);
      final reach = mapOf(json['reach']);
      final cpm = mapOf(json['cpm_minor']);
      return Estimate(
        reachLow: (reach['low'] as num?)?.toInt() ?? 0,
        reachHigh: (reach['high'] as num?)?.toInt() ?? 0,
        belowMinimum: false,
        minimumMinor: 0,
        impressionsLow: (impressions['low'] as num?)?.toInt() ?? 0,
        impressionsHigh: (impressions['high'] as num?)?.toInt() ?? 0,
        audienceUnder: (reach['under'] as num?)?.toInt(),
        cpmMinor: ((cpm['feed'] ?? cpm['story']) as num?)?.toInt() ?? 0,
        vat: vatFromJson(json['vat']),
      );
    } on Object catch (error) {
      if (error is! ApiFailure || error.code != 'budget_too_low') rethrow;
      final card = await rateCard(currency: currency);
      return Estimate(
        reachLow: 0,
        reachHigh: 0,
        belowMinimum: true,
        minimumMinor: card.minimumMinor,
      );
    }
  });

  @override
  Future<Campaign> create(AdDraft draft) => mapApiErrors(() async {
    final key = 'app-${DateTime.now().microsecondsSinceEpoch}';
    final created = await _post(
      '$_ads/campaigns',
      draft.toJson(),
      <String, String>{'Idempotency-Key': key},
    );
    return submit(created['id'] as String);
  });

  @override
  Future<Campaign> update(String id, AdDraft draft) => mapApiErrors(() async {
    final body = draft.toJson()..remove('currency');
    final response = await _dio.patch<Map<String, dynamic>>(
      '$_ads/campaigns/$id',
      data: body,
    );
    return campaignFromJson(response.data!);
  });

  @override
  Future<Campaign> appeal(String id) => _act(id, 'appeal');

  @override
  Future<Campaign> submit(String id) => mapApiErrors(() async {
    final json = await _post('$_ads/campaigns/$id/submit');
    final campaign = json['campaign'];
    return campaignFromJson(campaign is Map<String, dynamic> ? campaign : json);
  });

  AdCheckout _checkout(Map<String, dynamic> json) {
    final campaign = campaignFromJson(mapOf(json['campaign']));
    final checkout = mapOf(json['checkout']);
    return AdCheckout(
      campaign: campaign,
      provider: checkout['provider'] as String,
      reference: checkout['reference'] as String,
      cost: costFromJson(checkout, campaign.budgetMinor),
      url: checkout['url'] as String?,
      productId: checkout['product_id'] as String?,
      appAccountToken: checkout['app_account_token'] as String?,
    );
  }

  @override
  Future<AdCheckout> pay(String id) => mapApiErrors(() async {
    final key = 'pay-$id-${DateTime.now().millisecondsSinceEpoch ~/ 60000}';
    return _checkout(
      await _post(
        '$_ads/campaigns/$id/pay',
        const <String, Object?>{},
        <String, String>{'Idempotency-Key': key, storeHeader: ?store},
      ),
    );
  });

  @override
  Future<AdCredit> credit() => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>('$_ads/credit');
    return creditFromJson(response.data!);
  });

  @override
  Future<IapCatalog> iapProducts() => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>('$_ads/iap/products');
    final json = response.data!;
    return IapCatalog(
      currency: json['currency'] as String? ?? 'USD',
      available: json['available'] as bool? ?? false,
      tiers: <IapTier>[
        for (final p in listOf(json['products']))
          IapTier(
            tier: (p['tier'] as num).toInt(),
            productId: p['product_id'] as String,
            budgetMinor: (p['budget_minor'] as num).toInt(),
          ),
      ],
    );
  });

  @override
  Future<IapTransactionState> verifyAppleTransaction(
    String signedTransaction,
  ) => mapApiErrors(() async {
    final json = await _post('$_ads/iap/transactions', <String, Object?>{
      'signed_transaction': signedTransaction,
    });
    return IapTransactionState(
      settled: json['status'] == 'settled',
      campaignId: json['campaign_id'] as String? ?? '',
      reference: json['reference'] as String? ?? '',
    );
  });

  @override
  Future<AdPaymentState> verifyPayment(String id, String reference) =>
      mapApiErrors(() async {
        // The engine hands a paid checkout to commerce and the money is
        // settled when commerce answers; the campaign turns paid then. A
        // payment that already settled is not pending, so that answer is fine.
        try {
          await mapApiErrors(
            () => _post('$_ads/campaigns/$id/verify-payment', <String, Object?>{
              'reference': reference,
            }),
          );
        } on Object catch (error) {
          final settled =
              error is ApiFailure && error.code == 'payment_not_pending';
          final tooSoon = isRateLimited(error);
          if (!settled && !tooSoon) rethrow;
        }
        return (await campaign(id)).paid
            ? AdPaymentState.settled
            : AdPaymentState.pending;
      });

  Future<Campaign> _act(String id, String action) => mapApiErrors(
    () async => campaignFromJson(await _post('$_ads/campaigns/$id/$action')),
  );

  @override
  Future<Campaign> pause(String id) => _act(id, 'pause');

  @override
  Future<Campaign> resume(String id) => _act(id, 'resume');

  @override
  Future<Campaign> end(String id) => _act(id, 'end');

  @override
  Future<Campaign> cancel(String id) => _act(id, 'cancel');

  @override
  Future<AdCheckout> addBudget(String id, int extraMinor) =>
      mapApiErrors(() async {
        final current = await campaign(id);
        await _dio.patch<Map<String, dynamic>>(
          '$_ads/campaigns/$id',
          data: <String, Object?>{
            'budget_minor': current.budgetMinor + extraMinor,
          },
        );
        return pay(id);
      });

  @override
  Future<CampaignReport> report(String id) => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '$_ads/campaigns/$id/report',
      queryParameters: const <String, Object?>{'breakdown': 'day'},
    );
    final json = response.data!;
    final totals = mapOf(json['totals']);
    return CampaignReport(
      reach: (totals['reach'] as num? ?? 0).toInt(),
      impressions: (totals['impressions'] as num? ?? 0).toInt(),
      clicks: (totals['clicks'] as num? ?? 0).toInt(),
      saves: (totals['saves'] as num? ?? 0).toInt(),
      days: <ReportDay>[
        for (final row in listOf(json['rows']))
          if (row['day'] != null)
            ReportDay(
              day: DateTime.parse(row['day'] as String),
              impressions: (row['impressions'] as num? ?? 0).toInt(),
              reach: (row['reach'] as num? ?? 0).toInt(),
              clicks: (row['clicks'] as num? ?? 0).toInt(),
            ),
      ],
    );
  });

  @override
  Future<PagedPage<Receipt>> receiptsPage({String? cursor}) =>
      mapApiErrors(() async {
        final page = await fetchPage(
          _dio,
          '$_ads/receipts',
          cursor: cursor,
          limit: 20,
        );
        return PagedPage<Receipt>(<Receipt>[
          for (final row in page.items) receiptFromJson(row),
        ], page.nextCursor);
      });

  @override
  Future<Receipt> receipt(String id) => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>('$_ads/receipts/$id');
    return receiptFromJson(response.data!);
  });

  @override
  Future<Campaign?> servedFor(AdPlacement placement) async => null;

  @override
  Future<List<String>> why(String serveId) => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '$_ads/serves/$serveId/why',
    );
    return <String>[
      for (final r in (response.data!['reasons'] as List<dynamic>? ?? []))
        r as String,
    ];
  });

  @override
  Future<void> hide(String serveId, {String? reason}) => mapApiErrors(
    () async => _post('$_ads/serves/$serveId/hide', <String, Object?>{
      'reason': ?reason,
    }),
  );

  @override
  Future<void> reportAd(String serveId, {required String reason}) =>
      mapApiErrors(
        () async => _post('/api/v1/reports', <String, Object?>{
          'subject_kind': 'ad',
          'subject_id': serveId,
          'reason': reason,
        }),
      );

  AdControls _controlsOf(Map<String, dynamic> json) => AdControls(
    useFollows: json['use_follows'] as bool? ?? true,
    useLocation: json['use_location'] as bool? ?? true,
  );

  @override
  Future<AdControls> controls() => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>('$_ads/preferences');
    return _controlsOf(response.data!);
  });

  @override
  Future<AdControls> setControls({bool? useFollows, bool? useLocation}) =>
      mapApiErrors(() async {
        final response = await _dio.put<Map<String, dynamic>>(
          '$_ads/preferences',
          data: <String, Object?>{
            'use_follows': ?useFollows,
            'use_location': ?useLocation,
          },
        );
        return _controlsOf(response.data!);
      });

  @override
  Future<void> event(String serveId, {required bool click}) => mapApiErrors(
    () async => _post('$_ads/events', <String, Object?>{
      'events': <Map<String, Object?>>[
        <String, Object?>{
          'serve_id': serveId,
          'kind': click ? 'click' : 'impression',
          'at': DateTime.now().toUtc().toIso8601String(),
        },
      ],
    }),
  );
}
