import 'package:apparule/src/core/utils/money.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const List<({String currency, double nairaPerUnit})> _rates =
    <({String currency, double nairaPerUnit})>[
      (currency: 'NGN', nairaPerUnit: 1),
      (currency: 'USD', nairaPerUnit: 1500),
      (currency: 'GBP', nairaPerUnit: 1650),
      (currency: 'EUR', nairaPerUnit: 1400),
      (currency: 'GHS', nairaPerUnit: 140),
      (currency: 'KES', nairaPerUnit: 12),
      (currency: 'ZAR', nairaPerUnit: 87),
      (currency: 'XOF', nairaPerUnit: 2.66),
      (currency: 'AED', nairaPerUnit: 422),
      (currency: 'KRW', nairaPerUnit: 1.12),
      (currency: 'JPY', nairaPerUnit: 10.3),
    ];

/// Naira per whole unit: indicative rates until the daily exchange rate
/// lands (C37), the same table the ads rate card is derived from.
final Map<String, double> kNairaPerUnit = <String, double>{
  for (final rate in _rates) rate.currency: rate.nairaPerUnit,
};

const String _viewerCurrency = 'NGN';

/// The currency the signed-in viewer reads prices in.
final Provider<String> viewerCurrencyProvider = Provider<String>(
  (ref) => _viewerCurrency,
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
  if (amount >= 10000) return '$symbol${(amount / 1000).round()}k';
  if (amount >= 1000) {
    final thousands = (amount / 1000).toStringAsFixed(1);
    return '$symbol${thousands.replaceAll(RegExp(r'\.0$'), '')}k';
  }
  return '$symbol${amount.round()}';
}
