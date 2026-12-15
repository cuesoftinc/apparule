// The one money formatter (ruling C60): every displayed price goes through
// [formatMoney] and shows its currency symbol, never an ISO 4217 code and
// never a plain letter. Storage and APIs keep the ISO code (C37); only the
// display changes. The table is api/common/contract/currency/currencies.json,
// shared with Go and the web (currencies.g.dart is generated from it). Money
// text pairs the result with `FontFeature.tabularFigures()` at the call site
// (design.md §2 Type).

import 'package:apparule/src/core/utils/currencies.g.dart';
import 'package:apparule/src/core/utils/format_locale.dart';

const String _nbsp = ' ';
const String _minus = '−';

String _normalize(String currency) => currency.trim().toUpperCase();

CurrencyInfo? _infoOf(String currency) => kCurrencies[_normalize(currency)];

/// Minor-unit digits of an ISO 4217 [currency] (2 for pence, 0 for yen);
/// 2 for a code outside the table.
int currencyExponent(String currency) => _infoOf(currency)?.exponent ?? 2;

/// The display symbol for an ISO 4217 [currency] code: the plain symbol
/// (`$`, `£`, `₦`) by default; the disambiguated symbol (`US$`, `CA$`) only
/// with [disambiguate], for screens or messages that carry two currencies
/// sharing a symbol. A currency CLDR has no symbol for, and a code outside
/// the table, shows its code.
String currencySymbol(String currency, {bool disambiguate = false}) {
  final info = _infoOf(currency);
  if (info == null) return _normalize(currency);
  return disambiguate ? info.disambiguated : info.symbol;
}

/// True when two different currencies in [currencies] share a plain symbol
/// (a USD and a CAD price are both `$`), the case that needs `disambiguate`.
/// Compute it from the currencies actually on the screen.
bool currenciesClash(Iterable<String> currencies) {
  final seen = <String, String>{};
  for (final currency in currencies) {
    final info = _infoOf(currency);
    if (info == null) continue;
    final code = _normalize(currency);
    final previous = seen[info.symbol];
    if (previous != null && previous != code) return true;
    seen[info.symbol] = code;
  }
  return false;
}

final RegExp _endsInLetter = RegExp(r'\p{L}$', unicode: true);

/// Minor units (kobo, cents, pence) → a display price: `₦45,000`,
/// `£85.50`, `$85`. The minor-unit exponent follows the currency (yen and
/// CFA francs have none). Whole amounts drop the decimals, negatives lead
/// with `−`, a symbol made of letters gets the CLDR no-break space
/// (`Ksh 850`). [disambiguate] swaps `$` for `US$` and the like; pass it
/// only where two currencies sharing a symbol appear together. The number
/// is written with commas and a point in English and in the digits, grouping
/// and decimal mark of the active language otherwise.
String formatMoney(
  int minor, {
  required String currency,
  bool disambiguate = false,
}) {
  final exponent = currencyExponent(currency);
  final divisor = _pow10(exponent);
  final magnitude = minor.abs();
  final fraction = magnitude % divisor;
  final units = _group('${magnitude ~/ divisor}');
  final number = FormatLocale.isEnglish
      ? (fraction == 0
            ? units
            : '$units.${fraction.toString().padLeft(exponent, '0')}')
      : localNumber(
          magnitude / divisor,
          decimals: fraction == 0 ? 0 : exponent,
        );
  var symbol = currencySymbol(currency, disambiguate: disambiguate);
  if (_endsInLetter.hasMatch(symbol)) symbol = '$symbol$_nbsp';
  return '${minor < 0 ? _minus : ''}$symbol$number';
}

/// Minor units → the text of an amount field (`45000`, `42.5`).
String minorToInput(int minor, {required String currency}) {
  final divisor = _pow10(currencyExponent(currency));
  final value = minor / divisor;
  return value == value.truncateToDouble()
      ? value.toInt().toString()
      : value.toString();
}

/// The placeholder for an amount field: the reference price ([minor], the
/// look's base price) written without its currency symbol, or a neutral `0`
/// when there is none. Never a fixed made-up figure: the symbol sits in the
/// field's unit, so a hint that is not tied to the look misleads.
String amountHint({required String currency, int? minor}) => formatMoney(
  minor ?? 0,
  currency: currency,
).replaceFirst(currencySymbol(currency), '').trim();

/// A whole amount in major units (45,000 naira) → minor units, with the
/// currency's own exponent.
int majorToMinor(int major, {required String currency}) =>
    major * _pow10(currencyExponent(currency));

String _group(String digits) {
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}

int _pow10(int exponent) {
  var value = 1;
  for (var i = 0; i < exponent; i++) {
    value *= 10;
  }
  return value;
}
