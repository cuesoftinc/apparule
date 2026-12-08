import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:material_ui/material_ui.dart';

/// One currency the picker offers: the ISO code for storage and the name
/// the row shows beside its symbol.
@immutable
class CurrencyChoice {
  const CurrencyChoice({required this.currency, required this.name});

  final String currency;
  final String name;
}

/// The picker rows of the currencies ads are sold in, with their names.
const List<CurrencyChoice> kCurrencyChoices = <CurrencyChoice>[
  CurrencyChoice(currency: 'NGN', name: 'Naira'),
  CurrencyChoice(currency: 'USD', name: 'Dollar'),
  CurrencyChoice(currency: 'GBP', name: 'Pound'),
  CurrencyChoice(currency: 'EUR', name: 'Euro'),
  CurrencyChoice(currency: 'GHS', name: 'Cedi'),
  CurrencyChoice(currency: 'KES', name: 'Shilling'),
  CurrencyChoice(currency: 'ZAR', name: 'Rand'),
];

/// The picker row for [code]: its name, or its symbol when it has none.
CurrencyChoice currencyChoiceFor(String code) => kCurrencyChoices.firstWhere(
  (choice) => choice.currency == code,
  orElse: () => CurrencyChoice(currency: code, name: currencySymbol(code)),
);

/// CurrencyPicker — the Figma `Currency Picker` (285:3238): the currencies
/// a flow offers (the rate card's, never a fixed list) as radio rows showing
/// the symbol and the name.
class CurrencyPicker extends StatelessWidget {
  const CurrencyPicker({
    required this.selected,
    required this.onChanged,
    required this.options,
    super.key,
  });

  /// The ISO code of the chosen currency.
  final String selected;
  final ValueChanged<String> onChanged;

  final List<CurrencyChoice> options;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    String say(CurrencyChoice choice) =>
        [choice.name, currencySymbol(choice.currency)].join(', ');
    return Column(
      children: <Widget>[
        for (final choice in options)
          AppTapArea(
            onPressed: () => onChanged(choice.currency),
            radius: BorderRadius.circular(context.appRadii.md),
            semanticLabel: say(choice),
            selected: choice.currency == selected,
            builder: (context, state) => SizedBox(
              height: 56,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s16,
                ),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: colors.accentTint,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        currencySymbol(choice.currency),
                        style: type.bodyStrong.copyWith(
                          color: colors.accentPressed,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpaceTokens.s12),
                    Expanded(
                      child: Text(
                        choice.name,
                        style: type.bodyStrong.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    if (choice.currency == selected)
                      Icon(
                        AppIcons.check,
                        size: 20,
                        color: colors.accentDefault,
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
