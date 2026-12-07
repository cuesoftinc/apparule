import 'package:apparule/src/core/utils/price_conversion.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('convertedCompact', () {
    test('pounds read as about naira in millions', () {
      expect(convertedCompact(72000, from: 'GBP', to: 'NGN'), '₦1.2m');
    });

    test('thousands round to k and small amounts stay whole', () {
      expect(convertedCompact(1000, from: 'GBP', to: 'NGN'), '₦17k');
      expect(convertedCompact(100, from: 'KES', to: 'NGN'), '₦12');
    });

    test('a currency with no minor unit reads its major amount', () {
      expect(convertedCompact(128000, from: 'JPY', to: 'NGN'), '₦1.3m');
    });

    test('the same currency or an unknown one has no conversion', () {
      expect(convertedCompact(500000, from: 'NGN', to: 'NGN'), isNull);
      expect(convertedCompact(500, from: 'XXX', to: 'NGN'), isNull);
    });

    test('a viewer with no known currency sees no conversion', () {
      expect(convertedCompact(72000, from: 'GBP', to: null), isNull);
    });

    test('converts into another viewer currency through naira', () {
      expect(convertedCompact(165000, from: 'NGN', to: 'GBP'), '£1');
      expect(convertedCompact(100000, from: 'GBP', to: 'USD'), r'$1.1k');
    });
  });
}
