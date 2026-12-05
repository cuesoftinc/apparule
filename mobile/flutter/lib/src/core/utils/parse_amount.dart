import 'package:apparule/src/core/utils/money.dart';

/// One money parser for every amount field (the interaction audit's
/// CLASS 8 lock — hand-rolled per-surface parsing let the quote sheet's
/// own "45,000" hint disable its CTA, D05).
///
/// Strips everything but digits and dots ("₦45,000" → 45000, "45 000.50"
/// → 45000.5), then parses. Null for empty or unparseable input — the
/// callers' CTA gate.
double? parseAmount(String input) {
  final cleaned = input.replaceAll(RegExp(r'[^\d.]'), '');
  if (cleaned.isEmpty) return null;
  return double.tryParse(cleaned);
}

/// [parseAmount] in the [currency]'s minor units (kobo, cents, whole yen) —
/// what the repositories speak. Null propagates; fractions round to the
/// nearest minor unit.
int? parseAmountMinor(String input, {required String currency}) {
  final amount = parseAmount(input);
  if (amount == null) return null;
  var scale = 1;
  for (var i = 0; i < currencyExponent(currency); i++) {
    scale *= 10;
  }
  return (amount * scale).round();
}
