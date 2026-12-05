import 'dart:convert';
import 'dart:io';

import 'package:apparule/src/core/utils/currencies.g.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ruling C60: a displayed price shows its currency symbol, never an ISO
/// 4217 code and never a plain letter N. This guard reads every string
/// literal in `lib/` and `test_goldens/`, the ARB copy and the dev seed
/// text, and fails on a price written as a code or a letter. Storage keeps
/// the code: a bare code literal passes only on a line that names the
/// currency (`currency: 'NGN'`, `?? 'NGN'`), and seed `currency` fields
/// are skipped.

const List<String> _isoCodes = <String>[
  'AED', 'AFN', 'ALL', 'AMD', 'ANG', 'AOA', 'ARS', 'AUD', 'AWG', 'AZN', //
  'BAM', 'BBD', 'BDT', 'BGN', 'BHD', 'BIF', 'BMD', 'BND', 'BOB', 'BRL', //
  'BSD', 'BTN', 'BWP', 'BYN', 'BZD', 'CAD', 'CDF', 'CHF', 'CLP', 'CNY', //
  'COP', 'CRC', 'CUP', 'CVE', 'CZK', 'DJF', 'DKK', 'DOP', 'DZD', 'EGP', //
  'ERN', 'ETB', 'EUR', 'FJD', 'FKP', 'GBP', 'GEL', 'GHS', 'GIP', 'GMD', //
  'GNF', 'GTQ', 'GYD', 'HKD', 'HNL', 'HTG', 'HUF', 'IDR', 'ILS', 'INR', //
  'IQD', 'IRR', 'ISK', 'JMD', 'JOD', 'JPY', 'KES', 'KGS', 'KHR', 'KMF', //
  'KRW', 'KWD', 'KYD', 'KZT', 'LAK', 'LBP', 'LKR', 'LRD', 'LSL', 'LYD', //
  'MAD', 'MDL', 'MGA', 'MKD', 'MMK', 'MNT', 'MOP', 'MRU', 'MUR', 'MVR', //
  'MWK', 'MXN', 'MYR', 'MZN', 'NAD', 'NGN', 'NIO', 'NOK', 'NPR', 'NZD', //
  'OMR', 'PAB', 'PEN', 'PGK', 'PHP', 'PKR', 'PLN', 'PYG', 'QAR', 'RON', //
  'RSD', 'RUB', 'RWF', 'SAR', 'SBD', 'SCR', 'SDG', 'SEK', 'SGD', 'SHP', //
  'SLE', 'SOS', 'SRD', 'SSP', 'STN', 'SYP', 'SZL', 'THB', 'TJS', 'TMT', //
  'TND', 'TOP', 'TRY', 'TTD', 'TWD', 'TZS', 'UAH', 'UGX', 'USD', 'UYU', //
  'UZS', 'VES', 'VND', 'VUV', 'WST', 'XAF', 'XCD', 'XOF', 'XPF', 'YER', //
  'ZAR', 'ZMW', 'ZWL',
];

final String _codeAlt = _isoCodes.join('|');
final RegExp _bareCode = RegExp('^(?:$_codeAlt)\$');

/// A code not glued to other letters (`USD45` counts, `CTAS` does not).
final String _code = '(?<![A-Za-z])(?:$_codeAlt)(?![A-Za-z])';
final RegExp _anyCode = RegExp('\\b(?:$_codeAlt)\\b');

/// Each rule: name → pattern over one literal's text.
final Map<String, RegExp> _literalRules = <String, RegExp>{
  'ISO code beside a number': RegExp(
    '(?:\\d|\\}|\\\$\\w+)\\s?$_code|$_code\\s?[\\d\\\$]',
  ),
  'ISO code as a unit label': RegExp('\\((?:$_codeAlt)\\)'),
  'letter N price': RegExp(
    r'(?<![A-Za-z0-9$])N ?\d{1,3}(?:,\d{3})+\b'
    r'|(?<![A-Za-z0-9$])N ?\d{4,}\b'
    r'|(?<![A-Za-z0-9$])N\$(?:\{|[a-z])',
  ),
  'symbol spaced from its number': RegExp(r'[₦£€¥₹₩] \d|\$ \d'),
  'currency code interpolated': RegExp(
    r'\$\{?[\w.?!]*[cC]urrency(?:Code)?\w*\}?',
  ),
};

/// A copy string that takes a currency code as a placeholder writes a code.
final RegExp _currencyPlaceholder = RegExp(r'\{\w*[cC]urrency\w*\}');

final RegExp _moneyApi = RegExp(
  r'NumberFormat\s*\.\s*(?:currency|simpleCurrency|compactCurrency|'
  r'compactSimpleCurrency)\s*\(',
);

class _Finding {
  _Finding(this.where, this.rule, this.text);
  final String where;
  final String rule;
  final String text;
  @override
  String toString() => '$where [$rule] "$text"';
}

class _Literal {
  _Literal(this.text, this.line);
  final String text;
  final int line;
}

/// Extracts every string literal (interpolation bodies included, nested
/// literals reported separately) and skips comments.
List<_Literal> _literals(String src) {
  final out = <_Literal>[];
  var line = 1;

  int scanString(
    int start,
    String quote, {
    required bool triple,
    required bool raw,
  }) {
    final startLine = line;
    var i = start;
    final buf = StringBuffer();
    while (i < src.length) {
      final c = src[i];
      if (!raw && c == r'\') {
        buf.write(c);
        if (i + 1 < src.length) {
          buf.write(src[i + 1]);
          if (src[i + 1] == '\n') line++;
        }
        i += 2;
        continue;
      }
      if (triple ? src.startsWith(quote * 3, i) : c == quote) {
        out.add(_Literal(buf.toString(), startLine));
        return i + (triple ? 3 : 1);
      }
      if (c == '\n') {
        line++;
        if (!triple) {
          out.add(_Literal(buf.toString(), startLine));
          return i;
        }
      }
      if (!raw && c == r'$' && i + 1 < src.length && src[i + 1] == '{') {
        buf.write(r'${');
        i += 2;
        var depth = 1;
        while (i < src.length && depth > 0) {
          final d = src[i];
          if (d == "'" || d == '"') {
            final isTriple = src.startsWith(d * 3, i);
            final end = scanString(
              i + (isTriple ? 3 : 1),
              d,
              triple: isTriple,
              raw: false,
            );
            buf.write(src.substring(i, end));
            i = end;
            continue;
          }
          if (d == '{') depth++;
          if (d == '}') depth--;
          if (d == '\n') line++;
          buf.write(d);
          i++;
        }
        continue;
      }
      buf.write(c);
      i++;
    }
    return i;
  }

  var i = 0;
  while (i < src.length) {
    final c = src[i];
    if (c == '\n') {
      line++;
      i++;
    } else if (src.startsWith('//', i)) {
      while (i < src.length && src[i] != '\n') {
        i++;
      }
    } else if (src.startsWith('/*', i)) {
      final end = src.indexOf('*/', i + 2);
      final stop = end == -1 ? src.length : end + 2;
      line += '\n'.allMatches(src.substring(i, stop)).length;
      i = stop;
    } else if (c == "'" || c == '"') {
      final raw = i > 0 && src[i - 1] == 'r';
      final triple = src.startsWith(c * 3, i);
      i = scanString(i + (triple ? 3 : 1), c, triple: triple, raw: raw);
    } else {
      i++;
    }
  }
  return out;
}

Iterable<File> _dartFiles(String dir) =>
    Directory(dir)
        .listSync(recursive: true)
        .whereType<File>()
        .where(
          (f) =>
              f.path.endsWith('.dart') &&
              !f.path.endsWith('.freezed.dart') &&
              !f.path.endsWith('.g.dart') &&
              !f.path.contains('lib/l10n/generated/'),
        );

List<_Finding> _scanText(String where, String text, {int line = 0}) {
  final findings = <_Finding>[];
  _literalRules.forEach((rule, pattern) {
    if (pattern.hasMatch(text)) {
      findings.add(_Finding('$where${line > 0 ? ':$line' : ''}', rule, text));
    }
  });
  return findings;
}

/// Seed and ARB strings: every string value except `currency` fields and
/// `_`-prefixed notes and `@`-prefixed metadata.
void _walkJson(
  Object? node,
  String? key,
  void Function(String value) onString,
) {
  if (node is Map<String, Object?>) {
    node.forEach((k, v) {
      if (k.startsWith('_') || k.startsWith('@')) return;
      _walkJson(v, k, onString);
    });
  } else if (node is List<Object?>) {
    for (final v in node) {
      _walkJson(v, key, onString);
    }
  } else if (node is String && key != 'currency') {
    onString(node);
  }
}

void main() {
  test('no displayed price is written as an ISO code or a letter N', () {
    final findings = <_Finding>[];
    var literals = 0;
    var files = 0;
    final filesPerRoot = <String, int>{};

    for (final dir in <String>['lib', 'test_goldens']) {
      for (final file in _dartFiles(dir)) {
        files++;
        filesPerRoot.update(dir, (n) => n + 1, ifAbsent: () => 1);
        final path = file.path;
        final src = file.readAsStringSync();
        final lines = src.split('\n');
        final isFormatter = path.endsWith('lib/src/core/utils/money.dart');
        for (final literal in _literals(src)) {
          literals++;
          if (isFormatter) continue;
          findings.addAll(_scanText(path, literal.text, line: literal.line));
          if (_bareCode.hasMatch(literal.text)) {
            final context = lines[literal.line - 1].toLowerCase();
            if (!context.contains('currency')) {
              findings.add(
                _Finding(
                  '$path:${literal.line}',
                  'bare ISO code',
                  literal.text,
                ),
              );
            }
          }
        }
        if (!isFormatter && _moneyApi.hasMatch(src)) {
          findings.add(
            _Finding(path, 'NumberFormat currency API', 'use formatMoney'),
          );
        }
      }
    }

    final arb = jsonDecode(
      File('lib/l10n/app_en.arb').readAsStringSync(),
    ) as Map<String, Object?>;
    var arbStrings = 0;
    _walkJson(arb, null, (value) {
      arbStrings++;
      if (_currencyPlaceholder.hasMatch(value)) {
        findings.add(
          _Finding(
            'lib/l10n/app_en.arb',
            'currency placeholder in copy',
            value,
          ),
        );
      }
      final copy = value.replaceAll(RegExp(r'\{\w+\}'), '');
      findings.addAll(_scanText('lib/l10n/app_en.arb', copy));
      if (_anyCode.hasMatch(copy)) {
        findings.add(
          _Finding('lib/l10n/app_en.arb', 'ISO code in copy', value),
        );
      }
    });

    var seedStrings = 0;
    var seedFiles = 0;
    final seeds = Directory('assets/seed/dev')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'));
    for (final file in seeds) {
      seedFiles++;
      _walkJson(jsonDecode(file.readAsStringSync()), null, (value) {
        seedStrings++;
        findings.addAll(_scanText(file.path, value));
        if (_anyCode.hasMatch(value)) {
          findings.add(_Finding(file.path, 'ISO code in seed text', value));
        }
      });
    }

    // Prints the count line so a run that read nothing is visible.
    // ignore: avoid_print
    print(
      'money display guard read $files dart files, $literals literals, '
      '$arbStrings arb strings, $seedFiles seed files, $seedStrings seed '
      'strings; ${findings.length} findings',
    );
    for (final dir in <String>['lib', 'test_goldens']) {
      expect(filesPerRoot[dir] ?? 0, greaterThan(0), reason: 'read 0 in $dir');
    }
    expect(files, greaterThan(100), reason: 'the guard read no source');
    expect(literals, greaterThan(1000));
    expect(arbStrings, greaterThan(500));
    expect(seedFiles, greaterThan(5));
    expect(seedStrings, greaterThan(100));
    expect(findings, isEmpty, reason: findings.join('\n'));
  });

  test('the guard knows every currency in the shared table', () {
    expect(kCurrencies.keys.toSet().difference(_isoCodes.toSet()), isEmpty);
  });

  group('the guard patterns', () {
    final bad = <String>[
      'GBP 85',
      'NGN 45,000',
      '45,000 NGN',
      r'${amount} USD',
      r'$price EUR',
      'USD45',
      'Price (NGN)',
      'N4,100',
      'N 4,100',
      'N45000',
      r'N${amount}',
      '₦ 45,000',
      '£ 85',
      r'$ 85',
      r'${order.currency}',
    ];
    final good = <String>[
      '₦45,000',
      '£85',
      r'$85',
      r'US$85',
      'Pay ₦40,000',
      'Quote · €120',
      'N95 mask',
      'CTA 12',
      'Price ({symbol})',
    ];

    for (final text in bad) {
      test('flags: $text', () {
        expect(_scanText('x', text), isNotEmpty);
      });
    }
    for (final text in good) {
      test('passes: $text', () {
        expect(_scanText('x', text), isEmpty);
      });
    }

    test('an ARB placeholder that takes a currency code is flagged', () {
      expect(
        _currencyPlaceholder.hasMatch('Total {amount} {currency}'),
        isTrue,
      );
      expect(_currencyPlaceholder.hasMatch('Total {price}'), isFalse);
    });

    test('the scanner finds literals and skips comments', () {
      final found = _literals(
        "// 'NGN 1'\nfinal a = 'x ' \"y\";\n/* 'GBP 2' */ final b = '\${a} z';\n",
      ).map((l) => l.text).toList();
      expect(found, containsAll(<String>['x ', 'y']));
      expect(found.any((t) => t.contains('NGN') || t.contains('GBP')), isFalse);
    });
  });
}
