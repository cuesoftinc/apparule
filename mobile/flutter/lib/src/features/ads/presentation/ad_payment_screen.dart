import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/payment_box.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/data/iap_delivery.dart';
import 'package:apparule/src/features/ads/data/iap_store.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ad_checkout.dart';
import 'package:apparule/src/features/ads/presentation/ads_parts.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/ads/presentation/ads_text.dart';
import 'package:apparule/src/features/ads/presentation/iap_providers.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Campaign Payment: pays an approved campaign's budget plus VAT through the
/// provider's hosted checkout (C67). States: Checkout (the total and Pay),
/// Paying (the provider's page is open and the app is waiting), Paid (the
/// receipt line) and Error (Try Again).
class AdPaymentScreen extends ConsumerStatefulWidget {
  const AdPaymentScreen({required this.id, super.key});

  final String id;

  @override
  ConsumerState<AdPaymentScreen> createState() => _AdPaymentScreenState();
}

class _AdPaymentScreenState extends ConsumerState<AdPaymentScreen> {
  CheckoutState _state = CheckoutState.checkout;
  String? _message;

  Future<void> _pay(Campaign c) async {
    setState(() {
      _state = CheckoutState.paying;
      _message = null;
    });
    try {
      final repo = ref.read(adsRepositoryProvider);
      final checkout = await repo.pay(c.id);
      final result = await payAdCheckout(ref, checkout);
      if (!mounted) return;
      switch (result) {
        case AdPay.paid:
          _paid(c.id);
        case AdPay.cancelled:
          setState(() => _state = CheckoutState.checkout);
        case AdPay.waiting:
          setState(() {
            _state = CheckoutState.paying;
            _message = context.l10n.adsApplePending;
          });
          unawaited(_whenSettled(c.id, checkout.reference));
        case AdPay.notReceived:
          setState(() {
            _state = CheckoutState.error;
            _message = context.l10n.adsPaymentNotReceived;
          });
      }
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _state = CheckoutState.error;
        _message = paymentErrorText(context.l10n, error);
      });
    }
  }

  void _paid(String id) {
    ref
      ..invalidate(adsCampaignProvider(id))
      ..invalidate(adsCampaignsProvider)
      ..invalidate(adsReceiptsProvider);
    setState(() {
      _state = CheckoutState.paid;
      _message = context.l10n.adsReceiptSent;
    });
  }

  /// A purchase waiting on the App Store or the server finishes by itself;
  /// the screen turns paid when it does.
  Future<void> _whenSettled(String id, String reference) async {
    await ref
        .read(iapDeliveryProvider)
        .outcomes
        .firstWhere((o) => o.end == IapEnd.settled && o.reference == reference);
    if (mounted) _paid(id);
  }

  @override
  Widget build(BuildContext context) {
    final iap = ref.watch(iapActiveProvider);
    final campaign = ref.watch(adsCampaignProvider(widget.id)).value;
    // Promotion credit pays first, wherever it was earned (R112).
    final split = campaign == null
        ? null
        : creditSplitFor(
            ref,
            currency: campaign.currency,
            budgetMinor: campaign.budgetMinor,
            vatRateBps: campaign.vat.rateBps,
            apple: iap,
          );
    // A tier bought whole is the only App Store payment; credit that pays
    // any of it takes the payment off the store.
    final apple = iap && !(split?.used ?? false);
    final price = apple
        ? ref
              .watch(iapOffersProvider)
              .value
              ?.forBudget(
                ref.watch(adsCampaignProvider(widget.id)).value?.budgetMinor ??
                    0,
              )
              ?.price
        : null;
    final state = ref.watch(adsCampaignProvider(widget.id));
    final c = state.value;
    // The App Store takes the payment on iOS and collects any tax itself: no
    // VAT line, and the amount is the price the store shows.
    final vat = apple ? AdVat.none : (c?.vat ?? AdVat.none);
    final total = c == null
        ? 0
        : split != null && split.used
        ? split.cash + (iap ? 0 : split.vatMinor)
        : c.budgetMinor + vat.amountMinor;
    final amount =
        price ?? (c == null ? '' : formatMoney(total, currency: c.currency));
    return YouMediaScaffold(
      media: YouCoverImage(
        image: c == null ? null : campaignImage(c, width: ImageWidth.card),
      ),
      child: AppScreen(
        title: context.l10n.adsCampaignPayment,
        onBack: () => context.canPop()
            ? context.pop()
            : CampaignReviewRoute(id: widget.id).go(context),
        backLabel: context.l10n.screenBackLabel,
        actionPlacement: AppActionPlacement.endOfContent,
        actions: youActions(
          context,
          c != null && _state == CheckoutState.paid
              ? <Widget>[
                  Button(
                    label: context.l10n.copy039,
                    expand: true,
                    onPressed: () =>
                        CampaignReviewRoute(id: c.id).pushReplacement(context),
                  ),
                ]
              : const <Widget>[],
        ),
        body: Builder(
          builder: (context) => c == null
              ? (state.hasError
                    ? YouLoadFailed(
                        message: context.l10n.copy022,
                        retryLabel: context.l10n.screenRetry,
                        onRetry: () =>
                            ref.invalidate(adsCampaignProvider(widget.id)),
                      )
                    : const _Loading())
              : ListView(
                  padding: appScrollPadding(
                    context,
                    const EdgeInsets.only(bottom: AppSpaceTokens.s24),
                  ),
                  children: <Widget>[
                    CampaignHeaderRow(
                      campaign: c,
                      onPressed: campaignRowTap(
                        context,
                        c,
                        fallback: () =>
                            CampaignReviewRoute(id: c.id).push<void>(context),
                      ),
                      spendLine:
                          '${formatMoney(
                            c.budgetMinor,
                            currency: c.currency,
                          )} · '
                          '${campaignDates(context.l10n, c)}',
                    ),
                    // An iPad window: the summary beside the payment box, so
                    // the box and its button keep their designed width.
                    if (isYouWide(context))
                      YouColumns(
                        maxColumns: 2,
                        gap: 0,
                        children: <Widget>[
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: _summary(
                              context,
                              c,
                              apple,
                              amount,
                              split,
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: _payment(
                              context,
                              c,
                              amount,
                              apple,
                              split,
                            ),
                          ),
                        ],
                      )
                    else ...<Widget>[
                      ..._summary(context, c, apple, amount, split),
                      ..._payment(context, c, amount, apple, split),
                    ],
                    const AppScreenTail(),
                  ],
                ),
        ),
      ),
    );
  }

  List<Widget> _summary(
    BuildContext context,
    Campaign c,
    bool apple,
    String appleTotal,
    CreditSplit? split,
  ) {
    final colors = context.appColors;
    final type = context.appType;
    final used = split != null && split.used;
    final iap = ref.read(iapActiveProvider);
    final vat = used
        ? AdVat(
            rateBps: c.vat.rateBps,
            amountMinor: iap ? 0 : split.vatMinor,
            reason: c.vat.reason,
          )
        : c.vat;
    final amount = apple
        ? appleTotal
        : used
        ? formatMoney(split.cash + vat.amountMinor, currency: c.currency)
        : formatMoney(c.budgetMinor + vat.amountMinor, currency: c.currency);
    return <Widget>[
      const SizedBox(height: AppSpaceTokens.s8),
      AppFlatRow.valueLine(
        title: context.l10n.copy040,
        value: formatMoney(
          c.budgetMinor,
          currency: c.currency,
        ),
      ),
      if (used)
        AppFlatRow.valueLine(
          title: context.l10n.adsPromotionCredit,
          value: '−${formatMoney(split.credit, currency: c.currency)}',
        ),
      if (!apple && !(used && iap))
        AppFlatRow.valueLine(
          title: vatLabel(context.l10n, vat),
          value: formatMoney(vat.amountMinor, currency: c.currency),
        ),
      if (!apple && !(used && iap) && vatReasonLine(vat) != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s4,
            AppSpaceTokens.s16,
            0,
          ),
          child: Text(
            vatReasonLine(vat)!,
            style: type.caption.copyWith(color: colors.textSecondary),
          ),
        ),
      AppFlatRow.valueLine(
        title: context.l10n.ticketTotal,
        emphasis: true,
        value: amount,
      ),
    ];
  }

  List<Widget> _payment(
    BuildContext context,
    Campaign c,
    String amount,
    bool apple,
    CreditSplit? split,
  ) {
    final colors = context.appColors;
    final type = context.appType;
    final covers = split?.covers ?? false;
    return <Widget>[
      const SizedBox(height: AppSpaceTokens.s16),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
        // An iPad window: the box at its designed width, from the start.
        child: youDesignedWidth(
          context,
          CheckoutPaymentBox(
            state: _state,
            amount: amount,
            title: context.l10n.copy038,
            actionLabel: switch (_state) {
              CheckoutState.paid => context.l10n.copy039,
              CheckoutState.error => context.l10n.adsTryAgain,
              _ =>
                covers
                    ? context.l10n.adsPayWithCredit
                    : context.l10n.adsPayAmount(amount),
            },
            message: _message,
            currency: apple || covers ? null : c.currency,
            onAction: _state == CheckoutState.paying
                ? null
                : _state == CheckoutState.paid
                ? () => CampaignReviewRoute(id: c.id).pushReplacement(context)
                : () => _pay(c),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpaceTokens.s20,
          AppSpaceTokens.s8,
          AppSpaceTokens.s20,
          0,
        ),
        child: Text(
          covers
              ? context.l10n.adsCreditPaysAll
              : apple
              ? context.l10n.adsIapNote
              : context.l10n.adsCardDetailsNote,
          style: type.caption.copyWith(color: colors.textSecondary),
        ),
      ),
    ];
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: appScrollPadding(
      context,
      const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s12,
        AppSpaceTokens.s20,
        AppSpaceTokens.s24,
      ),
    ),
    children: const <Widget>[
      Skeleton.bone(height: 56),
      SizedBox(height: AppSpaceTokens.s16),
      Skeleton.bone(height: 44),
      SizedBox(height: AppSpaceTokens.s8),
      Skeleton.bone(height: 44),
      SizedBox(height: AppSpaceTokens.s24),
      Skeleton.bone(height: 120),
    ],
  );
}
