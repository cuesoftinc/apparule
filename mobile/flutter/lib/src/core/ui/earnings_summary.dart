import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_surface.dart';
import 'package:apparule/src/core/ui/stat.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:material_ui/material_ui.dart';

/// EarningsSummary — two surface cards, Available (released balance) and
/// Pending (held until the shopper receives the order), each a Figma `Stat`
/// (label over a Measure figure) with tabular figures.
class EarningsSummary extends StatelessWidget {
  const EarningsSummary({
    required this.balanceCents,
    required this.pendingCents,
    required this.currency,
    this.disambiguate = false,
    super.key,
  });

  /// Released balance in kobo/cents.
  final int balanceCents;

  /// Escrow-held amount in kobo/cents.
  final int pendingCents;

  final String currency;

  /// Two currencies sharing a symbol are on the screen: write `US$`, `CA$`.
  final bool disambiguate;

  @override
  Widget build(BuildContext context) {
    Widget card(String label, int cents) => AppSurface(
      child: DefaultTextStyle.merge(
        style: const TextStyle(
          fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
        ),
        child: AppStat(
          label: label,
          value: formatMoney(
            cents,
            currency: currency,
            disambiguate: disambiguate,
          ),
        ),
      ),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        Expanded(child: card(context.l10n.uiAEarningsAvailable, balanceCents)),
        Expanded(child: card(context.l10n.uiAEarningsPending, pendingCents)),
      ],
    );
  }
}
