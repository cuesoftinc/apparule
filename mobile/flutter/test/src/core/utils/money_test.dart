import 'package:apparule/src/core/utils/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatMoney', () {
    test('naira reads ₦ joined to the number with thousands grouping', () {
      expect(formatMoney(4500000, currency: 'NGN'), '₦45,000');
      expect(formatMoney(0, currency: 'NGN'), '₦0');
      expect(formatMoney(123456700, currency: 'NGN'), '₦1,234,567');
    });

    test('keeps minor-unit decimals only when present', () {
      expect(formatMoney(4500050, currency: 'NGN'), '₦45,000.50');
      expect(formatMoney(8550, currency: 'GBP'), '£85.50');
      expect(formatMoney(8500, currency: 'GBP'), '£85');
    });

    test('negative amounts lead with the minus sign', () {
      expect(formatMoney(-4500000, currency: 'NGN'), '−₦45,000');
      expect(formatMoney(-8550, currency: 'USD'), r'−$85.50');
    });

    test('pound, euro and dollar show their symbol, dollars alone', () {
      expect(formatMoney(8500, currency: 'GBP'), '£85');
      expect(formatMoney(12000, currency: 'EUR'), '€120');
      expect(formatMoney(8500, currency: 'USD'), r'$85');
      expect(formatMoney(8500, currency: 'CAD'), r'$85');
      expect(formatMoney(8500, currency: 'AUD'), r'$85');
    });

    test('the code is case-insensitive and never printed for known codes', () {
      expect(formatMoney(8500, currency: 'usd'), r'$85');
      expect(formatMoney(8500, currency: ' gbp '), '£85');
    });

    test('disambiguate swaps a shared symbol for its prefixed form', () {
      expect(formatMoney(8500, currency: 'USD', disambiguate: true), r'US$85');
      expect(formatMoney(8500, currency: 'CAD', disambiguate: true), r'CA$85');
      expect(formatMoney(8500, currency: 'AUD', disambiguate: true), r'A$85');
      expect(formatMoney(85, currency: 'JPY', disambiguate: true), 'JP¥85');
    });

    test('disambiguate leaves a symbol that is already unique alone', () {
      expect(
        formatMoney(4500000, currency: 'NGN', disambiguate: true),
        '₦45,000',
      );
      expect(formatMoney(8500, currency: 'GBP', disambiguate: true), '£85');
      expect(formatMoney(12000, currency: 'EUR', disambiguate: true), '€120');
    });

    test('zero and three decimal currencies follow their minor unit', () {
      expect(formatMoney(8500, currency: 'JPY'), '¥8,500');
      expect(formatMoney(8500, currency: 'KWD'), 'KWD\u00a08.500');
    });

    test('a letter symbol gets the no-break space, a sign does not', () {
      expect(formatMoney(85000, currency: 'KES'), 'Ksh\u00a0850');
      expect(formatMoney(8500, currency: 'ZAR'), 'R\u00a085');
      expect(formatMoney(8500, currency: 'CHF'), 'CHF\u00a085');
    });

    test('a code with no table entry falls back to the code, spaced', () {
      expect(formatMoney(8500, currency: 'XYZ'), 'XYZ\u00a085');
    });
  });

  group('currencySymbol', () {
    test('narrow by default, standard when disambiguating', () {
      expect(currencySymbol('USD'), r'$');
      expect(currencySymbol('USD', disambiguate: true), r'US$');
      expect(currencySymbol('NGN'), '₦');
      expect(currencySymbol('GBP'), '£');
    });

    test('currencies without a distinct symbol show their code', () {
      for (final code in currenciesWithoutDistinctSymbol) {
        expect(currencySymbol(code), code, reason: code);
      }
    });

    test('disambiguating never yields a bare code for the dollar family', () {
      for (final code in const <String>[
        'USD', 'CAD', 'AUD', 'NZD', 'HKD', 'MXN', 'SGD', 'ARS', 'CLP', //
        'COP', 'JMD', 'TTD', 'BBD', 'BSD', 'NAD', 'XCD',
      ]) {
        final disambiguated = currencySymbol(code, disambiguate: true);
        expect(disambiguated, isNot(code), reason: code);
        expect(disambiguated.endsWith(r'$'), isTrue, reason: code);
        expect(disambiguated.length, greaterThan(1), reason: code);
      }
    });

    test('codes disambiguated by code are the documented set', () {
      for (final code in currenciesDisambiguatedByCode) {
        expect(currencySymbol(code, disambiguate: true), code, reason: code);
      }
    });
  });
}
