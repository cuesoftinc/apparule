import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/campaign_row.dart';
import 'package:apparule/src/core/ui/currency_picker.dart';
import 'package:apparule/src/core/ui/stat.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/ads/data/iap_store.dart'
    show iapActiveProvider;
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/ads/presentation/ads_text.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The currency's name as the picker shows it, or its symbol when unnamed.
/// A name table only: the choices are the rate card's.
String adCurrencyName(AppLocalizations l10n, String code) => switch (code) {
  'NGN' => l10n.adsCurrencyNaira,
  'USD' => l10n.adsCurrencyDollar,
  'GBP' => l10n.adsCurrencyPound,
  'EUR' => l10n.adsCurrencyEuro,
  'GHS' => l10n.adsCurrencyCedi,
  'KES' => l10n.adsCurrencyShilling,
  'ZAR' => l10n.adsCurrencyRand,
  _ => currencySymbol(code),
};

/// The rate card's payable currencies as currency picker rows.
List<CurrencyChoice> adCurrencyChoices(AppLocalizations l10n, RateCard? card) =>
    <CurrencyChoice>[
      for (final c
          in card?.currencies.where((c) => c.available) ?? const <AdCurrency>[])
        CurrencyChoice(currency: c.code, name: adCurrencyName(l10n, c.code)),
    ];

/// The campaign's creative picture as an image provider, from the engine's
/// URL or the sample asset.
ImageProvider<Object>? campaignImage(Campaign c) => seedMediaImageOrNull(
  c.mediaUrl ?? (c.creative.mediaAsset.isEmpty ? null : c.creative.mediaAsset),
);

/// What tapping the campaign row on a screen does: its post, or [fallback].
VoidCallback? campaignRowTap(
  BuildContext context,
  Campaign c, {
  VoidCallback? fallback,
}) {
  final post = c.postId;
  if (post != null) {
    return () => unawaited(PostDetailRoute(id: post).push<void>(context));
  }
  return fallback;
}

/// A line of a list with an icon, the text and a hairline under it: the rows of
/// What Happens Next, If You End It and How to Fix It.
class AdListRow extends StatelessWidget {
  const AdListRow({required this.icon, required this.text, super.key});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s16,
        vertical: AppSpaceTokens.s8,
      ),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.lineHairline)),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: AppIconTokens.sm, color: colors.textPrimary),
          const SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: Text(
              text,
              style: type.body.copyWith(color: colors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

/// The campaign row on top of the detail screens: picture, name, status and
/// the spend line. Tapping goes to [onPressed] (the detail from the review
/// screens), or nothing on the detail itself.
class CampaignHeaderRow extends ConsumerWidget {
  const CampaignHeaderRow({
    required this.campaign,
    this.onPressed,
    this.spendLine,
    super.key,
  });

  final Campaign campaign;
  final VoidCallback? onPressed;
  final String? spendLine;

  @override
  Widget build(BuildContext context, WidgetRef ref) => CampaignRow(
    name: campaign.name,
    status: campaignRowStatus(campaign.status),
    statusLabel: campaignStatusLabel(context.l10n, campaign),
    spendLine:
        spendLine ??
        campaignSpendLine(
          context.l10n,
          campaign,
          buy: ref.capabilityAllows(Capability.buyPromotion),
        ),
    image: campaignImage(campaign),
    onPressed: onPressed,
  );
}

/// Says what the account's promotion credit does for a payment of
/// [budgetMinor] in [currency]: pays all or part of it, or, on iOS where a
/// tier cannot be split, waits for a campaign it covers. Nothing without
/// credit.
class AdCreditNote extends ConsumerWidget {
  const AdCreditNote({
    required this.currency,
    required this.budgetMinor,
    this.vatRateBps = 0,
    super.key,
  });

  final String currency;
  final int budgetMinor;
  final int vatRateBps;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final available = ref.watch(adsCreditProvider).value?.of(currency) ?? 0;
    if (available <= 0 || budgetMinor <= 0) return const SizedBox.shrink();
    final split = creditSplitFor(
      ref,
      currency: currency,
      budgetMinor: budgetMinor,
      vatRateBps: vatRateBps,
      apple: ref.watch(iapActiveProvider),
    );
    final l10n = context.l10n;
    final text = split.covers
        ? l10n.adsCreditPaysAll
        : split.used
        ? l10n.adsCreditPays(
            formatMoney(split.credit, currency: currency),
            formatMoney(split.cash + split.vatMinor, currency: currency),
          )
        : l10n.adsCreditHeld(formatMoney(available, currency: currency));
    return Padding(
      padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
      child: Text(
        text,
        style: context.appType.caption.copyWith(
          color: context.appColors.textSecondary,
        ),
      ),
    );
  }
}

/// A label and a value on one line, under a hairline: the Review and Pay
/// summary rows.
class AdSummaryRow extends StatelessWidget {
  const AdSummaryRow({
    required this.label,
    required this.value,
    this.emphasis = false,
    super.key,
  });

  final String label;
  final String value;
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.lineHairline)),
      ),
      child: Row(
        children: <Widget>[
          Text(
            label,
            style: (emphasis ? type.label : type.body).copyWith(
              color: emphasis ? colors.textPrimary : colors.textSecondary,
            ),
          ),
          const SizedBox(width: AppSpaceTokens.s16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: (emphasis ? type.label : type.body).copyWith(
                color: colors.textPrimary,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "VAT 7.5%" and the reason, for an estimate, a payment or a receipt (C67).
String vatLabel(AppLocalizations l10n, AdVat vat) =>
    vat.charged ? l10n.adsVatPercent(vat.percent) : l10n.adsVat;

/// The reason line under the VAT row, or null when there is none.
String? vatReasonLine(AdVat vat) => vat.reason.isEmpty ? null : vat.reason;

/// The "Estimate" block of Budget and Dates and Add Budget: Reach,
/// Impressions and the Total charged, the price line and, when VAT is added
/// on top (C67), its own line with the reason.
class EstimatePanel extends StatelessWidget {
  const EstimatePanel({
    required this.currency,
    required this.budgetMinor,
    required this.estimate,
    this.loading = false,
    this.price,
    this.credit,
    super.key,
  });

  final String currency;
  final int budgetMinor;
  final Estimate? estimate;
  final bool loading;

  /// How promotion credit shares the payment; its cash and the VAT on that
  /// cash are the total when it pays any of it.
  final CreditSplit? credit;

  /// Set when the App Store takes the payment (iOS): the price it shows is
  /// the total, and no VAT line appears because Apple collects the tax.
  final String? price;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final l10n = context.l10n;
    final e = estimate;
    final vat = price != null ? AdVat.none : (e?.vat ?? AdVat.none);
    String count(int n) => l10n.localeName != 'en'
        ? formatCount(n)
        : n >= 1000 && n % 1000 == 0
        ? '${n ~/ 1000}k'
        : n >= 1000
        ? '${(n / 1000).toStringAsFixed(1)}k'
        : '$n';
    final under = e?.audienceUnder;
    final reach = loading || e == null
        ? '–'
        : under != null
        ? l10n.adsReachUnder(count(under))
        : count(e.reachHigh);
    final impressions = loading || e == null ? '–' : count(e.impressionsHigh);
    final split = credit;
    final total = split != null && split.used
        ? formatMoneyOf(
            split.cash + (price != null ? 0 : split.vatMinor),
            currency,
          )
        : price ?? formatMoneyOf(budgetMinor + vat.amountMinor, currency);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          context.l10n.copy019,
          style: type.label.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        Row(
          children: <Widget>[
            Expanded(
              child: AppStat(label: context.l10n.copy020, value: reach),
            ),
            Expanded(
              child: AppStat(label: context.l10n.copy017, value: impressions),
            ),
            Expanded(
              child: AppStat(
                label: context.l10n.ticketTotal,
                value: loading ? '–' : total,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        if (e != null && !loading && e.cpmMinor > 0)
          Text(
            impressions == '–'
                ? l10n.adsCpmLine(formatMoneyOf(e.cpmMinor, currency))
                : l10n.adsCpmLineImpressions(
                    impressions,
                    formatMoneyOf(e.cpmMinor, currency),
                  ),
            style: type.caption.copyWith(color: colors.textSecondary),
          ),
        if (vat.charged && !loading) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s8),
          Text(
            l10n.adsVatLine(
              formatMoneyOf(budgetMinor, currency),
              formatMoneyOf(vat.amountMinor, currency),
              vatLabel(l10n, vat),
              total,
            ),
            style: type.caption.copyWith(color: colors.textSecondary),
          ),
          if (vatReasonLine(vat) != null)
            Text(
              vatReasonLine(vat)!,
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
        ],
      ],
    );
  }
}

/// Money text for an ad figure (C60), with the tabular figures the call
/// sites add on top.
String formatMoneyOf(int minor, String currency) =>
    formatMoney(minor, currency: currency);
