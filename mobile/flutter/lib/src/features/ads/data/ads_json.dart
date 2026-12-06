import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/ui/audience_selector.dart' show AdAudience;
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';

/// The VAT block of an ad payload (C67): `{rate_bps, amount_minor, reason}`.
AdVat vatFromJson(Object? value) {
  final json = mapOf(value);
  return AdVat(
    rateBps: (json['rate_bps'] as num?)?.toInt() ?? 0,
    amountMinor: (json['amount_minor'] as num?)?.toInt() ?? 0,
    reason: json['reason'] as String? ?? '',
  );
}

/// One `AdCampaign` payload as the domain campaign. The report numbers
/// (reached, clicks, daily reach) come from the report call and start empty.
Campaign campaignFromJson(Map<String, dynamic> json) {
  final creative = mapOf(json['creative']);
  final review = creative['review_state'] as String?;
  final reason = creative['rejection_reason'] as String?;
  final status = CampaignStatus.fromWireName(json['status'] as String);
  return Campaign(
    id: json['id'] as String,
    owner: '',
    name: json['name'] as String,
    status: status,
    creative: Creative(
      mediaAsset: creative['media_url'] as String? ?? '',
      cta: adCtaLabel(creative['cta'] as String?),
      headline: creative['headline'] as String?,
    ),
    budgetMinor: (json['budget_minor'] as num).toInt(),
    spentMinor: (json['spent_minor'] as num? ?? 0).toInt(),
    currency: json['currency'] as String,
    reached: 0,
    clicks: 0,
    saves: 0,
    dailyReach: const <int>[],
    paidAt: json['paid'] == true
        ? timeOf(json['starts_at'])
        : timeOf(json['created_at']),
    rejectionReasons: <String>[
      if (status == CampaignStatus.rejected && reason != null)
        _reasonText(reason),
      if (review == 'rejected' && reason == null) 'The ad did not pass review',
    ],
    placements: <AdPlacement>[
      for (final p in (json['placements'] as List<dynamic>? ?? <dynamic>[]))
        if (p == 'feed') AdPlacement.feed else AdPlacement.story,
    ],
    mediaUrl: creative['media_url'] as String?,
    postId: creative['post_id'] as String?,
    startsAt: json['starts_at'] == null ? null : timeOf(json['starts_at']),
    endsAt: json['ends_at'] == null ? null : timeOf(json['ends_at']),
    pausedReason: json['paused_reason'] as String?,
    paid: json['paid'] as bool? ?? false,
    vat: vatFromJson(json['vat']),
    audience: audienceFromJson(json['audience']),
    ctaKey: creative['cta'] as String?,
    mediaId: creative['media_id'] as String?,
  );
}

/// An `AdAudience` rule as the draft the create form edits.
AudienceDraft audienceFromJson(Object? value) {
  final json = mapOf(value);
  final regions = listOf(json['regions']);
  return AudienceDraft(
    kind: switch (json['kind']) {
      'followers' => AdAudience.followers,
      'interests' => AdAudience.interests,
      _ => AdAudience.everyone,
    },
    styleTags: <String>[
      for (final tag in (json['style_tags'] as List<dynamic>? ?? <dynamic>[]))
        tag as String,
    ],
    country: regions.isEmpty
        ? 'NG'
        : (regions.first['country'] as String? ?? 'NG'),
  );
}

String _reasonText(String code) => switch (code) {
  'not_fashion' => 'The ad is not about fashion',
  'unsafe' => 'The ad is not safe to show',
  'misleading' => 'The ad makes a claim it cannot keep',
  'prohibited_product' => 'The ad is for a product we do not allow',
  'text_policy' => 'The words in the ad break our text policy',
  'low_quality' => 'The picture is too low quality',
  _ => code,
};

Receipt receiptFromJson(Map<String, dynamic> json) => Receipt(
  id: json['id'] as String,
  number: json['number'] as String?,
  campaignId: json['campaign_id'] as String,
  title: json['campaign_name'] as String? ?? 'Ad Campaign',
  amountMinor: (json['amount_minor'] as num).toInt(),
  currency: json['currency'] as String,
  paidAt: timeOf(json['issued_at']),
  vat: vatFromJson(json['vat']),
  provider: json['provider'] as String?,
  pdfUrl: json['pdf_url'] as String?,
);

AdCost costFromJson(Map<String, dynamic> checkout, int budgetFallback) {
  final vat = vatFromJson(checkout['vat']);
  final total = (checkout['amount_minor'] as num).toInt();
  return AdCost(
    budgetMinor: (checkout['budget_minor'] as num?)?.toInt() ?? budgetFallback,
    vat: vat,
    totalMinor: total,
    currency: checkout['currency'] as String,
  );
}

/// The `sponsored` block the engine puts on a feed card or a story tray row.
ServedAd servedAdFromJson(Map<String, dynamic> sponsored) {
  final advertiser = AccountRef.fromJson(mapOf(sponsored['advertiser']));
  return ServedAd(
    serveId: sponsored['serve_id']! as String,
    advertiser: advertiser.displayName,
    advertiserUsername: advertiser.username,
    advertiserAvatar: advertiser.avatarUrl,
    kind: sponsored['kind'] as String? ?? 'promoted_post',
    postId: sponsored['post_id'] as String?,
    mediaUrl: sponsored['media_url'] as String?,
    headline: sponsored['headline'] as String?,
    cta: sponsored['cta'] as String?,
  );
}
