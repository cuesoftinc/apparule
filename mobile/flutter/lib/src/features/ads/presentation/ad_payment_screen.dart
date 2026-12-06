import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/payment_box.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ad_checkout.dart';
import 'package:apparule/src/features/ads/presentation/ads_parts.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/ads/presentation/ads_text.dart';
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
      final paid = await runAdCheckout(repo, checkout);
      if (!mounted) return;
      if (!paid) {
        setState(() {
          _state = CheckoutState.error;
          _message = 'We have not received your payment yet. Try again.';
        });
        return;
      }
      ref
        ..invalidate(adsCampaignProvider(c.id))
        ..invalidate(adsCampaignsProvider)
        ..invalidate(adsReceiptsProvider);
      setState(() {
        _state = CheckoutState.paid;
        _message = 'Receipt sent to your email.';
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _state = CheckoutState.error;
        _message = paymentErrorText(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(adsCampaignProvider(widget.id));
    final c = state.value;
    final colors = context.appColors;
    final type = context.appType;
    final vat = c?.vat ?? AdVat.none;
    final total = c == null ? 0 : c.budgetMinor + vat.amountMinor;
    final amount = c == null ? '' : formatMoney(total, currency: c.currency);
    return AppScreen(
      title: AdsText.campaignPayment,
      onBack: () => context.canPop()
          ? context.pop()
          : CampaignReviewRoute(id: widget.id).go(context),
      backLabel: AdsText.back,
      actions: c != null && _state == CheckoutState.paid
          ? <Widget>[
              Button(
                label: 'View Campaign',
                expand: true,
                onPressed: () =>
                    CampaignReviewRoute(id: c.id).pushReplacement(context),
              ),
            ]
          : const <Widget>[],
      body: c == null
          ? const SizedBox.shrink()
          : ListView(
              padding: appScrollPadding(
                context,
                const EdgeInsets.only(bottom: 24),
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
                      '${formatMoney(c.budgetMinor, currency: c.currency)} · '
                      '${campaignDates(c)}',
                ),
                const SizedBox(height: AppSpaceTokens.s8),
                AdSummaryRow(
                  label: 'Ad Budget',
                  value: formatMoney(c.budgetMinor, currency: c.currency),
                ),
                AdSummaryRow(
                  label: vatLabel(vat),
                  value: formatMoney(vat.amountMinor, currency: c.currency),
                ),
                if (vatReasonLine(vat) != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    child: Text(
                      vatReasonLine(vat)!,
                      style: type.caption.copyWith(color: colors.textSecondary),
                    ),
                  ),
                const SizedBox(height: AppSpaceTokens.s16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: CheckoutPaymentBox(
                    state: _state,
                    amount: amount,
                    title: 'Pay for Ad',
                    actionLabel: switch (_state) {
                      CheckoutState.paid => 'View Campaign',
                      CheckoutState.error => 'Try Again',
                      _ => 'Pay $amount',
                    },
                    message: _message,
                    onAction: _state == CheckoutState.paying
                        ? null
                        : _state == CheckoutState.paid
                        ? () => CampaignReviewRoute(
                            id: c.id,
                          ).pushReplacement(context)
                        : () => _pay(c),
                  ),
                ),
              ],
            ),
    );
  }
}
