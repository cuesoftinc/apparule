import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/parse_amount.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// MoneyInput — the Figma `Money Input` (285:3140): an [AppTextField] with
/// the currency symbol as its unit and a number keypad. The caller reads
/// the amount in minor units through [parseAmountMinor] (same parser as
/// every amount field), and shows it back through `formatMoney`; the
/// symbol is the ISO code's symbol, never the code (C60).
class MoneyInput extends StatelessWidget {
  const MoneyInput({
    required this.controller,
    required this.currency,
    this.label,
    this.hintText,
    this.helperText,
    this.errorText,
    this.enabled = true,
    this.onChanged,
    super.key,
  });

  final TextEditingController controller;

  /// ISO 4217 code; the field shows its symbol.
  final String currency;
  final String? label;
  final String? hintText;
  final String? helperText;
  final String? errorText;
  final bool enabled;

  /// Called with the amount in minor units, or null when empty.
  final ValueChanged<int?>? onChanged;

  @override
  Widget build(BuildContext context) {
    return AppTextField(
      label: label,
      controller: controller,
      hintText: hintText,
      helperText: helperText,
      errorText: errorText,
      unit: currencySymbol(currency),
      enabled: enabled,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: <TextInputFormatter>[
        FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
      ],
      onChanged: onChanged == null
          ? null
          : (value) => onChanged!(parseAmountMinor(value, currency: currency)),
    );
  }
}
