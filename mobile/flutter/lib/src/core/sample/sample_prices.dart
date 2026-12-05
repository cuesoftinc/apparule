import 'package:apparule/src/core/utils/money.dart';

/// An amount in minor units and its ISO currency. Shown only through
/// [text], which is `formatMoney` (C60: symbols, never codes).
class SamplePrice {
  const SamplePrice(this.minor, this.currency);

  /// Naira (kobo).
  const SamplePrice.ngn(this.minor) : currency = 'NGN';

  /// Pounds (pence).
  const SamplePrice.gbp(this.minor) : currency = 'GBP';

  /// Dollars (cents).
  const SamplePrice.usd(this.minor) : currency = 'USD';

  /// Euros (cents).
  const SamplePrice.eur(this.minor) : currency = 'EUR';

  /// Cedis (pesewas).
  const SamplePrice.ghs(this.minor) : currency = 'GHS';

  final int minor;
  final String currency;

  /// `£85`, `₦45,000`, `$85`.
  String get text => formatMoney(minor, currency: currency);

  /// The approximate naira value as `about ₦1.2m`, computed from the sample
  /// rate table, never typed. Null when the price is already in naira.
  String? get approximateNaira {
    if (currency == 'NGN') return null;
    final naira = minor / 100 * _rate(currency);
    return 'about ${_compactNaira(naira)}';
  }
}

/// Naira per unit of [currency]; dollars when it is not in the table.
double _rate(String currency) {
  if (currency == 'GBP') return 1650;
  if (currency == 'EUR') return 1400;
  if (currency == 'GHS') return 90;
  if (currency == 'KES') return 10;
  return 1300;
}

String _compactNaira(double naira) {
  final symbol = currencySymbol('NGN');
  if (naira >= 1000000) {
    final millions = naira / 1000000;
    final text = millions.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '');
    return '$symbol${text}m';
  }
  if (naira >= 1000) return '$symbol${(naira / 1000).round()}k';
  return '$symbol${naira.round()}';
}
