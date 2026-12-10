import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/price_conversion.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What a shopper reads under an amount: the estimate in their own currency
/// (labelled as one) and the currency the charge is made in.
class OrderCurrencyNote extends ConsumerWidget {
  const OrderCurrencyNote({
    required this.cents,
    required this.currency,
    this.showConverted = true,
    this.showCharge = false,
    super.key,
  });

  final int cents;
  final String currency;

  /// True at pay time: the charge currency is stated.
  final bool showCharge;

  /// The estimate in the viewer's currency.
  final bool showConverted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final converted = convertedByLocale(
      cents,
      from: currency,
      to: ref.watch(viewerCurrencyProvider),
      rates: ref.watch(fxRatesProvider).value,
      locale: Localizations.localeOf(context).toLanguageTag(),
    );
    final lines = <String>[
      if (showConverted && converted != null)
        l10n.orderConvertedLine(converted),
      if (showCharge)
        l10n.orderChargeLine(
          formatMoney(cents, currency: currency, disambiguate: true),
        ),
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpaceTokens.s4),
      child: Text(
        lines.join(' · '),
        style: context.appType.caption.copyWith(
          color: context.appColors.textSecondary,
        ),
      ),
    );
  }
}
