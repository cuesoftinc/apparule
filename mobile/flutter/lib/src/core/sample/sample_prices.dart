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
}
