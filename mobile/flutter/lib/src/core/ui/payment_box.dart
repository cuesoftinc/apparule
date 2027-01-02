import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_surface.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `PaymentBox` set's `state` axis (90:1103).
enum PaymentBoxState {
  quoted,
  paying,
  escrowHeld,
  released,
  refunded,
  disputeFrozen,
}

/// The `role` axis — whose side of the escrow the box narrates.
enum PaymentRole { customer, designer }

/// PaymentBox — the Figma `PaymentBox` set (90:1103); web sibling
/// `PaymentBox.tsx` (MI-15). Axes: `state` quoted (pay CTA) / paying
/// (spinner) / escrow-held (shield + first-payment explainer) / released /
/// refunded / dispute-frozen · `role` customer/designer. Carries the
/// itemized 10% fee line (A-1, ratified); money text sets
/// `FontFeature.tabularFigures()` (tnum canon — the Figma escrow masters
/// still miss the manual toggle; Flutter renders it regardless).
class PaymentBox extends StatelessWidget {
  const PaymentBox({
    required this.state,
    required this.role,
    required this.quoteCents,
    required this.currency,
    this.feeRefunded = false,
    this.showEscrowExplainer = false,
    this.releaseWhen,
    this.onPay,
    this.onAction,
    super.key,
  });

  final PaymentBoxState state;
  final PaymentRole role;

  /// Quote amount in kobo/cents.
  final int quoteCents;

  /// ISO 4217 code of [quoteCents]; displayed as its symbol.
  final String currency;

  /// An order paid now gets Paystack's fee back with a full refund (the
  /// server's word): its line only says that the fee is added.
  final bool feeRefunded;

  /// MI-15: the escrow explainer expands beneath on first payment.
  final bool showEscrowExplainer;

  /// When a shipped order confirms itself (`14 days after shipping`, or the
  /// date counted from the carrier's delivery); the 14-days wording when null.
  final String? releaseWhen;

  /// The `quoted` (customer) pay CTA.
  final VoidCallback? onPay;

  /// Secondary CTAs (Edit quote / View payout / dispute actions),
  /// called with the tapped label.
  final ValueChanged<String>? onAction;

  /// 10% platform fee (A-1, ratified).
  static const double feeRate = 0.1;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    final fee = (quoteCents * feeRate).round();
    final net = quoteCents - fee;
    final shape = _shapeFor(
      l10n: context.l10n,
      price: formatMoney(quoteCents, currency: currency),
      fee: formatMoney(fee, currency: currency),
      net: formatMoney(net, currency: currency),
    );
    final iconColor = switch (shape.iconTone) {
      _IconTone.success => colors.stateFits,
      _IconTone.warn => colors.stateTight,
      _IconTone.error => colors.stateDanger,
      null => null,
    };

    const tnum = <FontFeature>[FontFeature.tabularFigures()];

    return Semantics(
      label: context.l10n.copy010,
      container: true,
      child: AppSurface(
        padding: const EdgeInsets.all(AppLayoutTokens.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                if (shape.icon != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: AppSpaceTokens.s8,
                    ),
                    child: Icon(
                      shape.icon,
                      size: AppIconTokens.compact,
                      color: iconColor,
                    ),
                  ),
                Expanded(
                  child: Text(
                    shape.headline,
                    style: typography.bodyStrong.copyWith(
                      color: colors.textPrimary,
                      fontFeatures: tnum,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpaceTokens.s8),
            Text(
              shape.body,
              style: typography.caption.copyWith(
                color: colors.textSecondary,
                fontFeatures: tnum,
              ),
            ),
            // Prop-contract (CLASS 3): a CTA renders only when its
            // handler exists — an enabled button that does nothing is a
            // dead affordance (D06/D42). The pay CTA's loading variant
            // is state feedback, not an affordance, so `paying` renders
            // regardless.
            if (shape.cta case final cta?
                when cta.kind == ButtonKind.primary
                    ? (onPay != null || cta.loading)
                    : onAction != null) ...<Widget>[
              const SizedBox(height: AppSpaceTokens.s8),
              Button(
                label: cta.label,
                kind: cta.kind,
                loading: cta.loading,
                expand: true,
                onPressed: cta.kind == ButtonKind.primary
                    ? onPay
                    : () => onAction!(cta.label),
              ),
            ],
            // MI-15 (D64): the escrow explainer EXPANDS beneath on first
            // payment — the size animates open when [showEscrowExplainer]
            // flips at the just-paid moment (reduced motion renders the
            // end state directly; a zero-duration AnimatedSize re-dirties
            // itself during layout).
            if (MediaQuery.disableAnimationsOf(context))
              _explainerOrSpace(context, colors, radii, typography)
            else
              AnimatedSize(
                duration: theme.extension<AppMotion>()!.base,
                curve: theme.extension<AppMotion>()!.standardEasing,
                alignment: Alignment.topCenter,
                child: _explainerOrSpace(context, colors, radii, typography),
              ),
          ],
        ),
      ),
    );
  }

  /// The D64 expandable slot: zero-height at rest, the explainer card
  /// when [showEscrowExplainer] is up.
  Widget _explainerOrSpace(
    BuildContext context,
    AppColors colors,
    AppRadii radii,
    AppTypography typography,
  ) => !showEscrowExplainer
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
          child: Container(
            padding: const EdgeInsets.all(AppSpaceTokens.s12),
            decoration: BoxDecoration(
              color: colors.bgRaised,
              borderRadius: BorderRadius.circular(radii.md),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    top: AppSpaceTokens.s2,
                    end: AppSpaceTokens.s8,
                  ),
                  child: Icon(
                    AppIcons.info,
                    size: AppIconTokens.small,
                    color: colors.textSecondary,
                  ),
                ),
                Expanded(
                  child: Text(
                    context.l10n.payBoxExplainer,
                    style: typography.caption.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

  /// Copy and anatomy per state × role — the Figma masters' shapes,
  /// carried verbatim from the web sibling.
  _PaymentShape _shapeFor({
    required AppLocalizations l10n,
    required String price,
    required String fee,
    required String net,
  }) {
    final customer = role == PaymentRole.customer;
    final feeNote = feeRefunded
        ? l10n.payBoxPaystackFeeAdded
        : l10n.payBoxPaystackFeeNote;
    switch (state) {
      case PaymentBoxState.quoted:
        return customer
            ? _PaymentShape(
                headline: l10n.payBoxQuoteHeadline(price),
                body: paystackTakes(currency)
                    ? '${l10n.payBoxQuotedFeeBody(fee)}\n$feeNote'
                    : l10n.payBoxQuotedFeeBody(fee),
                cta: _PaymentCta(l10n.payBoxPay(price), ButtonKind.primary),
              )
            : _PaymentShape(
                headline: l10n.payBoxQuoteSentHeadline(price),
                body: l10n.payBoxQuoteSentBody(net),
                cta: _PaymentCta(l10n.payBoxEditQuote, ButtonKind.secondary),
              );
      case PaymentBoxState.paying:
        return customer
            ? _PaymentShape(
                headline: l10n.payBoxQuoteHeadline(price),
                body: l10n.payBoxConfirmingBody,
                cta: _PaymentCta(
                  l10n.payBoxPaying,
                  ButtonKind.primary,
                  loading: true,
                ),
              )
            : _PaymentShape(
                headline: l10n.payBoxInProgressHeadline,
                body: l10n.payBoxInProgressBody,
              );
      case PaymentBoxState.escrowHeld:
        return _PaymentShape(
          icon: AppIcons.shieldCheck,
          iconTone: _IconTone.success,
          headline: customer
              ? l10n.payBoxEscrowHeadlineCustomer
              : l10n.payBoxEscrowHeadlineDesigner(net),
          body: customer
              ? l10n.payBoxEscrowBodyCustomer(
                  price,
                  releaseWhen ?? l10n.releaseWhenAfterShipping,
                )
              : l10n.payBoxEscrowBodyDesigner(
                  releaseWhen ?? l10n.releaseWhenAfterShipping,
                ),
        );
      case PaymentBoxState.released:
        return customer
            ? _PaymentShape(
                icon: AppIcons.check,
                iconTone: _IconTone.success,
                headline: l10n.payBoxReleasedHeadline,
                body: l10n.payBoxReleasedBody,
              )
            : _PaymentShape(
                icon: AppIcons.check,
                iconTone: _IconTone.success,
                headline: l10n.payBoxReleasedDesignerHeadline(net),
                body: l10n.payBoxReleasedDesignerBody,
                cta: _PaymentCta(l10n.payBoxViewPayout, ButtonKind.secondary),
              );
      case PaymentBoxState.refunded:
        return customer
            ? _PaymentShape(
                icon: AppIcons.clock,
                iconTone: _IconTone.warn,
                headline: l10n.payBoxRefundedHeadline(price),
                body: l10n.payBoxRefundedBody,
              )
            : _PaymentShape(
                icon: AppIcons.clock,
                iconTone: _IconTone.warn,
                headline: l10n.payBoxRefundedDesignerHeadline,
                body: l10n.payBoxRefundedDesignerBody,
              );
      case PaymentBoxState.disputeFrozen:
        return _PaymentShape(
          icon: AppIcons.alert,
          iconTone: _IconTone.error,
          headline: l10n.payBoxFrozenHeadline,
          body: customer
              ? l10n.payBoxFrozenBodyCustomer
              : l10n.payBoxFrozenBodyDesigner,
          cta: _PaymentCta(
            customer ? l10n.payBoxViewDispute : l10n.payBoxRespondDispute,
            ButtonKind.secondary,
          ),
        );
    }
  }
}

enum _IconTone { success, warn, error }

class _PaymentShape {
  const _PaymentShape({
    required this.headline,
    required this.body,
    this.icon,
    this.iconTone,
    this.cta,
  });

  final IconData? icon;
  final _IconTone? iconTone;
  final String headline;
  final String body;
  final _PaymentCta? cta;
}

class _PaymentCta {
  const _PaymentCta(this.label, this.kind, {this.loading = false});

  final String label;
  final ButtonKind kind;
  final bool loading;
}

/// Whether Paystack settles [currency]: the same list as the API's
/// PAYSTACK_CURRENCIES default. Paystack's processing fee is the customer's,
/// added at checkout and not refunded (owner, 15 Dec 2026), so a checkout in
/// one of these shows that line beside its total.
bool paystackTakes(String? currency) =>
    currency != null && _paystackCurrencies.contains(currency.toUpperCase());

final List<String> _paystackCurrencies = 'NGN,GHS,KES,ZAR,XOF,USD'.split(',');

/// The Figma `Payment Box` State axis for an ad budget (285:3363).
enum CheckoutState { checkout, paying, paid, error }

/// CheckoutPaymentBox — the Figma `Payment Box` set (285:3363): paying an
/// ad budget. Checkout shows the amount and a Pay button, Paying a
/// spinner, Paid the receipt line, Error the reason with Try Again. The
/// amount arrives through `formatMoney`.
class CheckoutPaymentBox extends StatelessWidget {
  const CheckoutPaymentBox({
    required this.state,
    required this.amount,
    required this.title,
    required this.actionLabel,
    required this.onAction,
    this.message,
    this.currency,
    super.key,
  });

  final CheckoutState state;

  /// The checkout's currency, when a card (not Apple or credit) pays it: a
  /// Paystack currency adds the processing-fee line under the amount.
  final String? currency;
  final String amount;
  final String title;
  final String actionLabel;
  final VoidCallback? onAction;

  /// The receipt line (Paid) or the reason (Error).
  final String? message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final type = Theme.of(context).extension<AppTypography>()!;
    final radii = Theme.of(context).extension<AppRadii>()!;
    final paid = state == CheckoutState.paid;
    final error = state == CheckoutState.error;
    return Container(
      padding: const EdgeInsets.all(AppSpaceTokens.s16),
      decoration: BoxDecoration(
        color: colors.bgSurface,
        borderRadius: BorderRadius.circular(radii.lg),
        border: Border.all(color: colors.lineHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(title, style: type.label.copyWith(color: colors.textSecondary)),
          const SizedBox(height: AppSpaceTokens.s4),
          Text(
            amount,
            style: type.title.copyWith(
              color: colors.textPrimary,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
          if (!paid && paystackTakes(currency)) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s8),
            Text(
              context.l10n.payBoxPaystackFeeNote,
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
          ],
          if (message != null) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s8),
            Text(
              message!,
              style: type.body.copyWith(
                color: error
                    ? colors.stateDanger
                    : paid
                    ? colors.stateFits
                    : colors.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: AppSpaceTokens.s12),
          if (!paid)
            Button(
              label: actionLabel,
              onPressed: state == CheckoutState.paying ? null : onAction,
              loading: state == CheckoutState.paying,
              expand: true,
              kind: error ? ButtonKind.secondary : ButtonKind.primary,
            ),
        ],
      ),
    );
  }
}
