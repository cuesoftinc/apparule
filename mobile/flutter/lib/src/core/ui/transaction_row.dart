import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:material_ui/material_ui.dart';

/// The `TransactionRow` kind axis: payout, escrow held, fee line (10%). The
/// glyph and label ride the enum.
enum TransactionKind {
  payout(AppIcons.creditCard),
  escrowHeld(AppIcons.shieldCheck),
  escrowFrozen(AppIcons.shieldAlert),
  refund(AppIcons.undo),
  feeLine(AppIcons.info);

  const TransactionKind(this.icon);

  final IconData icon;

  String label(AppLocalizations l10n) => switch (this) {
    TransactionKind.payout => l10n.uiATransactionPayout,
    TransactionKind.escrowHeld => l10n.uiATransactionEscrowHeld,
    TransactionKind.escrowFrozen => l10n.uiATransactionEscrowFrozen,
    TransactionKind.refund => l10n.uiATransactionRefund,
    TransactionKind.feeLine => l10n.uiATransactionFeeLine,
  };
}

/// TransactionRow — an earnings ledger row in the Figma `Info Row` anatomy:
/// a 36 px accent-tint circle with the kind glyph, a Body Strong label line
/// (default `{kind} · {orderNumber}`, or free text such as "Payout to GTBank
/// ••• 4521"), a Caption meta line (`provider ref · date`) and the tabular
/// amount: credits read `+` in the fits colour, debits in the text colour.
class TransactionRow extends StatelessWidget {
  const TransactionRow({
    required this.kind,
    required this.amountCents,
    required this.currency,
    this.disambiguate = false,
    this.label,
    this.orderNumber,
    this.providerRef,
    this.dateLabel,
    this.showDivider = true,
    super.key,
  });

  final TransactionKind kind;

  /// Signed amount in kobo/cents; negative rows are debits.
  final int amountCents;

  final String currency;

  /// Two currencies sharing a symbol are on the screen: write `US$`, `CA$`.
  final bool disambiguate;

  /// First-line override; defaults to `{kind label} · {orderNumber}`.
  final String? label;

  /// The `#APR-1042` idiom; feeds the default label.
  final String? orderNumber;

  /// Paystack reference (`PSK-…`); leads the meta line when present.
  final String? providerRef;

  /// Pre-formatted date for the meta line.
  final String? dateLabel;

  /// The hairline under the row (off for the last row of a list).
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    final negative = amountCents < 0;
    final amount = formatMoney(
      amountCents,
      currency: currency,
      disambiguate: disambiguate,
    );
    final kindLabel = kind.label(context.l10n);
    final line =
        label ??
        (orderNumber == null ? kindLabel : '$kindLabel · $orderNumber');
    final meta = <String>[?providerRef, ?dateLabel].join(' · ');

    return DecoratedBox(
      decoration: BoxDecoration(
        border: showDivider
            ? Border(bottom: BorderSide(color: colors.lineHairline))
            : null,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s12),
        child: Row(
          children: <Widget>[
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.accentTint,
                borderRadius: BorderRadius.circular(radii.full),
              ),
              child: Icon(
                kind.icon,
                size: AppIconTokens.compact,
                color: colors.accentPressed,
              ),
            ),
            const SizedBox(width: AppSpaceTokens.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpaceTokens.s2,
                children: <Widget>[
                  Text(
                    line,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: typography.bodyStrong.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  if (meta.isNotEmpty)
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: typography.caption.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: AppSpaceTokens.s12),
            Text(
              '${negative ? '' : '+'}$amount',
              style: typography.bodyStrong.copyWith(
                color: negative ? colors.textPrimary : colors.stateFits,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
