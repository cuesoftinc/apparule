import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_surface.dart';
import 'package:apparule/src/core/ui/stat.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:material_ui/material_ui.dart';

/// EarningsSummary — two surface cards, Available (released balance) and
/// In Escrow (held), each a Figma `Stat` (label over a Measure figure) with
/// tabular figures.
class EarningsSummary extends StatelessWidget {
  const EarningsSummary({
    required this.balanceCents,
    required this.pendingCents,
    this.currency = 'NGN',
    super.key,
  });

  /// Released balance in kobo/cents.
  final int balanceCents;

  /// Escrow-held amount in kobo/cents.
  final int pendingCents;

  final String currency;

  @override
  Widget build(BuildContext context) {
    Widget card(String label, int cents) => AppSurface(
      child: DefaultTextStyle.merge(
        style: const TextStyle(
          fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
        ),
        child: AppStat(
          label: label,
          value: formatNaira(cents, currency: currency),
        ),
      ),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        Expanded(child: card('Available', balanceCents)),
        Expanded(child: card('In Escrow', pendingCents)),
      ],
    );
  }
}
