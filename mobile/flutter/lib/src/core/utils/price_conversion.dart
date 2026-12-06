import 'package:apparule/src/core/utils/money.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Naira per whole unit: indicative rates until the daily exchange rate
/// lands (C37), the same table the ads rate card is derived from.
const Map<String, double> kNairaPerUnit = <String, double>{
  'NGN': 1,
  'USD': 1500,
  'GBP': 1650,
  'EUR': 1400,
  'GHS': 140,
  'KES': 12,
  'ZAR': 87,
  'XOF': 2.66,
  'AED': 422,
  'KRW': 1.12,
  'JPY': 10.3,
};

/// The currency the signed-in viewer reads prices in.
final Provider<String> viewerCurrencyProvider = Provider<String>(
  (ref) => 'NGN',
);

/// [minor] of [from] as a compact amount in [to] (`₦1.2m`, `£85`), or null
/// when both are the same currency or a rate is unknown.
String? convertedCompact(
  int minor, {
  required String from,
  required String to,
}) {
  final source = from.toUpperCase();
  final target = to.toUpperCase();
  if (source == target) return null;
  final fromRate = kNairaPerUnit[source];
  final toRate = kNairaPerUnit[target];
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
  if (amount >= 1000) return '$symbol${(amount / 1000).round()}k';
  return '$symbol${amount.round()}';
}
