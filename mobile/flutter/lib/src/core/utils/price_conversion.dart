import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

/// The currency the viewer reads prices in: the one the phone's region uses
/// (`GET /countries`), or null until it is known, which shows each price in
/// its own currency only.
final Provider<String?> viewerCurrencyProvider = Provider<String?>((ref) {
  final country = countryByCode(
    ref.watch(countriesProvider).value,
    ref.watch(deviceRegionProvider),
  );
  final currency = country?.currency ?? '';
  return currency.isEmpty ? null : currency;
});

/// [minor] of [from] as a compact amount in [to] (`₦1.2m`, `£85`) at
/// [rates], or null when both are the same currency, [to] or [rates] is not
/// known yet, or a rate is missing.
String? convertedCompact(
  int minor, {
  required String from,
  required String? to,
  required FxTable? rates,
}) {
  if (to == null || rates == null) return null;
  final source = from.toUpperCase();
  final target = to.toUpperCase();
  if (source == target) return null;
  final fromRate = rates.perUnit[source];
  final toRate = rates.perUnit[target];
  if (fromRate == null || toRate == null) return null;
  final major = minor / _pow10(currencyExponent(source));
  return _compact(major * fromRate / toRate, target);
}

int _pow10(int exponent) {
  var out = 1;
  for (var i = 0; i < exponent; i++) {
    out *= 10;
  }
  return out;
}

String _compact(double amount, String currency) {
  final symbol = currencySymbol(currency);
  if (amount >= 1000000) {
    final millions = (amount / 1000000).toStringAsFixed(1);
    return '$symbol${millions.replaceAll(RegExp(r'\.0$'), '')}m';
  }
  if (amount >= 10000) return '$symbol${(amount / 1000).round()}k';
  if (amount >= 1000) {
    final thousands = (amount / 1000).toStringAsFixed(1);
    return '$symbol${thousands.replaceAll(RegExp(r'\.0$'), '')}k';
  }
  return '$symbol${amount.round()}';
}

/// [minor] of [from] as a whole amount in [to] written by [locale]
/// (`£28`, `₦45,000`), or null where [convertedCompact] is. It is an
/// estimate at [rates]: a caller labels it as one and states the currency
/// the charge is made in.
String? convertedByLocale(
  int minor, {
  required String from,
  required String? to,
  required FxTable? rates,
  required String locale,
}) {
  if (to == null || rates == null) return null;
  final source = from.toUpperCase();
  final target = to.toUpperCase();
  if (source == target) return null;
  final fromRate = rates.perUnit[source];
  final toRate = rates.perUnit[target];
  if (fromRate == null || toRate == null) return null;
  final amount = minor / _pow10(currencyExponent(source)) * fromRate / toRate;
  var symbol = currencySymbol(target);
  if (RegExp(r'\p{L}$', unicode: true).hasMatch(symbol)) {
    symbol = '$symbol\u00a0';
  }
  return '$symbol${NumberFormat.decimalPattern(locale).format(amount.round())}';
}
