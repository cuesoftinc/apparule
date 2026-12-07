import 'dart:io';

import 'package:apparule/src/core/utils/currencies.g.dart';
import 'package:flutter_test/flutter_test.dart';

/// Rulings C37 and C72: money follows the currency the server names and the
/// viewer's own region, so no code in `lib/` assumes a currency. This guard
/// fails on a currency code used as a fallback (`?? 'NGN'`), a model or
/// constructor default (`@Default('NGN')`, `this.currency = 'NGN'`), a
/// field or constant seeded with one (`String _currency = 'NGN'`) or a fixed
/// conversion target (`to: 'NGN'`). Tables that list currencies, and sample
/// content that names its own, are not defaults and pass.

final String _codes = kCurrencies.keys.join('|');

final Map<String, RegExp> _rules = <String, RegExp>{
  'fallback currency': RegExp("\\?\\?\\s*'(?:$_codes)'"),
  'model default currency': RegExp("@Default\\(\\s*'(?:$_codes)'\\s*\\)"),
  'constructor default currency': RegExp(
    "this\\.\\w+\\s*=\\s*'(?:$_codes)'",
  ),
  'field seeded with a currency': RegExp(
    "\\bString\\??\\s+\\w+\\s*=\\s*'(?:$_codes)'",
  ),
  'fixed conversion target': RegExp("\\bto:\\s*'(?:$_codes)'"),
};

List<String> _defects(String line) => <String>[
  for (final entry in _rules.entries)
    if (entry.value.hasMatch(line)) entry.key,
];

void main() {
  test('the rules catch every assumed-currency form', () {
    for (final bad in <String>[
      "currency: json['currency'] as String? ?? 'NGN',",
      "@Default('NGN') String currency,",
      "this.currency = 'GBP',",
      "  String _currency = 'NGN';",
      "const String _viewerCurrency = 'USD';",
      "convertedCompact(minor, from: currency, to: 'NGN')",
    ]) {
      expect(_defects(bad), isNotEmpty, reason: bad);
    }
    for (final good in <String>[
      "currency: json['currency'] as String? ?? '',",
      "CurrencyChoice(currency: 'NGN', name: 'Naira'),",
      "(currency: 'NGN', nairaPerUnit: 1),",
      "const SamplePrice.ngn(this.minor) : currency = 'NGN';",
      "'NG': 'NGN', 'GH': 'GHS',",
      "status: json['status'] as String? ?? 'APR',",
    ]) {
      expect(_defects(good), isEmpty, reason: good);
    }
  });

  test('no code in lib/ assumes a currency', () {
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    final findings = <String>[];
    var lines = 0;
    for (final file in files) {
      final source = file.readAsLinesSync();
      for (var i = 0; i < source.length; i++) {
        final line = source[i];
        if (line.trimLeft().startsWith('//')) continue;
        lines++;
        for (final defect in _defects(line)) {
          findings.add('${file.path}:${i + 1} [$defect] ${line.trim()}');
        }
      }
    }
    // Prints the count line so a run that read nothing is visible.
    // ignore: avoid_print
    print('currency default guard: ${files.length} files, $lines lines');
    expect(files.length, greaterThan(100), reason: 'the scan read lib/');
    expect(findings, isEmpty, reason: findings.join('\n'));
  });
}
