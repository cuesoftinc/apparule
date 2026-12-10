import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/app_surface.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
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
    this.showEscrowExplainer = false,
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

  /// MI-15: the escrow explainer expands beneath on first payment.
  final bool showEscrowExplainer;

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
                    child: Icon(shape.icon, size: 18, color: iconColor),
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
              _explainerOrSpace(colors, radii, typography)
            else
              AnimatedSize(
                duration: theme.extension<AppMotion>()!.base,
                curve: theme.extension<AppMotion>()!.standardEasing,
                alignment: Alignment.topCenter,
                child: _explainerOrSpace(colors, radii, typography),
              ),
          ],
        ),
      ),
    );
  }

  /// The D64 expandable slot: zero-height at rest, the explainer card
  /// when [showEscrowExplainer] is up.
  Widget _explainerOrSpace(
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
                    LucideIcons.info,
                    size: 16,
                    color: colors.textSecondary,
                  ),
                ),
                Expanded(
                  child: Text(
                    'Your money stays with Apparule — not the '
                    'designer — until you confirm delivery. If '
                    'anything goes wrong, you can open a dispute '
                    'and get refunded.',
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
    required String price,
    required String fee,
    required String net,
  }) {
    final customer = role == PaymentRole.customer;
    switch (state) {
      case PaymentBoxState.quoted:
        return customer
            ? _PaymentShape(
                headline: 'Quote · $price',
                body: 'Includes 10% platform fee · $fee',
                cta: _PaymentCta('Pay $price', ButtonKind.primary),
              )
            : _PaymentShape(
                headline: 'Quote sent · $price',
                body: 'You receive $net after the 10% platform fee',
                cta: const _PaymentCta('Edit quote', ButtonKind.secondary),
              );
      case PaymentBoxState.paying:
        return customer
            ? _PaymentShape(
                headline: 'Quote · $price',
                body: 'Confirming payment with your bank…',
                cta: const _PaymentCta(
                  'Paying',
                  ButtonKind.primary,
                  loading: true,
                ),
              )
            : const _PaymentShape(
                headline: 'Payment in progress',
                body: 'The customer is completing payment',
              );
      case PaymentBoxState.escrowHeld:
        return _PaymentShape(
          icon: LucideIcons.shieldCheck,
          iconTone: _IconTone.success,
          headline: customer
              ? 'Your payment is held until you receive your order'
              : '$net is pending until delivery',
          body: customer
              ? '$price is with Apparule. It goes to the designer when you '
                    'confirm delivery, or 14 days after shipping'
              : 'It releases to you when the customer confirms delivery, or '
                    '14 days after shipping',
        );
      case PaymentBoxState.released:
        return customer
            ? const _PaymentShape(
                icon: LucideIcons.check,
                iconTone: _IconTone.success,
                headline: 'Payment released',
                body: 'You confirmed delivery — order complete',
              )
            : _PaymentShape(
                icon: LucideIcons.check,
                iconTone: _IconTone.success,
                headline: '$net released to you',
                body: 'Payout arrives within 2 business days',
                cta: const _PaymentCta('View payout', ButtonKind.secondary),
              );
      case PaymentBoxState.refunded:
        return customer
            ? _PaymentShape(
                icon: LucideIcons.clock,
                iconTone: _IconTone.warn,
                headline: '$price refunded',
                body: 'Refund to your original payment method in 5–7 days',
              )
            : const _PaymentShape(
                icon: LucideIcons.clock,
                iconTone: _IconTone.warn,
                headline: 'Order refunded',
                body: 'Escrow returned to the customer',
              );
      case PaymentBoxState.disputeFrozen:
        return _PaymentShape(
          icon: LucideIcons.triangleAlert,
          iconTone: _IconTone.error,
          headline: 'Funds frozen',
          body: customer
              ? 'Your payment stays held while support reviews the dispute'
              : 'The payment stays frozen while support reviews the dispute',
          cta: _PaymentCta(
            customer ? 'View dispute' : 'Respond to dispute',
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
    super.key,
  });

  final CheckoutState state;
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
