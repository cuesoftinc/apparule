// The one money formatter (ruling C60): every displayed price goes through
// [formatMoney] and shows its currency symbol, never an ISO 4217 code and
// never a plain letter. Storage and APIs keep the ISO code (C37); only the
// display changes. Money text pairs the result with
// `FontFeature.tabularFigures()` at the call site (design.md §2 Type).

import 'package:intl/intl.dart';

/// A currency's display symbols: `narrow` is what a screen shows alone
/// (`$`), `standard` is the disambiguated form (`US$`) used only when two
/// currencies that share a narrow symbol sit on the same screen or message.
typedef CurrencySymbols = ({String narrow, String standard});

CurrencySymbols _same(String symbol) => (narrow: symbol, standard: symbol);

/// CLDR `en` symbols per ISO 4217 code. A code CLDR has no symbol for maps
/// to itself (the only place a code reaches the screen); a code outside
/// this table does the same.
final Map<String, CurrencySymbols> _symbols = <String, CurrencySymbols>{
  'NGN': _same('₦'),
  'GBP': _same('£'),
  'EUR': _same('€'),
  'USD': (narrow: r'$', standard: r'US$'),
  'CAD': (narrow: r'$', standard: r'CA$'),
  'AUD': (narrow: r'$', standard: r'A$'),
  'NZD': (narrow: r'$', standard: r'NZ$'),
  'HKD': (narrow: r'$', standard: r'HK$'),
  'MXN': (narrow: r'$', standard: r'MX$'),
  'SGD': (narrow: r'$', standard: r'S$'),
  'ARS': (narrow: r'$', standard: r'AR$'),
  'CLP': (narrow: r'$', standard: r'CL$'),
  'COP': (narrow: r'$', standard: r'CO$'),
  'JMD': (narrow: r'$', standard: r'J$'),
  'TTD': (narrow: r'$', standard: r'TT$'),
  'BBD': (narrow: r'$', standard: r'BB$'),
  'BSD': (narrow: r'$', standard: r'B$'),
  'NAD': (narrow: r'$', standard: r'NA$'),
  'XCD': (narrow: r'$', standard: r'EC$'),
  'TWD': _same(r'NT$'),
  'BRL': _same(r'R$'),
  'ZAR': _same('R'),
  'GHS': _same('₵'),
  'KES': _same('Ksh'),
  'EGP': _same('E£'),
  'XOF': _same('F\u202fCFA'),
  'XAF': _same('FCFA'),
  'XPF': _same('CFPF'),
  'JPY': (narrow: '¥', standard: 'JP¥'),
  'CNY': (narrow: '¥', standard: 'CN¥'),
  'INR': _same('₹'),
  'KRW': _same('₩'),
  'ILS': _same('₪'),
  'PHP': _same('₱'),
  'VND': _same('₫'),
  'UAH': _same('₴'),
  'THB': _same('฿'),
  'TRY': _same('₺'),
  'RUB': _same('₽'),
  'KZT': _same('₸'),
  'GEL': _same('₾'),
  'BDT': _same('৳'),
  'CRC': _same('₡'),
  'PLN': _same('zł'),
  'CZK': _same('Kč'),
  'HUF': _same('Ft'),
  'RON': _same('lei'),
  'IDR': _same('Rp'),
  'MYR': _same('RM'),
  'BWP': _same('P'),
  'ZMW': _same('ZK'),
  'RWF': _same('RF'),
  'PEN': _same('S/'),
  'SEK': (narrow: 'kr', standard: 'SEK'),
  'NOK': (narrow: 'kr', standard: 'NOK'),
  'DKK': (narrow: 'kr', standard: 'DKK'),
  'ISK': (narrow: 'kr', standard: 'ISK'),
  'PKR': (narrow: 'Rs', standard: 'PKR'),
  'LKR': (narrow: 'Rs', standard: 'LKR'),
  'NPR': (narrow: 'Rs', standard: 'NPR'),
  'MUR': (narrow: 'Rs', standard: 'MUR'),
};

/// Currencies CLDR gives no distinct symbol for: they show their own code
/// as the symbol (`CHF 85`).
const Set<String> currenciesWithoutDistinctSymbol = <String>{
  'CHF', 'AED', 'SAR', 'QAR', 'KWD', 'BHD', 'OMR', 'JOD', 'MAD', 'TND', //
  'DZD', 'LYD', 'IQD', 'ETB', 'TZS', 'UGX',
};

/// Currencies whose disambiguated form is their code, because CLDR has no
/// other symbol that tells them apart from the `kr` and `Rs` families.
const Set<String> currenciesDisambiguatedByCode = <String>{
  'SEK', 'NOK', 'DKK', 'ISK', 'PKR', 'LKR', 'NPR', 'MUR', //
};

/// Minor-unit exponent per ISO 4217 (default 2).
const Set<String> _zeroDecimal = <String>{
  'JPY', 'KRW', 'VND', 'XAF', 'XOF', 'XPF', 'UGX', 'RWF', 'CLP', 'ISK', //
  'PYG', 'GNF', 'KMF', 'DJF', 'BIF', 'VUV',
};
const Set<String> _threeDecimal = <String>{
  'BHD', 'KWD', 'OMR', 'JOD', 'TND', 'LYD', 'IQD', //
};

int _exponent(String code) {
  if (_zeroDecimal.contains(code)) return 0;
  if (_threeDecimal.contains(code)) return 3;
  return 2;
}

/// The display symbol for an ISO 4217 [currency] code: the narrow symbol
/// (`$`, `£`, `₦`) by default; the disambiguated standard symbol (`US$`,
/// `CA$`) only with [disambiguate], for screens or messages that carry two
/// currencies sharing a narrow symbol (a converted price under the
/// original). A currency CLDR has no symbol for shows its code.
String currencySymbol(String currency, {bool disambiguate = false}) {
  final code = currency.trim().toUpperCase();
  final known = _symbols[code];
  if (known != null) return disambiguate ? known.standard : known.narrow;
  return code;
}

final RegExp _endsInLetter = RegExp(r'\p{L}$', unicode: true);

/// Minor units (kobo, cents, pence) → a display price: `₦45,000`,
/// `£85.50`, `$85`. Whole amounts drop the decimals, negatives lead with
/// `−`. The symbol is joined to the number the way [locale] writes it
/// (prefix in `en`); a symbol made of letters gets the CLDR no-break space
/// (`Ksh 850`). [disambiguate] swaps `$` for `US$` and the like; pass it
/// only where two currencies sharing a symbol appear together.
String formatMoney(
  int minor, {
  required String currency,
  bool disambiguate = false,
  String? locale,
}) {
  final code = currency.trim().toUpperCase();
  final exponent = _exponent(code);
  final unit = _pow10(exponent);
  final magnitude = minor.abs();
  final whole = magnitude % unit == 0;
  var symbol = currencySymbol(code, disambiguate: disambiguate);
  if (_endsInLetter.hasMatch(symbol)) symbol = '$symbol ';
  final resolved = locale ?? Intl.defaultLocale ?? 'en';
  final format = NumberFormat.currency(
    locale: NumberFormat.localeExists(resolved) ? resolved : 'en',
    symbol: symbol,
    decimalDigits: whole ? 0 : exponent,
  );
  final text = format.format(magnitude / unit);
  return minor < 0 ? '−$text' : text;
}

int _pow10(int exponent) {
  var value = 1;
  for (var i = 0; i < exponent; i++) {
    value *= 10;
  }
  return value;
}
