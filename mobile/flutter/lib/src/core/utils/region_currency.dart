import 'package:apparule/src/core/utils/currencies.g.dart';

/// The currency [countryCode] (ISO 3166-1 alpha-2) prices in, or null when
/// the country is unknown or its currency is not in the money table. The
/// table is api/common/contract/currency/regions.json.
String? currencyForRegion(String? countryCode) {
  final code = countryCode?.trim().toUpperCase();
  if (code == null || code.isEmpty) return null;
  return kRegionCurrencies[code];
}
