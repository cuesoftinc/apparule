import 'dart:convert';
import 'dart:io';

import 'package:apparule/src/core/utils/currencies.g.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/parse_amount.dart';
import 'package:flutter_test/flutter_test.dart';

/// The shared contract: the canonical table and the golden cases Go, the web
/// and this app are all checked against.
Map<String, dynamic> _contract(String name) {
  final file = File('../../api/common/contract/currency/$name');
  expect(file.existsSync(), isTrue, reason: 'missing ${file.path}');
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

void main() {
  group('shared currency contract', () {
    test('the Dart table equals the canonical table', () {
      final rows = (_contract('currencies.json')['currencies'] as List)
          .cast<Map<String, dynamic>>();
      expect(rows.length, greaterThan(50));
      expect(kCurrencies.keys.toSet(), rows.map((r) => r['code']).toSet());
      for (final row in rows) {
        final info = kCurrencies[row['code']]!;
        expect(info.symbol, row['symbol'], reason: '${row['code']} symbol');
        expect(
          info.disambiguated,
          row['disambiguated'],
          reason: '${row['code']} disambiguated',
        );
        expect(info.exponent, row['exponent'], reason: '${row['code']}');
      }
    });

    test('formats every golden case the way Go and the web do', () {
      final golden = _contract('golden.json');
      final format = (golden['format'] as List).cast<Map<String, dynamic>>();
      final clash = (golden['clash'] as List).cast<Map<String, dynamic>>();
      expect(format.length, greaterThan(300));
      expect(clash.length, greaterThan(10));
      for (final c in format) {
        expect(
          formatMoney(
            c['minor'] as int,
            currency: c['currency'] as String,
            disambiguate: c['disambiguate'] as bool,
          ),
          c['want'],
          reason: '${c['currency']}: ${c['minor']}, ${c['disambiguate']}',
        );
      }
      for (final c in clash) {
        expect(
          currenciesClash((c['currencies'] as List).cast<String>()),
          c['want'],
          reason: '${c['currencies']}',
        );
      }
    });
  });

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

    test('negative amounts lead with the minus sign U+2212', () {
      expect(formatMoney(-4500000, currency: 'NGN'), '−₦45,000');
      expect(
        formatMoney(-8550, currency: 'USD'),
        '\u2212'
        r'$85.50',
      );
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
      expect(formatMoney(8500, currency: 'SGD', disambiguate: true), r'S$85');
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
      expect(formatMoney(128000, currency: 'JPY'), '¥128,000');
      expect(formatMoney(8550, currency: 'XOF'), 'F CFA 8,550');
      expect(formatMoney(8500, currency: 'KWD'), 'KWD 8.500');
      expect(currencyExponent('JPY'), 0);
      expect(currencyExponent('NGN'), 2);
      expect(currencyExponent('KWD'), 3);
    });

    test('a letter symbol gets the no-break space, a sign does not', () {
      expect(formatMoney(85000, currency: 'KES'), 'Ksh 850');
      expect(formatMoney(8500, currency: 'ZAR'), 'R 85');
      expect(formatMoney(8500, currency: 'CHF'), 'CHF 85');
    });

    test('a code with no table entry falls back to the code, spaced', () {
      expect(formatMoney(8500, currency: 'XYZ'), 'XYZ 85');
    });
  });

  group('currencySymbol', () {
    test('plain by default, disambiguated when asked', () {
      expect(currencySymbol('USD'), r'$');
      expect(currencySymbol('USD', disambiguate: true), r'US$');
      expect(currencySymbol('NGN'), '₦');
      expect(currencySymbol('GBP'), '£');
    });

    test('a currency CLDR has no symbol for shows its code', () {
      final codeOnly = (_contract('currencies.json')['currencies'] as List)
          .cast<Map<String, dynamic>>()
          .where((r) => r['symbolSource'] == 'code')
          .map((r) => r['code'] as String)
          .toList();
      expect(codeOnly, contains('CHF'));
      expect(codeOnly, contains('AED'));
      for (final code in codeOnly) {
        expect(currencySymbol(code), code, reason: code);
      }
    });
  });

  group('currenciesClash', () {
    test('two currencies sharing a symbol clash, one currency never does', () {
      expect(currenciesClash(<String>['USD', 'CAD']), isTrue);
      expect(currenciesClash(<String>['USD', 'usd', 'NGN', 'GBP']), isFalse);
      expect(currenciesClash(<String>['JPY', 'CNY']), isTrue);
      expect(currenciesClash(const <String>[]), isFalse);
    });

    test(r'a list with a USD and a CAD item reads US$ and CA$', () {
      const items = <(String, int)>[('USD', 8500), ('CAD', 12000)];
      final disambiguate = currenciesClash(items.map((i) => i.$1));
      expect(
        <String>[
          for (final (code, minor) in items)
            formatMoney(minor, currency: code, disambiguate: disambiguate),
        ],
        <String>[r'US$85', r'CA$120'],
      );
    });
  });

  group('amount fields use the currency exponent', () {
    test('minorToInput and majorToMinor', () {
      expect(minorToInput(4500050, currency: 'NGN'), '45000.5');
      expect(minorToInput(4500000, currency: 'NGN'), '45000');
      expect(minorToInput(128000, currency: 'JPY'), '128000');
      expect(majorToMinor(45000, currency: 'NGN'), 4500000);
      expect(majorToMinor(45000, currency: 'JPY'), 45000);
    });

    test('parseAmountMinor scales by the exponent', () {
      expect(parseAmountMinor('45,000', currency: 'NGN'), 4500000);
      expect(parseAmountMinor('128000', currency: 'JPY'), 128000);
      expect(parseAmountMinor('1.5', currency: 'KWD'), 1500);
      expect(parseAmountMinor('', currency: 'NGN'), isNull);
    });
  });

  group('amount placeholders', () {
    test('amountHint is the reference price without its symbol, else 0', () {
      expect(amountHint(currency: 'USD', minor: 185000), '1,850');
      expect(amountHint(currency: 'NGN', minor: 245000000), '2,450,000');
      expect(amountHint(currency: 'USD'), '0');
    });

    test('no amount field hint in lib/ is a fixed made-up figure', () {
      final fixed = RegExp(
        r"""hint(?:Text)?:\s*(?:r?['"][^'"]*\d,\d{3}|[^,]*majorToMinor\()""",
      );
      final hits = <String>[
        for (final f
            in Directory('lib')
                .listSync(recursive: true)
                .whereType<File>()
                .where((f) => f.path.endsWith('.dart')))
          if (fixed.hasMatch(f.readAsStringSync())) f.path,
      ];
      expect(hits, isEmpty, reason: 'derive the hint with amountHint()');
    });
  });
}
