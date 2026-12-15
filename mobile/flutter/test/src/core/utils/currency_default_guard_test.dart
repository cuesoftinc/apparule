import 'dart:io';

import 'package:apparule/src/core/utils/currencies.g.dart';
import 'package:flutter_test/flutter_test.dart';

/// Rulings C37 and C72: money follows the currency the server names and the
/// viewer's own region, so no code in `lib/` assumes a currency.
///
/// A currency code is written in `lib/` only in the tables that list
/// currencies and in sample content that names its own, each listed below
/// with the number of lines that name one; anywhere else, and any line
/// beyond a listed count, fails. On top of that, every file (listed or not)
/// fails on the shapes of an assumed currency: a fallback (`?? 'NGN'`), a
/// model or constructor default, a field or constant seeded with a code, a
/// fixed conversion target or a ternary branch that picks one.

final String _codes = kCurrencies.keys.join('|');

/// A currency code as a whole string literal.
final RegExp _literal = RegExp(_code);

/// The files that may name currencies, with how many lines do and why.
const Map<String, int> _tables = <String, int>{
  // The money table, generated from api/common/contract/currency.
  'lib/src/core/utils/currencies.g.dart': -1,
  // The currency the API's price_band contract is defined in.
  'lib/src/features/feed/presentation/explore_filters.dart': 1,
  // The currencies Paystack settles; web/src/lib/paystack-currencies.test.ts
  // keeps it equal to the API's.
  'lib/src/core/ui/payment_box.dart': 1,
  // The names the ads currency picker shows.
  'lib/src/features/ads/presentation/ads_parts.dart': 7,
  // Sample content: prices that name their own currency.
  'lib/src/core/sample/sample_prices.dart': 5,
  // The reference fake's sample rates and countries (dev flavor).
  'lib/src/core/data/reference_repository_fake.dart': 23,
  // The ads fake's currencies and its App Store catalog (dev flavor).
  'lib/src/features/ads/data/ads_repository_fake.dart': 8,
  // TryOnRepositoryFake's sample look (dev flavor).
  'lib/src/features/tryon/data/try_on_repository_fake.dart': 1,
  // The orders fake's new request, in the dev set's currency, and the dollar
  // its carriage is priced in (dev flavor).
  'lib/src/features/orders/data/order_repository_fake.dart': 2,
  // The wholesale fake's sample look, quote and order (dev flavor).
  'lib/src/features/wholesale/data/wholesale_repository_fake.dart': 3,
  // The runway's sample looks, priced in their own currency (dev flavor).
  'lib/src/features/live_events/data/live_scale_repository_fake.dart': 3,
  // The shop fake's sample items: prices that name their own currency (dev
  // flavor).
  'lib/src/features/shop/data/shop_repository_fake.dart': 2,
};

/// A currency code as a whole quoted literal, for the shapes below.
final String _code = '[\'"](?:$_codes)[\'"]';

final Map<String, RegExp> _shapes = <String, RegExp>{
  'fallback currency': RegExp(r'\?\?\s*' + _code),
  'model default currency': RegExp(r'@Default\(\s*' + _code + r'\s*\)'),
  'constructor default currency': RegExp(r'\bthis\.\w+\s*=\s*' + _code),
  'field or constant seeded with a currency': RegExp(
    r'\b(?:String\??|const|final|var)\s+(?:String\??\s+)?\w+\s*=\s*' + _code,
  ),
  'fixed conversion target': RegExp(r'\bto:\s*' + _code),
  'ternary currency': RegExp(
    r'\?\s*' + _code + r'\s*:|\?\s*[^?:;]+:\s*' + _code + r'\s*[;,)]',
  ),
};

bool _isComment(String line) {
  final t = line.trimLeft();
  return t.startsWith('//') || t.startsWith('*') || t.startsWith('/*');
}

/// The defects of one file, `path:line [rule] text`.
List<String> scan(String path, List<String> lines) {
  final findings = <String>[];
  final named = <int>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (_isComment(line)) continue;
    for (final entry in _shapes.entries) {
      if (entry.value.hasMatch(line)) {
        findings.add('$path:${i + 1} [${entry.key}] ${line.trim()}');
      }
    }
    if (_literal.hasMatch(line)) named.add(i);
  }
  final allowed = _tables[path];
  if (allowed == null) {
    for (final i in named) {
      findings.add(
        '$path:${i + 1} [currency outside a table] '
        '${lines[i].trim()}',
      );
    }
  } else if (allowed >= 0 && named.length != allowed) {
    findings.add(
      '$path [table count] ${named.length} lines name a '
      'currency, $allowed are listed: '
      '${named.map((i) => i + 1).join(', ')}',
    );
  }
  return findings;
}

void main() {
  test('the rules catch every assumed-currency form', () {
    for (final bad in <String>[
      "currency: json['currency'] as String? ?? 'NGN',",
      "@Default('NGN') String currency,",
      "this.currency = 'GBP',",
      "  String _currency = 'NGN';",
      "const String _viewerCurrency = 'USD';",
      "const fallbackCurrency = 'NGN';",
      "  static const _fallback = 'EUR';",
      "final c = 'GHS';",
      "convertedCompact(minor, from: currency, to: 'NGN')",
      "final c = country == 'NG' ? 'NGN' : 'USD';",
      "return known ? code : 'NGN';",
    ]) {
      expect(scan('lib/x.dart', <String>[bad]), isNotEmpty, reason: bad);
    }
    // A literal outside the tables, in any form.
    for (final bad in <String>[
      "formatMoney(x, currency: 'NGN')",
      "CurrencyChoice(currency: 'NGN', name: 'Naira'),",
      'final list = <String>["USD"];',
    ]) {
      expect(scan('lib/x.dart', <String>[bad]), isNotEmpty, reason: bad);
    }
    for (final good in <String>[
      "currency: json['currency'] as String? ?? '',",
      "status: json['status'] as String? ?? 'APR',",
      "final code = currency ?? '';",
      "// Falls back to 'NGN' nowhere.",
      "final label = isOn ? 'On' : 'Off';",
    ]) {
      expect(scan('lib/x.dart', <String>[good]), isEmpty, reason: good);
    }
  });

  test('a table file fails on a line beyond its count', () {
    const path = 'lib/src/features/feed/presentation/explore_filters.dart';
    final source = File(path).readAsLinesSync();
    expect(scan(path, source), isEmpty);
    // The reviewer's mutation: an untyped constant and a fallback to it.
    final mutated = <String>[
      ...source,
      "const fallbackCurrency = 'NGN';",
      'String band(String? c) => c ?? fallbackCurrency;',
    ];
    expect(scan(path, mutated), isNotEmpty);
    // A bare literal in a table file, in a shape no rule names.
    expect(
      scan(path, <String>[...source, "  formatMoney(1, currency: 'NGN');"]),
      isNotEmpty,
    );
  });

  test('no code in lib/ assumes a currency', () {
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    final findings = <String>[];
    var lines = 0;
    final seen = <String>{};
    for (final file in files) {
      final path = file.path.replaceAll(r'\', '/');
      final source = file.readAsLinesSync();
      lines += source.length;
      seen.add(path);
      findings.addAll(scan(path, source));
    }
    // Prints the count line so a run that read nothing is visible.
    // ignore: avoid_print
    print('currency default guard: ${files.length} files, $lines lines');
    expect(files.length, greaterThan(100), reason: 'the scan read lib/');
    for (final table in _tables.keys) {
      expect(seen, contains(table), reason: 'a listed table moved: $table');
    }
    expect(findings, isEmpty, reason: findings.join('\n'));
  });
}
