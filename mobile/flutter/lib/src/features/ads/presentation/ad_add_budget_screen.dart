import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/money_input.dart';
import 'package:apparule/src/core/ui/payment_box.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/data/iap_store.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ad_checkout.dart';
import 'package:apparule/src/features/ads/presentation/ads_parts.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/ads/presentation/ads_text.dart';
import 'package:apparule/src/features/ads/presentation/iap_providers.dart';
import 'package:apparule/src/features/ads/presentation/iap_tier_picker.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Add Budget: an extra budget for a running or spent campaign, its estimate
/// with VAT on top (C67), and the same hosted checkout as the first payment.
/// States: the estimate Loading, Below Minimum, Error (payment failed) and
/// Ready.
class AdAddBudgetScreen extends ConsumerStatefulWidget {
  const AdAddBudgetScreen({required this.id, super.key});

  final String id;

  @override
  ConsumerState<AdAddBudgetScreen> createState() => _AdAddBudgetScreenState();
}

class _AdAddBudgetScreenState extends ConsumerState<AdAddBudgetScreen> {
  final TextEditingController _amount = TextEditingController();
  Timer? _debounce;
  int? _minor;
  Estimate? _estimate;
  bool _estimating = false;
  CheckoutState _pay = CheckoutState.checkout;
  String? _message;

  @override
  void dispose() {
    _debounce?.cancel();
    _amount.dispose();
    super.dispose();
  }

  void _changed(Campaign c, int? minor) {
    _minor = minor;
    _debounce?.cancel();
    if (minor == null || minor <= 0) {
      setState(() {
        _estimate = null;
        _estimating = false;
      });
      return;
    }
    setState(() => _estimating = true);
    _debounce = Timer(const Duration(milliseconds: 350), () => _estimateNow(c));
  }

  Future<void> _estimateNow(Campaign c) async {
    final minor = _minor;
    if (minor == null) return;
    final start = c.startsAt;
    final end = c.endsAt;
    final days = start == null || end == null
        ? 7
        : end.difference(start).inDays.clamp(1, 30);
    try {
      final e = await ref
          .read(adsRepositoryProvider)
          .estimate(
            budgetMinor: minor,
            currency: c.currency,
            days: days,
            placements: c.placements,
          );
      if (!mounted || _minor != minor) return;
      setState(() {
        _estimate = e;
        _estimating = false;
      });
    } on Object {
      if (mounted) setState(() => _estimating = false);
    }
  }

  Future<void> _payNow(Campaign c) async {
    final minor = _minor;
    if (minor == null) return;
    setState(() {
      _pay = CheckoutState.paying;
      _message = null;
    });
    try {
      final repo = ref.read(adsRepositoryProvider);
      final checkout = await repo.addBudget(c.id, minor);
      final result = await payAdCheckout(ref, checkout);
      if (!mounted) return;
      switch (result) {
        case AdPay.paid:
          ref
            ..invalidate(adsCampaignProvider(c.id))
            ..invalidate(adsCampaignsProvider)
            ..invalidate(adsReceiptsProvider);
          AdsCampaignRoute(id: c.id).pushReplacement(context);
        case AdPay.cancelled:
          setState(() => _pay = CheckoutState.checkout);
        case AdPay.waiting:
          setState(() {
            _pay = CheckoutState.error;
            _message = context.l10n.adsApplePending;
          });
        case AdPay.notReceived:
          setState(() {
            _pay = CheckoutState.error;
            _message = context.l10n.adsPaymentNotReceived;
          });
      }
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _pay = CheckoutState.error;
        _message = paymentErrorText(context.l10n, error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(adsCampaignProvider(widget.id)).value;
    final card = c == null
        ? null
        : ref.watch(adsRateCardProvider(c.currency)).value;
    final apple = ref.watch(iapActiveProvider);
    final offers = apple
        ? (ref.watch(iapOffersProvider).value?.offers ?? const <IapOffer>[])
        : const <IapOffer>[];
    final minimum = apple ? 0 : (card?.minimumMinor ?? 0);
    final minor = _minor;
    final below = minor != null && minimum > 0 && minor < minimum;
    // The App Store collects any tax on iOS: no VAT, and its own price.
    final vat = apple ? AdVat.none : (_estimate?.vat ?? AdVat.none);
    final split = c == null || minor == null
        ? null
        : creditSplitFor(
            ref,
            currency: c.currency,
            budgetMinor: minor,
            vatRateBps: c.vat.rateBps,
            apple: apple,
          );
    final total = minor == null
        ? 0
        : split != null && split.used
        ? split.cash + (apple ? 0 : split.vatMinor)
        : minor + vat.amountMinor;
    final price = apple && minor != null && !(split?.used ?? false)
        ? offers.where((o) => o.budgetMinor == minor).firstOrNull?.price
        : null;
    final minimumText = c == null
        ? ''
        : formatMoney(minimum, currency: c.currency);
    final amountText = c == null || minor == null
        ? ''
        : price ?? formatMoney(total, currency: c.currency);
    return YouMediaScaffold(
      media: YouCoverImage(
        image: c == null ? null : campaignImage(c, width: ImageWidth.card),
      ),
      child: AppScreen(
        title: context.l10n.adsAddBudget,
        onBack: () => context.canPop()
            ? context.pop()
            : AdsCampaignRoute(id: widget.id).go(context),
        backLabel: context.l10n.screenBackLabel,
        body: Builder(
          builder: (context) => c == null
              ? (ref.watch(adsCampaignProvider(widget.id)).hasError
                    ? YouLoadFailed(
                        message: context.l10n.copy022,
                        retryLabel: context.l10n.screenRetry,
                        onRetry: () =>
                            ref.invalidate(adsCampaignProvider(widget.id)),
                      )
                    : ListView(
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
                          Skeleton.bone(height: 48),
                          SizedBox(height: AppSpaceTokens.s24),
                          Skeleton.bone(height: 80),
                        ],
                      ))
              : ListView(
                  padding: appScrollPadding(
                    context,
                    const EdgeInsets.only(bottom: AppSpaceTokens.s24),
                  ),
                  children: <Widget>[
                    CampaignHeaderRow(
                      campaign: c,
                      onPressed: () =>
                          AdsCampaignRoute(id: c.id).push<void>(context),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpaceTokens.s20,
                      ),
                      child: apple
                          ? IapTierPicker(
                              offers: offers,
                              budgetMinor: minor,
                              enabled: _pay != CheckoutState.paying,
                              onChanged: (o) => _changed(c, o.budgetMinor),
                            )
                          : MoneyInput(
                              label: context.l10n.copy037,
                              hintText: context.l10n.fieldHintAmount,
                              controller: _amount,
                              currency: c.currency,
                              leading: true,
                              helperText: minimum > 0
                                  ? context.l10n.adsMinimumHelper(minimumText)
                                  : null,
                              errorText: below
                                  ? context.l10n.adsMinimumError(minimumText)
                                  : null,
                              onChanged: (v) => _changed(c, v),
                            ),
                    ),
                    const SizedBox(height: AppSpaceTokens.s20),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpaceTokens.s20,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          EstimatePanel(
                            currency: c.currency,
                            budgetMinor: minor ?? 0,
                            estimate: below ? null : _estimate,
                            loading: _estimating,
                            price: price,
                            credit: split,
                          ),
                          AdCreditNote(
                            currency: c.currency,
                            budgetMinor: below ? 0 : (minor ?? 0),
                            vatRateBps: c.vat.rateBps,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpaceTokens.s20),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpaceTokens.s20,
                      ),
                      // An iPad window: the box at its designed width.
                      child: youDesignedWidth(
                        context,
                        CheckoutPaymentBox(
                          state: _pay,
                          amount: amountText,
                          title: context.l10n.copy038,
                          actionLabel: _pay == CheckoutState.error
                              ? context.l10n.adsTryAgain
                              : context.l10n.adsPayAmount(amountText),
                          message: _message,
                          currency: apple ? null : c.currency,
                          onAction:
                              minor == null ||
                                  below ||
                                  _estimating ||
                                  (apple && price == null)
                              ? null
                              : () => _payNow(c),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
